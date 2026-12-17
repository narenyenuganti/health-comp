import { assertEquals } from "@std/assert";
import {
  competitionNotificationPayload,
  createApnsProviderToken,
  forgetApnsProviderToken,
  type NotificationRpcClient,
  type NotificationWorkerDependencies,
  sendCompetitionNotificationHandler,
} from "./index.ts";

function base64UrlBytes(value: string): Uint8Array<ArrayBuffer> {
  const normalized = value.replaceAll("-", "+").replaceAll("_", "/") +
    "=".repeat((4 - value.length % 4) % 4);
  const decoded = atob(normalized);
  const bytes = new Uint8Array(new ArrayBuffer(decoded.length));
  for (let index = 0; index < decoded.length; index += 1) {
    bytes[index] = decoded.charCodeAt(index);
  }
  return bytes;
}

function pemPrivateKey(pkcs8: ArrayBuffer): string {
  const bytes = new Uint8Array(pkcs8);
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  const encoded = btoa(binary).match(/.{1,64}/g)?.join("\n") ?? "";
  return `-----BEGIN PRIVATE KEY-----\n${encoded}\n-----END PRIVATE KEY-----`;
}

const configuration = {
  keyId: "ABC123DEFG",
  teamId: "TEAM123456",
  topic: "com.narenyenuganti.HealthComp.staging",
  privateKey: "test-private-key",
};

const item = {
  workId: "c1000000-0000-4000-8000-000000000001",
  leaseToken: "c2000000-0000-4000-8000-000000000001",
  semanticId:
    "healthcomp.server-notification:v1:c3000000-0000-4000-8000-000000000001:score_update:7:c4000000-0000-4000-8000-000000000001:c5000000-0000-4000-8000-000000000001",
  competitionId: "c3000000-0000-4000-8000-000000000001",
  kind: "score_update" as const,
  apnsToken: "ab".repeat(32),
  environment: "sandbox" as const,
};
const workerAuthorization = `Bearer ${"w".repeat(43)}`;
const testAlertPayload = {
  aps: {
    alert: { title: "t", body: "b" },
    sound: "default",
    "thread-id": "competition:c3000000-0000-4000-8000-000000000001",
  },
  "healthcomp.route.v": 1,
  "healthcomp.route.kind": "competition",
  "healthcomp.route.competitionID": "c3000000-0000-4000-8000-000000000001",
};

Deno.test("sandbox APNs acceptance privately correlates the returned delivery-log identifier", async () => {
  const calls: { name: string; args: Record<string, unknown> }[] = [];
  const client: NotificationRpcClient = {
    rpc: (name, args) => {
      calls.push({ name, args });
      return Promise.resolve({
        data: name === "lease_competition_notification_work"
          ? { items: [item] }
          : true,
        error: null,
      });
    },
  };
  const response = await sendCompetitionNotificationHandler(
    request(),
    dependencies(client, () =>
      Promise.resolve(
        new Response(null, {
          status: 200,
          headers: { "apns-unique-id": "development-log_ABC123" },
        }),
      )),
  );
  assertEquals(calls[1], {
    name: "resolve_competition_notification_work_with_delivery_log",
    args: {
      work_id: item.workId,
      lease_token: item.leaseToken,
      apns_unique_id: "development-log_ABC123",
    },
  });
  assertEquals(response.status, 200);
  assertEquals(await response.json(), {
    leasedCount: "1",
    sentCount: "1",
    retriedCount: "0",
    invalidTokenCount: "0",
    discardedCount: "0",
    unresolvedCount: "0",
  });
});

Deno.test("unusable or non-development delivery headers preserve legacy resolution", async () => {
  for (
    const scenario of [
      { environment: "sandbox", status: 200, header: null, outcome: "sent" },
      { environment: "sandbox", status: 200, header: "", outcome: "sent" },
      {
        environment: "sandbox",
        status: 200,
        header: "contains space",
        outcome: "sent",
      },
      { environment: "sandbox", status: 200, header: "é", outcome: "sent" },
      {
        environment: "sandbox",
        status: 200,
        header: "x".repeat(257),
        outcome: "sent",
      },
      {
        environment: "production",
        status: 200,
        header: "development-log_ABC123",
        outcome: "sent",
      },
      {
        environment: "sandbox",
        status: 429,
        header: "development-log_ABC123",
        outcome: "retry",
      },
    ]
  ) {
    const calls: { name: string; args: Record<string, unknown> }[] = [];
    const client: NotificationRpcClient = {
      rpc: (name, args) => {
        calls.push({ name, args });
        return Promise.resolve({
          data: name === "lease_competition_notification_work"
            ? { items: [{ ...item, environment: scenario.environment }] }
            : true,
          error: null,
        });
      },
    };
    const response = await sendCompetitionNotificationHandler(
      request(),
      dependencies(client, () =>
        Promise.resolve(
          new Response(null, {
            status: scenario.status,
            headers: scenario.header === null
              ? undefined
              : { "apns-unique-id": scenario.header },
          }),
        )),
    );
    assertEquals(calls[1], {
      name: "resolve_competition_notification_work",
      args: {
        work_id: item.workId,
        lease_token: item.leaseToken,
        outcome: scenario.outcome,
        retry_after_seconds: scenario.outcome === "retry" ? 60 : null,
      },
    });
    assertEquals(response.status, 200);
  }
});

Deno.test("unresolved development correlation never reports acceptance or retries resolution", async () => {
  for (const resolutionResult of [false, null]) {
    const calls: string[] = [];
    const client: NotificationRpcClient = {
      rpc: (name) => {
        calls.push(name);
        return Promise.resolve({
          data: name === "lease_competition_notification_work"
            ? { items: [item] }
            : resolutionResult,
          error: name !== "lease_competition_notification_work" &&
              resolutionResult === null
            ? { message: "unavailable" }
            : null,
        });
      },
    };
    const response = await sendCompetitionNotificationHandler(
      request(),
      dependencies(client, () =>
        Promise.resolve(
          new Response(null, {
            status: 200,
            headers: { "apns-unique-id": "development-log_ABC123" },
          }),
        )),
    );
    assertEquals(calls, [
      "lease_competition_notification_work",
      "resolve_competition_notification_work_with_delivery_log",
    ]);
    assertEquals(response.status, 502);
    assertEquals(await response.json(), {
      error: {
        code: "notification_worker_unavailable",
        message: "Notification worker unavailable",
      },
    });
  }
});

function request(
  body = "{}",
  authorization = workerAuthorization,
): Request {
  return new Request("http://local/send-competition-notification", {
    method: "POST",
    headers: { authorization, "content-type": "application/json" },
    body,
  });
}

function dependencies(
  client: NotificationRpcClient,
  send: (request: Request) => Promise<Response> = () =>
    Promise.resolve(new Response(null, { status: 200 })),
): NotificationWorkerDependencies {
  return {
    workerAuthorization,
    configuration,
    createServiceClient: () => client,
    createProviderToken: () => Promise.resolve("provider-jwt"),
    send,
    payload: () => testAlertPayload,
  };
}

Deno.test("notification worker is service-only before touching secrets or RPC", async () => {
  for (const authorization of [undefined, "Bearer wrong-worker-token"]) {
    const headers = authorization ? { authorization } : undefined;
    const response = await sendCompetitionNotificationHandler(
      new Request("http://local/send-competition-notification", {
        method: "POST",
        headers,
        body: "{}",
      }),
      {
        workerAuthorization,
        configuration: null,
        createServiceClient: () => {
          throw new Error("must not create a client");
        },
        createProviderToken: () => {
          throw new Error("must not sign");
        },
        send: () => {
          throw new Error("must not send");
        },
        payload: () => {
          throw new Error("must not build a payload");
        },
      },
    );
    assertEquals(response.status, 401);
  }
});

Deno.test("notification worker validates method and exact bounded body", async () => {
  const client: NotificationRpcClient = {
    rpc: () => {
      throw new Error("must not call RPC");
    },
  };
  const deps = dependencies(client);
  const method = await sendCompetitionNotificationHandler(
    new Request("http://local/send-competition-notification"),
    deps,
  );
  assertEquals(method.status, 405);

  for (
    const body of [
      "not-json",
      '{"batchSize":0}',
      '{"batchSize":null}',
      '{"batchSize":26}',
      '{"batchSize":101}',
      '{"batchSize":1,"unexpected":true}',
    ]
  ) {
    const response = await sendCompetitionNotificationHandler(
      request(body),
      deps,
    );
    assertEquals(response.status, 400);
  }
});

Deno.test("duplicate durable lease identities fail closed before APNs", async () => {
  let sends = 0;
  const client: NotificationRpcClient = {
    rpc: (name) => {
      if (name === "lease_competition_notification_work") {
        return Promise.resolve({
          data: { items: [item, { ...item }] },
          error: null,
        });
      }
      throw new Error("must not resolve malformed work");
    },
  };

  const response = await sendCompetitionNotificationHandler(
    request('{"batchSize":2}'),
    dependencies(client, () => {
      sends += 1;
      return Promise.resolve(new Response(null, { status: 200 }));
    }),
  );

  assertEquals(response.status, 502);
  assertEquals(sends, 0);
});

Deno.test("missing APNs configuration fails before leasing durable work", async () => {
  const response = await sendCompetitionNotificationHandler(request(), {
    workerAuthorization,
    configuration: null,
    createServiceClient: () => {
      throw new Error("must not create a client");
    },
    createProviderToken: () => {
      throw new Error("must not sign");
    },
    send: () => {
      throw new Error("must not send");
    },
    payload: () => {
      throw new Error("must not build a payload");
    },
  });
  assertEquals(response.status, 500);
  assertEquals(await response.json(), {
    error: {
      code: "notification_provider_unavailable",
      message: "Notification provider unavailable",
    },
  });
});

Deno.test("score and result work no longer alerts", async () => {
  const resultItem = {
    ...item,
    workId: "c1000000-0000-4000-8000-000000000002",
    leaseToken: "c2000000-0000-4000-8000-000000000002",
    semanticId: item.semanticId.replace(":score_update:", ":result:"),
    kind: "result" as const,
  };
  assertEquals(competitionNotificationPayload(item), null);
  assertEquals(competitionNotificationPayload(resultItem), null);

  const calls: Array<{ name: string; args: Record<string, unknown> }> = [];
  let sends = 0;
  const client: NotificationRpcClient = {
    rpc: (name, args) => {
      calls.push({ name, args });
      if (name === "lease_competition_notification_work") {
        return Promise.resolve({
          data: { items: [item, resultItem] },
          error: null,
        });
      }
      return Promise.resolve({ data: true, error: null });
    },
  };
  const response = await sendCompetitionNotificationHandler(
    request('{"batchSize":2}'),
    {
      ...dependencies(client, () => {
        sends += 1;
        return Promise.resolve(new Response(null, { status: 200 }));
      }),
      payload: competitionNotificationPayload,
    },
  );

  assertEquals(response.status, 200);
  assertEquals(sends, 0);
  assertEquals(await response.json(), {
    leasedCount: "2",
    sentCount: "0",
    retriedCount: "0",
    invalidTokenCount: "0",
    discardedCount: "2",
    unresolvedCount: "0",
  });
  assertEquals(
    calls.slice(1).map((call) => call.args),
    [item, resultItem].map((work) => ({
      work_id: work.workId,
      lease_token: work.leaseToken,
      outcome: "discard",
      retry_after_seconds: null,
    })),
  );
});

Deno.test("challenge payloads are generic and route to the challenge", () => {
  for (
    const [kind, alert] of [
      ["challenge_received", {
        title: "New challenge",
        body: "Open HealthComp to accept or decline.",
      }],
      ["challenge_declined", { title: "Challenge declined" }],
      ["match_cancelled", { title: "Match cancelled" }],
    ] as const
  ) {
    assertEquals(competitionNotificationPayload({ ...item, kind }), {
      aps: {
        alert,
        sound: "default",
        "thread-id": "competition:c3000000-0000-4000-8000-000000000001",
      },
      "healthcomp.route.v": 1,
      "healthcomp.route.kind": "competition",
      "healthcomp.route.competitionID": "c3000000-0000-4000-8000-000000000001",
    });
  }
});

Deno.test("challenge work items are leased and sent with the existing seven keys", async () => {
  const kinds = [
    "challenge_received",
    "challenge_declined",
    "match_cancelled",
    "reaction",
  ] as const;
  const items = kinds.map((kind, index) => ({
    ...item,
    kind,
    workId: `c1000000-0000-4000-8000-00000000001${index}`,
    semanticId: item.semanticId.replace(":score_update:", `:${kind}:`),
  }));
  const sentBodies: unknown[] = [];
  const client: NotificationRpcClient = {
    rpc: (name) =>
      Promise.resolve(
        name === "lease_competition_notification_work"
          ? { data: { items }, error: null }
          : { data: true, error: null },
      ),
  };
  const response = await sendCompetitionNotificationHandler(
    request('{"batchSize":4}'),
    dependencies(client, async (outbound) => {
      sentBodies.push(JSON.parse(await outbound.text()));
      return new Response(null, { status: 200 });
    }),
  );
  assertEquals(response.status, 200);
  assertEquals(sentBodies.length, 4);

  const extraKey = await sendCompetitionNotificationHandler(
    request(),
    dependencies({
      rpc: () =>
        Promise.resolve({
          data: { items: [{ ...items[0], sourceDisplayName: "Naren" }] },
          error: null,
        }),
    }, () => {
      throw new Error("must not send");
    }),
  );
  assertEquals(extraKey.status, 502);
});

Deno.test("nudge payload is generic and routes to the match", () => {
  assertEquals(competitionNotificationPayload({ ...item, kind: "nudge" }), {
    aps: {
      alert: {
        title: "Score update needed",
        body: "Open HealthComp to update your match.",
      },
      sound: "default",
      "thread-id": "competition:c3000000-0000-4000-8000-000000000001",
    },
    "healthcomp.route.v": 1,
    "healthcomp.route.kind": "competition",
    "healthcomp.route.competitionID": "c3000000-0000-4000-8000-000000000001",
  });
});

Deno.test("reaction payload is generic and routes to the match", () => {
  assertEquals(competitionNotificationPayload({ ...item, kind: "reaction" }), {
    aps: {
      alert: { title: "New reaction" },
      sound: "default",
      "thread-id": "competition:c3000000-0000-4000-8000-000000000001",
    },
    "healthcomp.route.v": 1,
    "healthcomp.route.kind": "competition",
    "healthcomp.route.competitionID": "c3000000-0000-4000-8000-000000000001",
  });
});

Deno.test("nudge work is leased and sent with the existing seven keys", async () => {
  const nudge = {
    ...item,
    kind: "nudge" as const,
    semanticId: item.semanticId.replace(
      ":score_update:7:",
      ":nudge:2026-11-01:",
    ),
  };
  const sentBodies: unknown[] = [];
  const client: NotificationRpcClient = {
    rpc: (name) =>
      Promise.resolve(
        name === "lease_competition_notification_work"
          ? { data: { items: [nudge] }, error: null }
          : { data: true, error: null },
      ),
  };
  const response = await sendCompetitionNotificationHandler(
    request(),
    {
      ...dependencies(client, async (outbound) => {
        sentBodies.push(JSON.parse(await outbound.text()));
        return new Response(null, { status: 200 });
      }),
      payload: competitionNotificationPayload,
    },
  );
  assertEquals(response.status, 200);
  assertEquals(sentBodies, [competitionNotificationPayload(nudge)]);
});

Deno.test("APNs provider token is a verifiable ES256 JWT", async () => {
  const keyPair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );
  const privateKey = pemPrivateKey(
    await crypto.subtle.exportKey("pkcs8", keyPair.privateKey),
  );
  const before = Math.floor(Date.now() / 1000);
  const token = await createApnsProviderToken({
    ...configuration,
    privateKey,
  });
  const after = Math.floor(Date.now() / 1000);
  const [header, payload, signature, unexpected] = token.split(".");

  assertEquals(unexpected, undefined);
  assertEquals(
    JSON.parse(new TextDecoder().decode(base64UrlBytes(header))),
    { alg: "ES256", kid: configuration.keyId },
  );
  const claims = JSON.parse(
    new TextDecoder().decode(base64UrlBytes(payload)),
  );
  assertEquals(claims.iss, configuration.teamId);
  assertEquals(claims.iat >= before && claims.iat <= after, true);
  assertEquals(base64UrlBytes(signature).length, 64);
  assertEquals(
    await crypto.subtle.verify(
      { name: "ECDSA", hash: "SHA-256" },
      keyPair.publicKey,
      base64UrlBytes(signature),
      new TextEncoder().encode(`${header}.${payload}`),
    ),
    true,
  );

  const config = { ...configuration, privateKey };
  assertEquals(await createApnsProviderToken(config), token);
  const realNow = Date.now;
  Date.now = () => realNow() + 41 * 60 * 1000;
  try {
    const renewed = await createApnsProviderToken(config);
    assertEquals(renewed === token, false);
  } finally {
    Date.now = realNow;
    forgetApnsProviderToken();
  }
});

Deno.test("successful APNs post resolves durable work without leaking identifiers", async () => {
  const calls: Array<{ name: string; args: Record<string, unknown> }> = [];
  let sentRequest: Request | undefined;
  const client: NotificationRpcClient = {
    rpc: (name, args) => {
      calls.push({ name, args });
      if (name === "lease_competition_notification_work") {
        return Promise.resolve({ data: { items: [item] }, error: null });
      }
      return Promise.resolve({ data: true, error: null });
    },
  };
  const response = await sendCompetitionNotificationHandler(
    request('{"batchSize":10}'),
    dependencies(client, (outbound) => {
      sentRequest = outbound;
      return Promise.resolve(new Response(null, { status: 200 }));
    }),
  );

  assertEquals(response.status, 200);
  assertEquals(await response.json(), {
    leasedCount: "1",
    sentCount: "1",
    retriedCount: "0",
    invalidTokenCount: "0",
    discardedCount: "0",
    unresolvedCount: "0",
  });
  assertEquals(calls, [
    {
      name: "lease_competition_notification_work",
      args: {
        batch_size: 10,
        lease_seconds: 180,
        supports_friends: true,
        supports_badge: true,
      },
    },
    {
      name: "resolve_competition_notification_work",
      args: {
        work_id: item.workId,
        lease_token: item.leaseToken,
        outcome: "sent",
        retry_after_seconds: null,
      },
    },
  ]);
  assertEquals(
    sentRequest?.url,
    `https://api.sandbox.push.apple.com/3/device/${item.apnsToken}`,
  );
  assertEquals(sentRequest?.method, "POST");
  assertEquals(
    sentRequest?.headers.get("authorization"),
    "bearer provider-jwt",
  );
  assertEquals(sentRequest?.headers.get("apns-topic"), configuration.topic);
  assertEquals(sentRequest?.headers.get("apns-push-type"), "alert");
  assertEquals(sentRequest?.headers.get("apns-id"), item.workId);
  const expiration = Number(
    sentRequest?.headers.get("apns-expiration"),
  );
  const now = Math.floor(Date.now() / 1000);
  assertEquals(
    Number.isInteger(expiration) && expiration >= now + 3500 &&
      expiration <= now + 3600,
    true,
  );
  assertEquals(
    sentRequest?.headers.get("apns-collapse-id"),
    `healthcomp:${item.competitionId}`,
  );
  assertEquals(JSON.parse(await sentRequest!.text()), testAlertPayload);
});

Deno.test("bounded APNs batch starts sends concurrently within its lease", async () => {
  const secondItem = {
    ...item,
    workId: "c1000000-0000-4000-8000-000000000002",
    leaseToken: "c2000000-0000-4000-8000-000000000002",
    semanticId: item.semanticId + ":second",
  };
  let activeSends = 0;
  let maximumActiveSends = 0;
  const client: NotificationRpcClient = {
    rpc: (name) => {
      if (name === "lease_competition_notification_work") {
        return Promise.resolve({
          data: { items: [item, secondItem] },
          error: null,
        });
      }
      return Promise.resolve({ data: true, error: null });
    },
  };

  const response = await sendCompetitionNotificationHandler(
    request('{"batchSize":2}'),
    dependencies(client, async () => {
      activeSends += 1;
      maximumActiveSends = Math.max(maximumActiveSends, activeSends);
      await new Promise((resolve) => setTimeout(resolve, 10));
      activeSends -= 1;
      return new Response(null, { status: 200 });
    }),
  );

  assertEquals(response.status, 200);
  assertEquals(maximumActiveSends, 2);
});

Deno.test("APNs invalid-token response revokes only through durable resolution", async () => {
  const resolutions: Record<string, unknown>[] = [];
  const client: NotificationRpcClient = {
    rpc: (name, args) => {
      if (name === "lease_competition_notification_work") {
        return Promise.resolve({ data: { items: [item] }, error: null });
      }
      resolutions.push(args);
      return Promise.resolve({ data: true, error: null });
    },
  };
  const response = await sendCompetitionNotificationHandler(
    request(),
    dependencies(
      client,
      () => Promise.resolve(new Response(null, { status: 410 })),
    ),
  );

  assertEquals(response.status, 200);
  assertEquals(resolutions, [{
    work_id: item.workId,
    lease_token: item.leaseToken,
    outcome: "invalid_token",
    retry_after_seconds: null,
  }]);
  assertEquals(await response.json(), {
    leasedCount: "1",
    sentCount: "0",
    retriedCount: "0",
    invalidTokenCount: "1",
    discardedCount: "0",
    unresolvedCount: "0",
  });
});

Deno.test("APNs BadDeviceToken response uses token-safe revocation", async () => {
  const resolutions: Record<string, unknown>[] = [];
  const client: NotificationRpcClient = {
    rpc: (name, args) => {
      if (name === "lease_competition_notification_work") {
        return Promise.resolve({ data: { items: [item] }, error: null });
      }
      resolutions.push(args);
      return Promise.resolve({ data: true, error: null });
    },
  };
  const response = await sendCompetitionNotificationHandler(
    request(),
    dependencies(client, () =>
      Promise.resolve(
        Response.json({ reason: "BadDeviceToken" }, { status: 400 }),
      )),
  );

  assertEquals(response.status, 200);
  assertEquals(resolutions[0], {
    work_id: item.workId,
    lease_token: item.leaseToken,
    outcome: "invalid_token",
    retry_after_seconds: null,
  });
});

Deno.test("transient APNs response schedules a bounded durable retry", async () => {
  const resolutions: Record<string, unknown>[] = [];
  const client: NotificationRpcClient = {
    rpc: (name, args) => {
      if (name === "lease_competition_notification_work") {
        return Promise.resolve({ data: { items: [item] }, error: null });
      }
      resolutions.push(args);
      return Promise.resolve({ data: true, error: null });
    },
  };
  const response = await sendCompetitionNotificationHandler(
    request(),
    dependencies(client, () =>
      Promise.resolve(
        new Response(null, {
          status: 429,
          headers: { "retry-after": "120" },
        }),
      )),
  );

  assertEquals(response.status, 200);
  assertEquals(resolutions[0], {
    work_id: item.workId,
    lease_token: item.leaseToken,
    outcome: "retry",
    retry_after_seconds: 120,
  });
});

Deno.test("network failure leaves no in-memory claim and schedules retry", async () => {
  const resolutions: Record<string, unknown>[] = [];
  const client: NotificationRpcClient = {
    rpc: (name, args) => {
      if (name === "lease_competition_notification_work") {
        return Promise.resolve({ data: { items: [item] }, error: null });
      }
      resolutions.push(args);
      return Promise.resolve({ data: true, error: null });
    },
  };
  const response = await sendCompetitionNotificationHandler(
    request(),
    dependencies(client, () => Promise.reject(new Error("offline"))),
  );

  assertEquals(response.status, 200);
  assertEquals(resolutions[0], {
    work_id: item.workId,
    lease_token: item.leaseToken,
    outcome: "retry",
    retry_after_seconds: 60,
  });
});

Deno.test("malformed lease projection fails closed and sends nothing", async () => {
  let didSend = false;
  const client: NotificationRpcClient = {
    rpc: () =>
      Promise.resolve({
        data: { items: [{ ...item, recipientProfileId: "private" }] },
        error: null,
      }),
  };
  const response = await sendCompetitionNotificationHandler(
    request(),
    dependencies(client, () => {
      didSend = true;
      return Promise.resolve(new Response(null, { status: 200 }));
    }),
  );

  assertEquals(response.status, 502);
  assertEquals(didSend, false);
  assertEquals(await response.json(), {
    error: {
      code: "notification_worker_unavailable",
      message: "Notification worker unavailable",
    },
  });
});

Deno.test("control characters in semantic IDs fail closed before APNs", async () => {
  let didSend = false;
  const client: NotificationRpcClient = {
    rpc: () =>
      Promise.resolve({
        data: { items: [{ ...item, semanticId: item.semanticId + "\n" }] },
        error: null,
      }),
  };
  const response = await sendCompetitionNotificationHandler(
    request(),
    dependencies(client, () => {
      didSend = true;
      return Promise.resolve(new Response(null, { status: 200 }));
    }),
  );

  assertEquals(response.status, 502);
  assertEquals(didSend, false);
});

Deno.test("Friends alerts have only the friends route and generic text", () => {
  for (
    const [kind, title] of [
      ["friend_request", "You have a new friend request."],
      ["friend_accepted", "Your friend request was accepted."],
    ] as const
  ) {
    assertEquals(
      competitionNotificationPayload({ competitionId: null, kind }),
      {
        aps: { alert: { title }, sound: "default", "thread-id": "friends" },
        "healthcomp.route.v": 1,
        "healthcomp.route.kind": "friends",
      },
    );
  }
});

Deno.test("Friends items require an explicit installation capability and null competition", async () => {
  for (const kind of ["friend_request", "friend_accepted"] as const) {
    for (const capability of [true, false, undefined]) {
      let sends = 0;
      const friend = {
        ...item,
        kind,
        competitionId: null,
        ...(capability === undefined ? {} : { supportsFriends: capability }),
      };
      const client: NotificationRpcClient = {
        rpc: (name) =>
          Promise.resolve({
            data: name === "lease_competition_notification_work"
              ? { items: [friend] }
              : true,
            error: null,
          }),
      };
      const deps = dependencies(client, () => {
        sends++;
        return Promise.resolve(new Response(null, { status: 200 }));
      });
      deps.payload = competitionNotificationPayload;
      const response = await sendCompetitionNotificationHandler(
        request(),
        deps,
      );
      assertEquals(response.status, capability === true ? 200 : 502);
      assertEquals(sends, capability === true ? 1 : 0);
    }
  }
});

Deno.test("new sender falls back only for a missing lease overload before migration", async () => {
  for (const code of ["PGRST202", "42501"]) {
    const calls: Record<string, unknown>[] = [];
    const client: NotificationRpcClient = {
      rpc: (_name, args) => {
        calls.push(args);
        if (calls.length <= 2) {
          return Promise.resolve({
            data: null,
            error: { code, message: "unavailable" },
          });
        }
        return Promise.resolve({
          data: calls.length === 3 ? { items: [item] } : true,
          error: null,
        });
      },
    };
    const deps = dependencies(client);
    deps.payload = competitionNotificationPayload;
    const response = await sendCompetitionNotificationHandler(request(), deps);
    assertEquals(response.status, code === "PGRST202" ? 200 : 502);
    assertEquals(calls.length, code === "PGRST202" ? 4 : 1);
    if (code === "PGRST202") {
      assertEquals(calls[0], {
        batch_size: 25,
        lease_seconds: 180,
        supports_friends: true,
        supports_badge: true,
      });
      assertEquals(calls[1], {
        batch_size: 25,
        lease_seconds: 180,
        supports_friends: true,
      });
      assertEquals(calls[2], { batch_size: 25, lease_seconds: 180 });
    }
  }
});

Deno.test("badgeCount attaches aps.badge for supported installations and omits it for legacy ones", async () => {
  assertEquals(
    competitionNotificationPayload({
      competitionId: item.competitionId,
      kind: "challenge_received",
      badgeCount: 2,
    }),
    {
      aps: {
        alert: {
          title: "New challenge",
          body: "Open HealthComp to accept or decline.",
        },
        sound: "default",
        "thread-id": `competition:${item.competitionId}`,
        badge: 2,
      },
      "healthcomp.route.v": 1,
      "healthcomp.route.kind": "competition",
      "healthcomp.route.competitionID": item.competitionId,
    },
  );
  assertEquals(
    competitionNotificationPayload({
      competitionId: item.competitionId,
      kind: "match_cancelled",
      badgeCount: 0,
    }),
    {
      aps: {
        alert: { title: "Match cancelled" },
        sound: "default",
        "thread-id": `competition:${item.competitionId}`,
        badge: 0,
      },
      "healthcomp.route.v": 1,
      "healthcomp.route.kind": "competition",
      "healthcomp.route.competitionID": item.competitionId,
    },
  );
  assertEquals(
    competitionNotificationPayload({
      competitionId: null,
      kind: "friend_request",
      badgeCount: 3,
    }),
    {
      aps: {
        alert: { title: "You have a new friend request." },
        sound: "default",
        "thread-id": "friends",
        badge: 3,
      },
      "healthcomp.route.v": 1,
      "healthcomp.route.kind": "friends",
    },
  );

  const sentBodies: Record<string, unknown>[] = [];
  const client: NotificationRpcClient = {
    rpc: (name) =>
      Promise.resolve({
        data: name === "lease_competition_notification_work"
          ? {
            items: [
              { ...item, kind: "challenge_received", badgeCount: 4 },
              {
                ...item,
                workId: "22222222-2222-4222-8222-222222222222",
                semanticId:
                  "healthcomp.server-notification:v1:friend-request:1",
                competitionId: null,
                kind: "friend_request",
                supportsFriends: true,
                badgeCount: 1,
              },
            ],
          }
          : true,
        error: null,
      }),
  };
  const deps = dependencies(client, async (req) => {
    sentBodies.push(await req.json());
    return new Response(null, { status: 200 });
  });
  deps.payload = competitionNotificationPayload;
  const response = await sendCompetitionNotificationHandler(request(), deps);
  assertEquals(response.status, 200);
  assertEquals((sentBodies[0].aps as Record<string, unknown>).badge, 4);
  assertEquals((sentBodies[1].aps as Record<string, unknown>).badge, 1);
});

Deno.test("invalid badgeCount values fail closed before APNs", async () => {
  for (const badBadge of [-1, 1.5, "2", null, 10_001]) {
    let sends = 0;
    const client: NotificationRpcClient = {
      rpc: () =>
        Promise.resolve({
          data: {
            items: [{
              ...item,
              kind: "challenge_received",
              badgeCount: badBadge,
            }],
          },
          error: null,
        }),
    };
    const deps = dependencies(client, () => {
      sends++;
      return Promise.resolve(new Response(null, { status: 200 }));
    });
    deps.payload = competitionNotificationPayload;
    const response = await sendCompetitionNotificationHandler(request(), deps);
    assertEquals(response.status, 502);
    assertEquals(sends, 0);
  }
});
