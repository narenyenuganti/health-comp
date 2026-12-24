# HealthComp Production Beta Verification Checklist

## Controlled-beta delivery checkpoint — October 28, 2026

The selected production TestFlight build is **1.0.2 (1)** from
`9145b3199ea4245cf63007a6fdca6346edd31521`. External **Friends Beta** now shows
**Testing**. The signed distribution package, state-preserving phone updates
and current two-client account/match UI are qualified in the
[delivery evidence](production-beta-evidence.md#controlled-beta-delivery-checkpoint--october-28-2026).
This is not a completed scoring smoke test or general production readiness.

The remaining live check is an available, server-accepted production score
and its matching companion readback in the existing competition. The phone
currently reports unavailable Activity source data; the cause is not established.
Confirm genuinely available Watch Activity before another ordinary scoring
check. Do not substitute matching screens, CI, installation metadata or a
displayed zero for accepted-score evidence. No new competition, account switch,
key reset, reinstall or debugger is needed for this next check.

Then finish the evidence-backed handoff and audit the four retained completion
items below. Earlier dated checkpoints remain historical; the owner-approved
deferrals are unchanged and are not passes.

## Controlled friends beta scope — October 24, 2026

The owner approved a smaller completion boundary: **a controlled beta for 2–5
invited friends**, rather than full production qualification for up to25people.
This section is the current scope of this rollout and supersedes conflicting
completion requirements in the dated checkpoints below. It is not a test pass,
a claim of general production readiness, or permission to weaken safeguards.

### Deferred qualification

| Qualification removed from this beta's completion requirements | Accepted limitation |
| --- | --- |
| Same-phone removal/reinstall, replacement App Attest enrollment and retired-installation isolation | Recovery after reinstall remains physically unverified and may need manual assistance. |
| Complete live seven-day cycle, both final confirmations and matching stable results on two clients | Full live finalization remains unverified. Keep the existing competition running; its completion date does not block this beta. |
| Exhaustive APNs delivery and tap routing across foreground, background and terminated states | Notifications are best-effort in this beta; some delivery or navigation cases remain unverified. |
| Actual hosted backup/restore and forward-repair rehearsal | Recoverability is unverified and beta data could be lost. Paid recovery setup stays held. |
| Additional live adversarial/replay qualification beyond the existing automated and rollback checks | Real-device assurance is limited; the underlying validation and isolation protections remain enabled. |

The earlier physical account-deletion test waiver and universal-link deferral
remain in effect. Preserve their **SKIPPED / UNVERIFIED** and **DEFERRED** labels.
Do not turn any deferred test into PASS or delete its historical evidence.

### Remaining completion checklist

- [ ] **Release configuration:** qualify the intended beta backend and its
  authentication, scoring, notification and integrity configuration against the
  selected release source. Preserve participant isolation, raw HealthKit data
  on-device, server validation, profile-scoped cleanup and existing tests.
- [ ] **Privacy and distribution:** reconcile the selected artifact/provider
  behavior, publish accurate policy and in-app/store links and declarations,
  and complete the applicable TestFlight Beta Review. The smaller cohort
  is not a substitute for these checks or Apple's acceptance.
- [ ] **Deliver and smoke-test the actual build:** create the signed archive
  and export, complete TestFlight upload/processing/review as applicable, and
  verify install, sign-in, invitation and scoring through a short two-account
  smoke test. Do not recreate the full seven-day qualification requirement.
- [ ] **Record the handoff:** identify the delivered source/build/environment,
  support route and accepted limitations, with each remaining claim backed by
  an appropriate receipt. Freeze new features during this closeout.

Keep the clean automated backend/Core/iOS/Release/secret/privacy matrix and
existing passing behavior. Rerun checks only as required by the actual changes;
documentation changes do not require another physical scoring attempt.
No new competition, key reset, destructive phone operation or timed-reference
diagnostic is needed merely to close a deferred gate. Apple Support contact
and advance eligibility inquiries are out of scope; paid setup remains held.
This scope change does not authorize a purchase,
enrollment change, account deletion or production data destruction.

Complete this controlled-beta goal only when all four retained checklist items
are verified. Broader production-readiness claims require a separate resolution
of the deferred qualifications.

### Distribution decision — October 25, 2026

The owner chose to proceed through normal TestFlight Beta Review using the
existing membership, without an advance Apple Support eligibility inquiry.
Prepare truthful privacy disclosures and submit through the ordinary review
process. This is authorization to pursue review, not a claim that Apple has
accepted the app or confirmed individual-membership eligibility. If Apple
requires a response, agreement or account change, report the actual requirement;
do not change enrollment or make a payment automatically.

## Private beta scope exception October 4 2026

The owner removed physical account-deletion verification from the required
beta tests: server completion, local cleanup and post-deletion anonymized-history
readback are **SKIPPED / UNVERIFIED**, not PASS. Do not delete an account for
this test. The deletion feature, automated coverage and privacy/history
safeguards remain unchanged. This exception supersedes the deletion-test
requirement in the dated checkpoints below, not their historical observations.

The [recovery runbook](../runbooks/backup-restore.md#private-beta-deletion-test-exception)
records the matching boundary. Actual recovery, protection against resurrecting
deleted identities, and all other unwaived qualification gates remain open.
This is a scope decision, not a runtime receipt or production-readiness claim.

## iOS CI evidence on main — November 1, 2026

iOS CI no longer runs on every push to main. It runs on pull requests that
change anything outside docs/, web/, supabase/ (except shared test fixtures)
and README.md, daily on main at 01:37 UTC, and on demand. The
merged-main and exact-main iOS runs cited in earlier checkpoints
came from the old push trigger. For new exact-main iOS evidence, start a run
after the merge with `gh workflow run ci.yml --ref main` and cite that run, or a
nightly run, only when its head commit is the cited commit. Pull requests run two jobs: core
with the unsigned Release device build, and the Debug app tests with one UI test
per main flow. The Staging job, the Staging device build and more UI tests run
daily or via `gh workflow run`. The Sunday run, or
`gh workflow run ci.yml --ref main -f ui_tests=weekly`, executes every UI test.
There is no Debug device build. Backend CI still runs on every push to main.

## Current qualification checkpoint — October 23, 2026 UTC

**Not production-ready.** Staging now has a fresh accepted score bound to the
current installation/key, counter advancement across a sampled window, and
rollback-only consumed-capability rejection. These do not prove UI causality,
captured-byte HTTP/cryptographic replay rejection or replacement enrollment.

- **Source qualification:** [PR #164](https://github.com/narenyenuganti/health-comp/pull/164)
  merged as `e92970ab98036d48f75365884da8c6cc92bd81ae`. The reviewed and merged
  trees are identical. The reviewed-head Backend and iOS matrices passed.
  Merged-main [Backend CI](https://github.com/narenyenuganti/health-comp/actions/runs/39913831861)
  and
  [iOS CI](https://github.com/narenyenuganti/health-comp/actions/runs/39913831824)
  also passed. Completed logs qualify 22 pgTAP files / 849 assertions twice,
  151 Deno passes / zero failures / one gated ignore, one separate raw-worker
  regression, 15 real-JWT HTTP tests, 20 rollback assertions with zero synthetic
  rows and ten support tests. iOS qualifies 246 Core tests in each of Debug and
  Release, 635 app tests, 11 selected UI tests, 83 release-style Staging tests
  and three unsigned device builds. Clean-source verification and dedicated CI
  Simulator cleanup passed. These do not qualify a signed release export.
- **Verifier fix and deployment:** a pinned, public, signed extended-assertion
  fixture failed before the change and passes with exact `0xC0` accepted alongside
  existing `0x80`. Other validation and legacy forms remain unchanged. Only
  `submit-score-revision` advanced to ACTIVE version 18. All four returned source
  assets match the merged source; the other eleven Functions and their gateway
  settings are unchanged. No application update, account/key reset or production
  change was made. The public fixture does not reveal the phone's actual flag.
- **Normal physical-app observation:** after confirmed phone availability, the
  existing Staging app showed Day 3 Activity and today's points. One attempted
  pull-to-refresh showed no observed indicator; the score had changed during
  foreground use before that gesture. Do not attribute acceptance to the gesture.
  The expired Activity observation was not rearmed. No debugger, reinstall,
  sign-in or account change occurred. Mirroring was minimized and the phone
  released before the separate hosted query.
- **Separate hosted comparison:** read-only, repeatable-read aggregate queries
  at 07:12 and 07:22 UTC selected the unique October 21–27 cycle. The invitee
  gained three revisions, one covered day, one latest available day and one
  latest assertion-backed day. It now has 15 revisions covering three days,
  two latest available days, one assertion-backed day and one enrollment-backed
  day. Those proof classifications can overlap; do not add them. Creator
  revisions remain zero and no result exists. The stored-chain query does not
  independently reverify proof bytes, bind the phone/key, or prove counter
  advancement or replay resistance.

### Later bound physical observation — October 23, 23:15 UTC

- A separate 07:45 UTC aggregate readback closed the creator's earlier
  missing-score gap: both participants had available accepted score days in the
  same October 21–27 cycle. This was not yet an exact phone/key counter pair.
- Before the later physical visit, native checks bound one running process,
  profile, active installation and existing key. Foregrounding the existing
  app and one **Check Activity Now** invocation were followed by the same-bound
  counter advancing 10 to 11, one new available revision and one new consumed
  assertion chain. The strict rollback query bound a unique fresh accepted
  score to that existing key, with six passing aggregate assertions.
- Consumed-context and consumed-grant operations failed closed while their
  capabilities were still unexpired; protected state was unchanged and the
  transaction rolled back. This is stored-argument database-contract evidence,
  not captured-byte HTTP replay or independent proof-byte verification.
- The Activity observation completed with zero read/reconciliation failures,
  three unchanged accepted revisions and zero enqueues. Foreground catch-up
  may have submitted before the button; do not attribute the new row or counter
  increment to that gesture. Sampled process/profile equality is not continuous
  process lifetime, source-inode continuity or an on-device executable hash.
- The observation was cleared and Mirroring minimized; the reader is terminal
  and private copies were removed. No debugger, reinstall, account/key change,
  new competition or production action occurred in this later visit.

Next: qualify replacement enrollment/isolation and remaining physical/release
gates. Preserve the current match and history; do not repeat unchanged Activity,
reset keys or revive the debugger/timed-copy workflow. Replacement should occur
before final confirmation while an eligible score can still enroll the new key;
completed matches stop publishing scores. Normal sign-out may also invalidate
the preserved Simulator account's session, requiring reauthentication. October 28
Pacific opens the stable two-client final-result check, not an automatic pass.
Current-installation APNs routing, hosted recovery, qualified privacy publication,
signed distribution and production promotion remain open. Paid setup and Apple
Support remain held; physical deletion is owner-skipped and universal links
deferred, not PASS. See the
[current evidence ledger](production-beta-evidence.md#current-qualification-checkpoint--october-23-2026-utc).

## Previous qualification checkpoint — October 22, 2026 UTC

**Not production-ready.** The current source matrix and one normal Activity
read are verified; a fresh score-linked App Attest assertion/replay pass is not.

- **Automated source matrix:** merged main
  `3c155c89b97c9af527f9a8670877b2e1c20c7996` passed
  [Backend CI](https://github.com/narenyenuganti/health-comp/actions/runs/39779485955)
  and [iOS CI](https://github.com/narenyenuganti/health-comp/actions/runs/39779485964).
  Completed logs qualify 22 pgTAP files / 849 assertions twice, 150 Deno passes /
  zero failures / one gated ignore, one separate regression, 15 real-JWT HTTP
  tests, 20 rollback assertions with zero synthetic rows, and ten support-link
  tests. iOS qualifies 246 Core tests in each of Debug and Release, 635 app tests,
  11 selected UI tests, 83 release-style Staging tests and three unsigned device
  builds. Clean-source verification and dedicated CI Simulator cleanup passed.
- **Scoped Staging deployment:** only `submit-score-revision` advanced to ACTIVE
  version 17 from `04d1792`. Four returned source assets matched that commit;
  the other eleven Function versions and authentication settings were unchanged.
  This adds fixed rejection diagnostics, not new acceptance rules. The boot
  probe reached the expected invalid-request response, not authenticated scoring.
- **Normal Activity read:** the signed Staging package from `03e1998` was
  over-installed without uninstalling. One profile root and 26 file-name
  metadata entries were preserved; file-content equality and on-device executable
  hashing were not established. One **Check Activity Now** invocation completed
  the existing refresh/read path without a debugger or manual refresh gesture.
  Across that refresh, two revisions' wire hashes matched locally visible
  accepted rows, zero new revisions were queued, and no read/reconciliation failure
  was reported.
  These counters do not bind the read to one competition or prove fresh hosted
  acceptance. The observation was cleared and the phone released.
- **Separate hosted inventory:** one read-only, repeatable-read query found the
  unique October 21–27 cycle, two accepted participants and two elapsed days.
  The creator had no revisions. The invitee had four revisions covering two
  days, one latest available day classified as enrollment-backed by the query,
  and zero latest assertion-backed days. No result existed. This does not bind
  the query to the current phone, reverify proof bytes or establish counter advancement,
  replay resistance or refresh causality.
- **Website verifier:** [PR #162](https://github.com/narenyenuganti/health-comp/pull/162)
  fixes a false rejection of the Cloudflare-protected support-email link. Its
  exact reviewed and merged trees match; ten offline tests and all seven live
  Staging website checks passed. No site content or application behavior changed.
  This is not physical universal-link evidence.

Next: after genuinely new Watch Activity and confirmed phone availability, use
the existing normal-app check once and inspect its bounded result before any
further action. Do not reset keys, replay an unchanged refresh, replace the
October 21–27 match or revive the debugger/timed-copy workflow. The calendar
boundary on October 28 opens the final-result check; it does not pass it.
Creator scoring, score-linked assertion/replay, replacement enrollment, stable
two-client results, current-installation APNs routing, hosted recovery, qualified
privacy publication, signed distribution and production promotion remain open.
Paid setup and Apple Support remain held; physical deletion is owner-skipped
and universal links deferred, not PASS. See the
[previous evidence ledger](production-beta-evidence.md#previous-qualification-checkpoint--october-22-2026-utc).

## Earlier qualification checkpoint — October 22, 2026 UTC

**Not production-ready.** The App Attest compatibility fix is integrated and
deployed to Staging; physical acceptance remains unverified.

- **Automated source matrix:** merged main
  `d897a73f9425ab6c141549695672fbba065d1322` passed
  [Backend CI](https://github.com/narenyenuganti/health-comp/actions/runs/39691971124)
  and [iOS CI, attempt 2](https://github.com/narenyenuganti/health-comp/actions/runs/39691971125/attempts/2),
  plus Cloudflare Pages. Completed logs qualify 22 pgTAP files / 849 assertions
  twice, 146 Deno passes / zero failures / one gated ignore, the separate raw
  dependency worker and 15 real-JWT HTTP tests. iOS qualifies 246 Core tests in
  each of Debug and Release, 635 app tests, 11 selected UI tests, 72 release-style
  Staging tests and three unsigned Debug/Staging/Release device builds. Original
  PR and main UI failures remain recorded; unchanged-code retries passed without
  weakening assertions or timeouts. Their causes are not confirmed.
- **Narrow verifier change:** [PR #157](https://github.com/narenyenuganti/health-comp/pull/157)
  accepts exactly the existing AT flag or AT+ED with a strict trailing extension
  map. Other flag combinations remain rejected; certificate, nonce, identity,
  key and counter validation are unchanged. The modified public fixture reaches
  nonce rejection, not full cryptographic acceptance or proof of the phone's
  actual flag byte.
- **Scoped Staging deployment:** only `submit-score-revision` advanced from
  ACTIVE version 15 to 16, preserving its gateway configuration. Four returned
  source assets matched `d897a73`; target metadata stayed stable around readback
  and the credential-free boot probe, and all other eleven Function versions and
  authentication settings were unchanged. The probe returned the expected
  invalid-schema HTTP 400 before authentication. Downloaded scratch was removed.
  No deployed lockfile was returned: dependency-graph equality is unproved.
- **Physical check incomplete:** normal activation showed the existing Day 1
  competition. Mirroring then rejected the sole refresh tool invocation with
  `noWindowsAvailable`; refresh execution was not confirmed or repeated. Two
  independent aggregate queue snapshots remained unchanged: the prior terminal
  Day 1 rejection was preserved, with no pending or accepted target entry. This
  does not prove a new request reached version 16 or that the patch failed.
  No debugger, reinstall, account/key reset or production action occurred.

Next: restore normal phone UI access and verify a genuinely new eligible score
through the ordinary app path. Never reset the terminal entry or fabricate an
Activity change. Preserve the October 21–27 match and completed history. The
score-linked App Attest/replay, replacement enrollment, stable two-client result,
full APNs, recovery, privacy publication, signed distribution and production gates
remain open. Paid setup and Apple Support remain held; physical deletion is
owner-skipped and universal links deferred, not PASS. See the
[earlier evidence ledger](production-beta-evidence.md#earlier-qualification-checkpoint--october-22-2026-utc).

## Historical qualification checkpoint — October 21, 2026 UTC

**Not production-ready.** This checkpoint advances automated source and hosted
database evidence, not the physical scoring or release gates. Earlier receipts
retain their original artifact, time and scope.

- **Automated source matrix:** exact merged main
  `a5809f94b35181d10058740b2997764b1107d779` passed
  [Backend CI](https://github.com/narenyenuganti/health-comp/actions/runs/39522270468)
  and [iOS CI](https://github.com/narenyenuganti/health-comp/actions/runs/39522270716).
  Backend ran 22 pgTAP files / 849 assertions twice, the isolated 20/v2 rollback
  verifier, 143 Deno tests, a separate 15-test real-JWT HTTP gate and one offline
  App Attest regression. The Deno suite's one gated ignore was exercised in the
  separate HTTP gate. iOS passed 246 Core tests in each of Debug and Release,
  635 app unit tests, 11 selected UI tests, 72 release-style Staging tests,
  unsigned Debug/Staging/Release device builds, deterministic generation and
  privacy/diagnostic checks. Cloudflare Pages also passed. These are CI results,
  not signed archive/export, hosted recovery or physical-service qualification.
- **Hosted database adversarial boundary:** after exact-source approval, native
  `psql` executed `scripts/staging-adversarial-rollback.sql` from `a5809f9` against
  `healthcomp-staging` over hostname-verified TLS with the pinned current CA.
  The sole retained aggregate receipt passed all 20/v2 assertions, reported
  explicit rollback, zero synthetic rows remaining and no private values returned.
  Its exact six-field schema was independently validated. This adds the five
  recipient assertions to the historical 15/v1 boundary: same-request creation,
  duplicate pending-recipient denial, fresh creation's 24-hour expiry,
  wrong-recipient denial and denial at the synthetic expiry boundary. It does
  not prove live Edge concurrency, physical scoring or cryptographic assertion
  replay. Temporary synthetic writes were rolled back; no production action or
  phone use occurred. Do not repeat the completed attempt.
- **One live recipient happy path:** on October 20 UTC, one invitation between
  the two existing test accounts was accepted into the same scheduled match on
  the Simulator and physical phone. Both rendered October 21–27 in
  `America/Los_Angeles`; Day 1 opens October 21 at 07:00 UTC. Exact claim-request
  count was not proved. This restores a future scoring target, not a scoring or
  stable-result pass, nor full live adversarial/concurrency coverage. Preserve
  all completed history; do not create another match to replace this one.
- **Runtime source unchanged:** application/configuration and Function source
  are unchanged from `7839acb`. The dated package/deployed-asset observations in
  the October 20 checkpoint remain limited to their original scope; this
  test/documentation-only source advance does not establish a new installation.

Next: after this diagnostic match's actual Day 1 boundary and fresh phone
availability, use the existing normal-app path to diagnose the real submission
failure. Do not revive the disabled debugger or retired timed-reference workflow.
Score-linked App Attest acceptance/replay and replacement enrollment, matching
stable results on both clients, full APNs binding/routes, genuine contained
recovery, qualified privacy publication, signed release/distribution and production
promotion remain open. Paid setup and Apple Support contact remain held. Physical
deletion is owner-skipped and universal links are deferred, not PASS.

The [evidence ledger](production-beta-evidence.md#historical-qualification-checkpoint--october-21-2026-utc)
records the private receipt hashes and observation-time limits. No private receipt
bodies, identifiers, request references, tokens or Health values are published.

## Historical qualification checkpoint — October 20, 2026 UTC

**Not production-ready.** These findings supersede the selected source and
installation pointers below, not the limits of earlier observations.

- **Automated source matrix:** exact merged main
  `7839acb2d8eb875499f79961350f04da80a262ab` passed
  [Backend CI](https://github.com/narenyenuganti/health-comp/actions/runs/39350919475)
  and [iOS CI](https://github.com/narenyenuganti/health-comp/actions/runs/39350919239).
  Completed job steps cover backend boundaries/migrations/functions, deterministic
  project generation, Core Debug/Release, app/UI and release-style Staging tests,
  privacy/diagnostic checks, and unsigned device configurations. No signed archive,
  live scoring or production qualification is inferred from those checks.
- **Current Staging packages:** the physical update succeeded without uninstalling;
  one profile root and 27 profile-relative metadata entries were preserved.
  File contents, the on-device executable hash and account authentication were not
  reverified by that install. The Simulator's installed executable matched its
  qualified `7839acb` package. Neither installation proves score acceptance. The
  debugger reader remains disabled; the failed timed human Terminal/reference
  workflow is retired, not a required beta workflow.
- **Deployed scoring source:** four returned assets from ACTIVE Staging
  `submit-score-revision` version 15 matched `7839acb` byte-for-byte, with selected
  metadata unchanged around the download. No deployed lockfile was returned;
  dependency-graph equality and successful score submission remain unproved.
- **Existing backend notification delivery:** four existing result-notification
  references were checked once each in Apple's Development delivery logs for the
  Staging bundle. Every returned reference/environment matched. One event table
  reported target-device delivery; three reported offline storage then expiry.
  No new notification was sent. This is a narrow backend-recorded notification
  delivery finding, not exact-current phone/installation binding or a full APNs
  pass: foreground/background/terminated tap routing remains unqualified. The UI
  lookup set was not an identifier-level join to the earlier aggregate inventory
  or a pinned database snapshot.
- **Scoring reproduction prerequisite:** a read-only, repeatable-read aggregate
  inventory anchored by the unique October 11 schedule found two accepted
  participants, four shared competitions and four frozen results, with no reusable
  current or future scheduled cycle. Completed matches do not exercise new-score
  submission. Preserve those results; do not reopen history, force terminal
  retries, change keys or invent unavailable scores to manufacture a pass.

Next: establish a valid scoring reproduction and diagnose the actual submission
failure before another seven-day qualification attempt. A diagnostic match is
not evidence replacing any earlier result. Live recipient creation/acceptance,
score-linked App Attest acceptance/replay and replacement enrollment, stable
results on both clients, complete APNs qualification, genuine contained recovery,
qualified privacy publication, signed release/distribution and production
promotion remain open. Paid setup and Apple Support contact remain held.
Physical deletion is owner-skipped and universal links are deferred, not PASS.

The [evidence ledger](production-beta-evidence.md#historical-qualification-checkpoint--october-20-2026-utc)
records the private receipt hashes. No private identifiers, delivery references,
tokens, Health values or private screenshots are published here.

## Historical qualification checkpoint — October 19, 2026 UTC

**Not production-ready.** Source integration, local synthetic recovery and the
Staging recipient backend/Simulator rollout advanced; the preserved October 11–17
competition did not satisfy the stable-result gate. The new physical candidate
remains uninstalled; no new physical-service pass is selected here.

- **Automated source matrix:** exact merged main
  `9f9fb5e6be8637c8e0e64928cbdf034d6efc2e05` passed
  [Backend CI](https://github.com/narenyenuganti/health-comp/actions/runs/39266549008)
  and [iOS CI](https://github.com/narenyenuganti/health-comp/actions/runs/39266549018).
  The complete iOS matrix includes Core Debug/Release, app/UI tests,
  release-style Staging and unsigned Debug/Staging/Release device builds.
  An earlier PR #149 iOS attempt found an empty system share-sheet container;
  unchanged local checks and the exact-head retry passed, but its cause remains
  unconfirmed. No assertion or timeout was relaxed and no app fix is claimed.
- **Recipient invitation source and correction:** PR #148 binds a 24-hour invitation to
  an existing account selected by exact HealthComp account code, prevents duplicate
  pending sender/recipient pairs and fixes long-name presentation. PR #149 updates
  the existing local synthetic recovery harness to the 23-migration schema. Both
  native recovery modes passed locally with history/state/FK and negative controls
  retained. Backend CI syntax-checks that harness; it does not run those populated
  restores. PR #151 corrected deferred-trigger ordering in migration 018; both
  native synthetic recovery modes passed again with the corrected manifest.
  Its exact-head Backend, iOS and Pages checks passed at `446714d`; integrated
  main `6635c22` has the same tree. Neither source integration nor local recovery
  is hosted qualification.
- **Preserved cycle, post-deadline readback:** the October 19 aggregate-only
  read-only receipt scoped by the unique October 11 start day and time zone found
  two accepted participants, zero accepted daily revisions/covered days for each,
  zero stable attestations/results and one `best_available` result after the
  fallback deadline. This is not a fresh private client/profile/key binding or an
  explanation of the submission failure. Waiting cannot make this frozen result
  stable; do not rewrite its deadline/result or invent unavailable submissions.
- **Staging backend promotion, 20:20 UTC:** following explicit approval, exactly
  migration 018 was applied, producing the expected 23-version chain. Four old
  unnamed pending invitations expired; same-process aggregate/ordered-row checks
  preserved all four accepted competitions and related history. Only
  `create-competition-invite` advanced ACTIVE version 5 to version 6, with JWT
  verification still enabled and other Function metadata unchanged. Downloaded
  entry/shared/import-map bytes matched source; no deployed lockfile was returned,
  so dependency-lock/graph equality remains unproved. Catalog checks do not prove
  live recipient creation/acceptance. Older apps cannot create unnamed invitations.
- **Simulator client, 20:38 UTC:** one matching-package install and one normal
  launch completed, with no manual refresh, account switch or invitation action.
  The executable/signature matched the prepared artifact. The install's combined
  path/mode/byte assertion failed and its RAM baseline is gone; original byte
  equality and failure cause remain unproved. Independent stopped Core replay
  passed five journals/147 events and owner binding. The October 11 result is
  completed `best_available` with zero accepted day slots and 14 deadline-missing
  slots, not stable. Ordinary startup network effects were not classified. The
  app was terminated and dedicated Simulator shut down. Physical installation
  and the live recipient flow remain incomplete; the physical reader stays
  disabled and old-install pinned.

Next: diagnose and repair the actual score-submission failure before beginning
another lifecycle. Preserve both profiles and the existing fallback result; a
new competition is not authorized by this checkpoint. Finish the matching
physical-client and live recipient-flow qualification without reapplying 018.
Score-specific App Attest acceptance/replay and replacement enrollment,
backend-triggered APNs delivery/routes, genuine contained recovery, accessible
approved privacy policy, signed release/distribution and production promotion
remain open. Paid setup and Apple Support contact remain held. Physical deletion
is owner-skipped and universal links are deferred, not PASS.

The private operator closeout receipt is
`staging-october11-closeout-2026-10-19.json`, SHA-256
`72fd965148db91df3f72fd9572f75f559ebbe1db27560d0ba1687ec59067a70c`.
It retains aggregate findings, not identities, scores, Health values or proof
material. It names its own source/time/scope and is not a runtime receipt for
the newly integrated source. Historical checkpoints below remain dated evidence.

## Historical qualification checkpoint — October 13, 2026 UTC

**Not production-ready.** This checkpoint updates the source, prepared artifact
and preserved competition pointers only. Older observations below remain scoped
to their named artifact and time; they do not qualify this competition or build.

- **Automated source matrix:** merged source
  `da412f9b5c1c8bdbdd7d9c1039aec02fd960c68c` passed
  [Backend CI](https://github.com/narenyenuganti/health-comp/actions/runs/38368597316)
  and [iOS CI](https://github.com/narenyenuganti/health-comp/actions/runs/38368597399).
  Completed exact-source statuses were rechecked October 13; no run was restarted.
- **Prepared Staging artifact, not installed:** that source includes the reviewed
  one-shot diagnostic cancel method from PR #143. Its new signed Staging package
  passed local signature, configuration, privacy and matching app/dSYM checks.
  Executable SHA-256:
  `60884f451ed999944f1694a36ff9c21877d359b6daa7756eb46f40d84de4e095`.
  The local reader passed synthetic empty/captured debugger checks and both
  independent reviews. Confirmed clearance covers only its operator-owned RAM
  slot, not whole-memory erasure or transport cancellation. No phone installation,
  launch, refresh, debugger attachment or hosted correlation occurred in this
  qualification. Live scoring and the cause of the rejection remain unqualified.
- **Preserved competition:** the October 10 read-only hosted receipt found one
  frozen competition, two accepted participants and one consumed invitation.
  Its schedule is October 11–17 in `America/Los_Angeles`. The stable confirmation
  window opens October 18 at 00:00 Pacific and ends at the October 19 00:00
  Pacific fallback deadline. Those dates are not a successful result receipt.
- **Last dated day-one evidence:** October 12 readbacks found zero daily revision
  rows for either participant in this cycle, including after the owner-reported
  warning-free refresh. The local invitee outbox contained one terminal
  `appAttestRejectedTerminal` entry. The broad rejection log was not correlated
  to an exact phone request; it does not establish the cause. These are historical
  counts, not a fresh October 13 hosted inventory. September scoring passes must
  not be applied to the October cycle.

Next: qualify the approved bounded physical diagnostic and one read-only request
correlation before changing verifier behavior. Preserve both profiles and this
competition; do not create a replacement invitation or reset an account/key.
Then obtain both accounts' seven accepted daily revisions and matching final
commitments, and compare the stable result on both clients within the window.
Missing submissions are not truthfully unavailable revisions; neither may be
invented, and `best_available` must not be relabeled `stable`.

Other open gates remain backend-triggered APNs delivery/routes; score-specific
App Attest acceptance, replay and replacement-installation evidence; contained
real recovery with forward repair; accessible privacy-policy and final signed
release/distribution qualification; and production promotion. The owner-skipped
physical deletion test and deferred universal links are not PASS. This update
authorizes no device, hosted, paid-service, publication or production action.

Privacy-safe operator receipts are retained outside the public repository:

- `stable-cycle-hosted-acceptance-2026-10-10.json`, SHA-256
  `0f44b913c12993ab67850ab3942aa9cd6689521d5786a96373eba15be66762a1`.
- `staging-day1-coverage-2026-10-11.json`, SHA-256
  `8aec792c7ed743945605de5cc1c72796aa8a859b9ee20ca303741269f66faf9d`.
- `staging-live-reader-clearance-2026-10-13.json`, SHA-256
  `12f9370f0a938840f3bad752e1e13c3ef0e5fccb9c0507621ff8875bc53ca34b`.

## Historical qualification checkpoint — October 2, 2026 UTC

**Not production-ready.** Both current participants now have a usable accepted
score, and a fresh physical readback established warm background-observer
receipts. The approved manual notification sequence is also complete within
the limits below, and a paired same-key observation now confirms App Attest
counter advancement. This checkpoint does not close backend-triggered delivery,
replay, deletion, recovery or production gates.

- **Automated source matrix:** merged source
  `a3c9efead9117b0fbbf5e01a2ea8f4923a525560` passed
  [Backend CI](https://github.com/narenyenuganti/health-comp/actions/runs/36773936237)
  and [iOS CI](https://github.com/narenyenuganti/health-comp/actions/runs/36773936310).
  Both completed statuses and the unchanged remote main were rechecked.
- **Physical package:** retained signed Staging source `c93da2c` has the same
  repository tree as `151feb3`. Executable SHA-256:
  `cf3b8c2b040d88c153c14fb149574b2e43b56ef92be3b1f42dfb1d97cfc42147`.
  Its hash, strict signature and provisioning passed; installed bundle/version
  metadata matched. This is not a fresh hash of the executable on the phone.
- **Two-account scoring:** the September 29, 19:33 UTC read-only server inventory
  found two accepted participants, each with one latest available daily revision. Creator
  revisions increased from zero to two; invitee revisions remained five. Both
  have revisions on the two elapsed days, but coverage includes unavailable
  revisions and does not mean both days have usable scores. No result exists yet.
- **Current physical binding:** on September 29 at 19:45 UTC, one phone profile,
  its active sandbox installation and its local development App Attest key matched the creator's
  stored usable revision and consumed assertion chain. The same local bindings
  matched on reread. The existing live creator competition UI was observed without
  a warning; no additional launch or refresh was performed. The account switch
  and earlier refresh were owner-reported. This proves a sampled current binding,
  not refresh causality, counter advancement, cryptographic replay resistance or
  continuous file/process identity. The query's proof counts are scoped to this
  installation/key; a zero for the other participant is not a historical failure.
- **Same-key counter advancement:** on October 2, from `03:15:16.183424Z`
  through `03:19:56.231887Z`, two read-only snapshots matched the same RAM-held
  private profile, active sandbox installation and development key. The counter
  advanced from 32 to 34; scoped revision rows increased from 33 to 35, available
  rows from 31 to 33, and consumed assertion chains from 3 to 4. The saved strict
  aggregate receipt was independently validated, and the reader exited with no
  retained private copies. One refresh gesture was observed during the window,
  without a visible error; callback completion and refresh causality were not
  established. These are same-window findings, not a one-to-one link from each
  counter increment to a newly accepted score, cryptographic replay resistance,
  continuous process/file identity, or replacement-installation qualification.
  Do not repeat this completed counter check or reconstruct its discarded binding.
- **Warm background observer:** after an independently observed foreground-to-Home
  transition, a fresh RAM-only baseline was armed September 30 at
  `04:57:11.992404Z`. Exactly one readback completed at `05:16:55.926614Z`,
  comparing through `05:16:46.229501Z`: 12 new unique, issue-free,
  positive-revision background-classified receipts, all inside the window.
  The sampled executable path, PID and profile matched before and after. At the
  128-receipt cap, 116 baseline rows remained and 12 front rows were evicted under
  the reviewed overlap rule. This establishes the scoped warm-observer readback,
  not continuous process lifetime, source-inode identity, cold-launch provenance,
  server acceptance of a background score, APNs delivery or whole-goal completion.
  Only aggregates and public artifact metadata were retained from this readback.
  The reader exited successfully and its one-shot automation is paused; do not
  reuse the terminal session or reconstruct its private baseline.
- **September 29 scoring/binding privacy and scope:** hosted reads were read-only, repeatable-read and rolled
  back. Only the two named local installation/key state documents were temporarily
  copied and removed. No raw HealthKit data, authentication/push tokens or proof
  signatures were copied or retained. Retained evidence contains only aggregates
  and public artifact metadata. These checks did not change accounts, create an
  invitation, access production, rebuild or reinstall the app.
- **Manual notification sequence:** three approved Development/Sandbox Apple
  Console sends reached the exact Staging installation, with Apple reporting
  device delivery for each. Foreground UI and a foreground-to-Home transition
  were observed for the first two sends. The third followed native developer
  SIGTERM and a sampled zero-process readback, not verified user force-quit or
  continuous process absence. The owner reported both background and terminated-
  app notification taps opened the competition; subsequent observed/supplied UI
  showed its matching schedule. The taps and exact private route ID were not
  independently observed. Foreground app receipt was not proven. These are
  scoped manual transport/UI findings, not a full APNs pass. Do not repeat the
  three-send sequence.
- **Backend notification correlation:** a September 30 read-only transaction
  found one active sandbox installation and one accepted participant for the
  earlier physical binding, but zero work rows for that exact installation and
  current competition. The broader historical sent count does not prove delivery to
  this installation. No cause is established. Apple Delivery Log requires the
  response `apns-unique-id`; the reviewed worker sends a client `apns-id` and
  does not retain that response header. HTTP 200 / work state `sent` proves
  acceptance, not device delivery. This source check is not a deployed-code
  byte comparison or a fresh phone binding.
- **Scheduler prerequisite:** a separate September 30 read-only snapshot found
  one active finalizer and one active notification-repair job matching the
  reviewed commands and five-minute / one-minute schedules. Retained history
  showed three finalizer successes in 15 minutes and five repair successes in
  five minutes, with zero recorded failures for either in 24 hours. No pending
  notification was overdue by more than ten minutes and no lease was expired.
  Cron success is not worker HTTP success, device delivery or future finalization.
  These queries were repeatable-read, timeout-bounded and rolled back; no job,
  send, account switch or hosted setting change was initiated by them.

The existing competition remains September 28–October 4 in
`America/Los_Angeles`. A September 30 aggregate readback matched exactly one
competition and two accepted participants and verified the October 5 00:00
Pacific stable-attestation boundary and October 6 00:00 Pacific best-available
deadline. Creator/invitee coverage was three/two days with accepted revisions,
including unavailable evidence; neither had seven days or a stable attestation,
and no result existed.

October 5 requires active reconciliation before the fallback deadline, not just
waiting: both accounts must have all seven accepted daily revisions and submit
matching final-window commitments for a stable result. Truthfully unavailable
revisions are distinct from missing submissions or observed zero activity.
Final-window confirmation itself is authenticated, without a new App Attest
proof; missing daily submissions still use the device-backed score path.
The Simulator may confirm a complete server window but must not be assumed to
fill missing revisions. The one-phone/two-account topology may need sequential
catch-up with owner-assisted sign-in. No second phone, synthetic Health data or
new competition is required. Do not alter the deadline or relabel a
`best_available` result as `stable`.

Use the natural result-triggered notification alongside result verification to
collect the remaining backend-delivery evidence. Its existence in source is not
future delivery proof. Preserve both profiles and the competition; this record
authorizes no account switch or deletion. Still required:
the stable two-account result; real backend-triggered APNs delivery and routes;
remaining score-specific App Attest linkage/replay and replacement-installation evidence;
physical deletion/revocation, local cleanup and retained anonymized history;
contained real recovery plus forward repair; final release/privacy qualification
and production promotion. Universal links remain an approved beta deferral, not
a pass. These observations do not waive the remaining gates.

Privacy-safe operator receipts are retained outside the public repository:

- `physical-paired-hosted-counter-20261002T031958Z.json`, SHA-256
  `e0547f043c919e6a5856c6621bc3452f28f685340a56ff8c393b8cf776407990`.
- `staging-score-proof-after-creator-refresh-2026-09-29.json`, SHA-256
  `472f518578e65e89dde979b91badba048e481aeacca2387551322568c77a6187`.
- `physical-creator-stored-proof-binding-c93da2c-2026-09-29.json`, SHA-256
  `d45b7d1a86ec1c78ca49307c2d103075db74f35840a7688085c4cc34d1a5ec9e`.
- `physical-background-readback-c93da2c-2026-09-30.json`, SHA-256
  `6c6f91fb089458fe3e6944fb16061891aaf6f26b9f389ea133cd0602b3f93f5f`.
- `physical-apns-console-c93da2c-2026-09-30.json`, SHA-256
  `3d80a42f2b1cbe7c2a002391d202ddd0310bd109a0efd9d74ef440f1f6c39190`.
- `staging-physical-notification-correlation-2026-09-30.json`, SHA-256
  `423a91a10fd958dc9ad1e8fc89821645cf88e49896c0a93a8b76e914d023c977`.
- `staging-scheduled-job-readback-2026-09-30.json`, SHA-256
  `b492232cf7d0ca1a8c7beef89cbcc998058d5936d9cf0c73dea84db48587a308`.
- `staging-finalization-timing-readback-2026-09-30.json`, SHA-256
  `93ae5f6dc329145c03efe954788e817993a8b3db46e14c52c6955ed78490185f`.

## Historical qualification checkpoint — September 28, 2026 UTC

**Not production-ready.** This dated checkpoint supersedes earlier statements
about the selected package and current competition, not their scoped historical
receipts. No physical service pass transfers merely because a newer build passes CI.

- **Automated matrix:** merged source `507c2c5e5d741ce9df7899d910db4bcce330a385`
  passed [Backend CI](https://github.com/narenyenuganti/health-comp/actions/runs/36393801215)
  and [iOS CI](https://github.com/narenyenuganti/health-comp/actions/runs/36393801227).
  Completed exact-commit status was rechecked September 28; neither run was restarted.
- **Selected Staging packages:** both devices were state-preservingly updated
  from that source. Physical executable SHA-256:
  `a9f93b0c1a50351fc889a56a220d3288a3f20c7302ccf57fb5bcc4351802d9df`.
  Simulator executable SHA-256:
  `fe6997127f5fd61a6abcbb090f6fc7bde77fe0a5cb6db18149de20cc1ac622e4`.
  Both retained packages passed strict signing/configuration checks. The physical
  install preserved one profile, 18 files and 26 entries by path, resource flags,
  permissions, file size and file modification date. That is not a file-byte
  comparison or a fresh on-device executable hash. Simulator preservation included
  a byte comparison of its 12 pre-install profile files.
- **Current lifecycle:** one authorized invitation was accepted between the
  existing distinct phone and Simulator profiles. The server-confirmed schedule
  is September 28–October 4 in `America/Los_Angeles`; October 5 is the earliest
  stable-result check, not a promised completion date. Both local inventories
  contain that competition with two accepted participants and matching cursors
  4/4. No replacement competition or account switch is needed to start this clock.
- **Physical day-one check remains open:** one normal launch produced no new
  usable revision or consumed assertion chain in three bounded readbacks. The
  privately bound active sandbox installation had one development key with an
  unchanged assertion counter of zero. The one existing day-one revision was
  `sourceDataUnavailable`, with no usable revision and an empty local outbox.
  This does not establish a permission denial, network failure or App Attest
  rejection. No refresh/retry loop or new invitation followed.
- **Recovery remains unqualified:** the local synthetic rehearsal restored all
  21 migrations through `20260928001600` and matched the actual history/state/FK
  checks. Snapshot-bound restore preserved the pre-write receipts; the unbound
  concurrent-write control differed as required. No ownership/ACL suppression
  was used. This does not prove hosted transport, managed-service recovery,
  deleted-user history, production recovery objectives or an operational backup.
  Live dashboard readback on September 28 still showed Free with no project
  backups. See the [recovery runbook](../runbooks/backup-restore.md).

Still required: usable physical scoring and the stable two-account result;
attributable background delivery and APNs routes; physical deletion/revocation,
local cleanup and retained anonymized history; same-phone retirement/reinstall
and replacement enrollment; contained real recovery plus forward repair; final
release/privacy qualification and production promotion. Universal-link evidence
remains explicitly deferred under the approved beta scope, not passed. Neither
the newer package nor the calendar closes these gates. Preserve both profiles
and the existing competition while collecting the missing evidence.

## Historical qualification checkpoint — September 21, 2026 UTC

**Not production-ready.** This checkpoint supersedes the current-artifact and
missing-score statements in the historical snapshots below. It does not transfer
older physical passes to a newer binary or close the full rollout goal.

### Selected artifact and deployed verifier

The retained signed physical package is `healthcomp-staging-physical-3100604-browser`,
built from `3100604a0667facbe2c68ba3041c3a09cf1a3bfe`. Its executable SHA-256 is
`33fff0c7aae3e2c85bb38bff47e2e92341998c87f27f52aeb1736e894a5791c3`.
The September 21 preflight passed strict/deep signature and provisioning checks;
installed bundle/version/build metadata matched the retained package. This was
not a fresh hash of the executable on the phone. Application, project, test and
configuration sources are unchanged through `a049072` (README-only PR #103).

The separately deployed staging `submit-score-revision` verifier was promoted
from merged `e78aadc` (PR #100) to version 14. Its four downloaded source/config
assets matched that reviewed source byte-for-byte at promotion. The September 21
readback still reported version 14; it did not repeat the source download.
No production promotion is qualified by these checks.
The [September 20 verifier checkpoint](staging-assertion-nonce-qualification-2026-09-20.md)
records the source/CI/promotion evidence; the later physical results follow below.

### Newly established physical and hosted evidence

- **PASS, own-score dependency only:** September 20 at 02:41:56 UTC,
  owner-assisted READ ONLY aggregates found both accepted participants in the
  preserved September 15 competition had their own available score. The
  alternate physical profile's score was bound to consumed enrollment evidence,
  an active sandbox installation and a registered development key. This replaces
  the September 9 statement that the alternate profile has no accepted score;
  it does not prove all seven days or two-endpoint convergence.
- **PASS, pre-existing-key assertion continuity:** One authorized physical
  launch on September 21 at 05:25:33 UTC produced one new available revision.
  The bound consumed assertion used a key registered before the fresh baseline
  and advanced its counter from 1 to 2. Score, grant, challenge, key and active
  installation bindings were verified without retaining scores or Health values.
- **PASS, scoped database-contract replay denial:** At 05:25:48 UTC, the exact
  stored context/grant arguments were rejected while their original validity
  windows were still open. Protected state was unchanged and the transaction
  rolled back. This used owner-assisted JWT claims: it is not captured-byte
  HTTP/cryptographic replay or an independent API-role permission test.
- **PARTIAL, real lifecycle:** The preserved competition runs September 15–21
  in `America/Los_Angeles`, followed by September 22 grace and fallback
  finalization at September 23 00:00 local time. At 05:27:20 UTC it had no result.
  The earlier 04:48:48 UTC readback found the existing five-minute finalizer
  healthy. Neither observation proves future finalization or client convergence.
- **PARTIAL, recovery source state:** The September 21 06:19:43 UTC READ ONLY
  inventory matched all 18 application tables with zero catalog/access-policy
  or state-invariant violations. It found two profiles but no completed deletion
  or anonymized result. Zero such records is missing non-vacuous evidence, not a
  deletion/history pass. No export or restore ran; the
  [recovery runbook](../runbooks/backup-restore.md) remains not qualified for execution.

The stopped staging Simulator's local inventory was also inspected on September
21. Its one profile is the same preserved competition's creator role used by the
phone, not the invitee. No launch or account switch followed. Do not use that
session as independent counterpart evidence or infer current authentication from
its cached profile. Account labels and display names are not identity proof.

### Gates still required

Attributable physical background-observer delivery; physical APNs delivery and
routes; actual seven-day finalization and two-account results/lifecycle;
physical deletion, revocation, local cleanup and preserved anonymized history;
same-phone retirement/remove-reinstall/replacement-key checks; a contained real
backup/restore and forward-repair rehearsal; final privacy/release qualification;
and production promotion/smoke checks. Universal links remain explicitly deferred
under the approved one-phone/two-account beta boundary below, not passed.

## Historical qualification checkpoint — September 9, 2026

The paired browser deletion backend was deployed from `b24ecbd`. Subsequent
source `db8273468748e359c8242cb0aaf08ab52f7e50d5` integrated the independently
reviewed, exact-head-CI-passing scoreless-owner replay correction. **The later
September 9 login established a distinct existing alternate profile**, following
zero-root sign-out. Its db82734 Simulator build now reconstructs completed history
without the old warning. Manual refresh, full two-account lifecycle and physical
qualification remain incomplete; the alternate profile still has no accepted score.

See the [September 9 staging checkpoint](staging-browser-qualification-2026-09-09.md)
for deployment provenance, runtime evidence, limits, and remaining gates. A signed
db82734 physical package is prepared and validated but has not been installed or
runtime-qualified. The September 4 physical evidence below remains historical
and does not qualify the changed source. Release status remains **not production-ready**.

## Historical physical/source snapshot — September 4, 2026

**Snapshot:** 2026-09-04 PDT
**Selected physical build commit:**
`c5932ed2ff83c157f0703472a279474cb0240cc4`
**Selected release artifact:** `HealthComp-Staging-c5932ed-20260901.app`;
built from exact build commit `c5932ed2ff83c157f0703472a279474cb0240cc4`,
whose application source is `76b797d2fc706d40121dd85478c3edbedac04e38`.
The retained 23,180 KiB artifact is signed and passes strict offline signing,
configuration, entitlement, source-cleanliness, and frozen-package validation.
Its executable SHA-256 is
`1658b606f986ce39fc878673fc3b5b7e7fe495e72f386109be1181f4397a6e71`;
build receipt `physical-current-build-c5932ed-2026-09-01T232030Z.json` has
SHA-256 `c98c3880971fbc0c02f3402b95ca5f85096243ce75d6f71222e5958602fa23a4`;
the package-lock SHA-256 is
`436fe2d4c83e2e7bbe1f236afb6dcb81b0d5b530e4fa75aaf920a6da51519a21`.
Scratch build state and the copied configuration were removed while the root
configuration was preserved. A September 2 receipt subsequently proves its
state-preserving physical installation and authenticated retained-session
launch. A later September 2 window produced six clean new background-classified
receipts, but the final process differed from the armed process; the full
background-provenance gate remains unpassed. The selected artifact inherits no
physical evidence from older artifacts and is not cleared for production.
Previously selected artifact `c3a8fb2`
remains the named historical source for its state-preserving install,
authenticated-session continuity, and six pre-fix observer-callback receipts.
**Current integrated evidence main:**
`32c5df7ee4951ffa32965217d6c51ea4c07e10de`; PR #84 integrated reviewed
observer-delivery provenance source `76b797d` plus truthful release updates.
PR #85 changed only the two release ledgers. Application and backend source
remain identical to selected build commit `c5932ed`; this evidence-only advance
does not select a new binary.
**Integrated observer-callback durability candidate:**
`886bd60`; independent durability and profile-isolation findings against the
pre-review `38365d1` candidate are resolved. The exact reviewed PR head passed
535/535 application tests, 241/241 CompetitionCore tests in both Debug and
Release, unsigned Debug/Staging/Release device builds, deterministic XcodeGen,
the package-lock guard, and secret/configuration scans. Exact-head CI passed;
post-merge Backend and iOS CI passed on `886bd60`, `c3a8fb2`, and evidence main
`7218065`. Historical artifact `c3a8fb2` passes state-preserving physical
installation, authenticated-session continuity, and observer-callback receipt
durability during one manual launch; those receipts do not transfer to the
current selected artifact.
**Integrated observer-delivery provenance correction:**
Reviewed source `76b797d`, integrated through PR #84 as
`c5932ed2ff83c157f0703472a279474cb0240cc4`, replaces the background-only
observer label with a process-rooted lifecycle classifier that fails closed to
foreground until the process has observed active-to-background. The trigger is
snapshotted as the first synchronous observer-ingress operation and is preserved
through completion ownership and the unchanged schema-v1 durable receipt. Local
verification passed 546/546 application tests, 241/241 CompetitionCore tests in
both Debug and Release, unsigned Debug/Staging/Release device builds,
deterministic XcodeGen, package-lock preservation, the repository secret/layout
guards, and independent standards/spec reviews with no Critical or Important
findings. Exact-head Backend and iOS CI passed on PR head `b2bc965`; post-merge
Backend and iOS CI passed on exact merge commit `c5932ed`. Selected-artifact
installation, retained-session continuity, and new observer-receipt persistence
now have dated physical evidence; attributable background-wake provenance is
still incomplete because the delayed final readback could not prove process
continuity.
**Release status:** Not production-ready

This snapshot reconciles retained physical evidence and the September 4
read-only hosted inventory below. Device/process/authentication state, jobs,
provider/key validity, and plan entitlements were not refreshed. All mutable
facts remain scoped to their dated readback; no older armed process is assumed
to remain running.

Status meanings:

- **PASS** — direct evidence exists for the stated source, artifact, and dated
  scope; mutable runtime or hosted state is not thereby verified today.
- **PARTIAL** — some required evidence exists, but the gate is not complete.
- **BLOCKED** — a named external input or environment change is required.
- **PENDING** — the gate has not yet been executed.
- **DEFERRED** — the user explicitly removed the gate from this private-beta
  completion boundary; the capability must not be claimed as verified.

## Approved private-beta device topology

- **APPROVED:** Completion uses one physical iPhone, one or more iOS
  Simulators, and two distinct Apple accounts. A second physical iPhone is not
  required.
- **APPROVED:** One physical iPhone plus one Simulator may provide the two
  simultaneously isolated endpoints for invitation, convergence, account
  switching, and participant-isolation evidence.
- **REQUIRED:** Sign in with Apple, active-competition HealthKit, background
  delivery, APNs, App Attest, and deletion service evidence must still run on
  the physical iPhone where the platform capability requires it. Simulator
  results do not substitute for those physical service receipts.
- **REQUIRED:** Physical-device receipts count toward completion only when
  they name the exact selected release artifact above. Receipts from older
  commits remain historical capability evidence only.
- **APPROVED:** Replacement is exercised as a replacement-installation
  lifecycle on the same physical iPhone: retire the old installation, remove
  and reinstall the exact build, enroll a new installation/App Attest key, and
  prove the retired installation remains unusable.
- **DEFERRED (historical, superseded):** Universal-link evidence was outside
  this private-beta boundary because no HTTPS invitation domain was provided
  then. The app now uses healthcomp.app (staging.healthcomp.app for staging). The controlled custom-
  scheme staging fallback remains in scope and must not be described as a
  universal link.

## Automated matrix

- **PASS:** Evidence-only PR #85 advanced integrated main to `32c5df7`.
  [Backend run 33573624938](https://github.com/narenyenuganti/health-comp/actions/runs/33573624938)
  and [iOS run 33573624883](https://github.com/narenyenuganti/health-comp/actions/runs/33573624883)
  completed successfully on exact `32c5df7` on September 2 UTC; the September 4
  takeover audit verified their completed run/job metadata. These are retained
  successful executions, not reruns. Application/backend source is unchanged
  from selected build `c5932ed`. The iOS job runs `HealthCompTests`; it does not
  establish completion of the separate full XCUITest/release interaction matrix.
- **PASS:** PR #84 integrated reviewed observer-delivery provenance source
  `76b797d` as merge commit `c5932ed`. Exact-head Backend run
  [33563672310](https://github.com/narenyenuganti/health-comp/actions/runs/33563672310)
  and iOS run
  [33563672220](https://github.com/narenyenuganti/health-comp/actions/runs/33563672220)
  passed on exact PR head `b2bc965`. Post-merge Backend run
  [33566573121](https://github.com/narenyenuganti/health-comp/actions/runs/33566573121)
  and iOS run
  [33566573134](https://github.com/narenyenuganti/health-comp/actions/runs/33566573134)
  passed on exact merge commit `c5932ed`. The source is now selected in the
  signed artifact named above. Its physical install and retained-session launch
  passed on September 2; an attributable background-wake receipt remains pending.
- **PASS:** Evidence-only PR #77 merged as `da0fbdc`. Exact-head Backend run
  [32827132991](https://github.com/narenyenuganti/health-comp/actions/runs/32827132991)
  and iOS run
  [32827132962](https://github.com/narenyenuganti/health-comp/actions/runs/32827132962),
  followed by post-merge Backend run
  [32829494683](https://github.com/narenyenuganti/health-comp/actions/runs/32829494683)
  and iOS run
  [32829494720](https://github.com/narenyenuganti/health-comp/actions/runs/32829494720),
  completed successfully. At the PR #77 evidence boundary, the selected iOS and
  project trees remained unchanged from then-installed artifact `aa16411`;
  later PRs advanced application source to `886bd60` and selected artifact to
  `c3a8fb2`.
- **PASS:** PR #76 captured the physical iOS 26.6 legacy App Attest
  `invalid_assertion_object` rejection as a RED regression and accepts the
  signed `0x40` flag only for the exact 37-byte legacy authenticator shape.
  Exact-head Backend run
  [32820795651](https://github.com/narenyenuganti/health-comp/actions/runs/32820795651)
  and iOS run
  [32820795670](https://github.com/narenyenuganti/health-comp/actions/runs/32820795670)
  passed before merge as `bb2910f`; post-merge Backend run
  [32823346533](https://github.com/narenyenuganti/health-comp/actions/runs/32823346533)
  and iOS run
  [32823346641](https://github.com/narenyenuganti/health-comp/actions/runs/32823346641)
  passed on that exact merge commit. The matrix covered static backend
  boundaries, migrations, policies, adversarial SQL, the full Deno and pinned
  Edge Runtime suites, deterministic project generation, CompetitionCore
  Debug and Release tests, iOS application tests, unsigned Debug/Staging/Release
  device builds, secret guards, and clean-source verification.
- **PASS:** PR #70 replaced best-effort authentication sign-out with a server-
  first global logout, verified local Keychain removal, an identity-free
  pending-removal tombstone, and a fail-closed UI transition. The final local
  matrix passed 488/488 application tests, unsigned Staging and Release
  Simulator builds, the secret scan, and `git diff --check`. Exact-head
  [Backend run 32778974082](https://github.com/narenyenuganti/health-comp/actions/runs/32778974082)
  and
  [iOS run 32778974060](https://github.com/narenyenuganti/health-comp/actions/runs/32778974060)
  passed before merge as `fb55f93`.
- **PASS:** Earlier selected-application post-merge
  [Backend CI run 32560065403](https://github.com/narenyenuganti/health-comp/actions/runs/32560065403)
  completed successfully on then-selected application commit `6ee1d22`, including
  static backend boundaries, migrations, policies, Edge Functions, and the
  checked-in secret/privacy guards.
- **PASS:** Earlier selected-application post-merge
  [iOS CI run 32560065372](https://github.com/narenyenuganti/health-comp/actions/runs/32560065372)
  completed successfully on then-selected application commit `6ee1d22`, including
  deterministic Xcode generation, CompetitionCore Debug and Release tests, all
  iOS application-logic tests, unsigned Debug, Staging, and Release device
  builds, and the clean-tree check. Exact PR #52 head passed the same backend
  and iOS matrices before merge.
- **PASS:** PRs #43, #45, #46, #47, #48, #51, and #52 serially integrated the startup-race
  recovery, hosted-worker boot repair, compatible App Attest verification graph,
  terminal rejection recovery, privacy-safe rejection-stage diagnostics,
  corrected assertion-signature verification, and client-side submission
  serialization.
  Each exact PR head passed both required hosted workflows before its guarded
  merge; those commits remain historical lineage for then-selected physical
  artifact `aa16411`. Current selected artifact `c5932ed` includes later
  application source `76b797d` and is the baseline for incomplete physical gates.
- **PASS:** PR #62 application-source commit `1a2ddb5` separates a typed
  on-device Activity-read failure from otherwise valid remote competition
  materialization. Focused runtime/client, HealthKit-provider, and presentation
  tests passed 91/91, including successful cursor persistence, visible remote
  state, a scoped Activity warning, and zero score submission after the failed
  read. Exact-source Backend run `32634210205` and iOS run `32634210213`, final
  PR-head Backend run `32635614190` and iOS run `32635614199`, and post-merge
  Backend run `32636617904` and iOS run `32636617875` all passed. PR #62 merged
  as historical main candidate `0e08e2a`. Its staging runtime gate was
  partial and is superseded by the exact-main `224840e` Account A receipt below;
  neither receipt completes physical HealthKit or App Attest evidence.
- **PASS:** Earlier post-merge Backend run `32442953606` and iOS run
  `32442953541` completed successfully on then-selected application commit
  `cb21189`; its exact PR #48 head runs `32440813806` and `32440813807` passed
  before merge. Those runs remain lineage evidence, not exact-current
  automation evidence.
- **PASS:** Earlier post-merge
  [Backend CI run 32231758224](https://github.com/narenyenuganti/health-comp/actions/runs/32231758224)
  and
  [iOS CI run 32231758192](https://github.com/narenyenuganti/health-comp/actions/runs/32231758192)
  completed successfully on then-selected application commit `dd0ed68`. Those
  runs remain lineage evidence, not exact-current automation evidence.
- **PASS:** PR #29 selected the white 1024-pixel logo as the app icon, preserved
  all six supplied black and white source assets, and produced an opaque icon
  accepted by Xcode's asset compiler without changing its visible pixels. The
  reviewed assets remain unchanged in selected artifact `c5932ed`; exact-head
  Backend run `32099524516` and iOS run `32099524540` completed successfully.
- **PASS:** Earlier selected-application iOS run `32023749062` completed
  successfully on pre-icon application commit `ae28c6a`, including
  deterministic Xcode generation, CompetitionCore Debug and Release tests, all
  iOS application-logic tests, unsigned Debug, Staging, and Release device
  builds, and a clean-tree check. Exact PR-head run `32020898831` passed the
  same matrix before the guarded merge.
- **PASS:** Evidence-only PR #27 preserved the then-selected pre-icon
  application tree. Its exact-head Backend run `32027282748` and iOS run
  `32027282728`, followed by post-merge Backend run `32030763547` and iOS run
  `32030763718`, completed successfully. Evidence commits do not silently
  replace the selected release artifact named above.
- **PASS:** Evidence-only PR #36 merged as `a45c325` without changing its
  then-selected application commit `dd0ed68`. Exact-head
  Backend run `32280929100` and iOS run `32280929157`, followed by post-merge
  Backend run `32284529024` and iOS run `32284529049`, completed successfully.
- **PASS:** Attempt 1 of earlier iOS run `31999779841` reported one failure
  in the pre-existing cancellation-scheduling fixture test. The exact test
  then passed 100/100 locally and the full attempt-2 rerun, but the same test
  recurred as the sole app-suite failure in PR #26 run `32019147010` after
  dependency resolution, deterministic generation, and both Core configurations
  passed. Cancellation cleanup re-enters the fixture actor asynchronously, so
  virtual time could resume the continuation before cleanup. The candidate now
  rechecks cancellation after the suspension boundary, and the test waits for
  actual waiter registration before exercising the race. The strengthened
  test passed 100/100 locally, and exact-head run `32020898831` passed the
  complete hosted app suite. No transport test failed.

## Staging client transport

- **PASS:** The live Supabase client uses one injected ephemeral `URLSession`
  with persistent cookies, URL credentials, and URL caching disabled.
- **PASS:** On pre-recovery transport baseline `21af9a7`, the focused
  transport/authentication/profile-isolation/API gate passed 52 tests, and the
  canonical local `HealthCompTests` gate passed all 457 tests without failures
  or skips. The integrated recovery matrix below later passed the expanded
  459-test canonical suite.
- **PASS:** On reviewed PR #26 source whose application tree merged as pre-icon
  commit `ae28c6a`, a signed Staging Simulator build restored the existing
  profile-scoped data and authenticated session, completed staging requests
  with HTTP 200 responses, and produced no `-1005` or missing-HealthKit-
  entitlement error. This is historical transport evidence, not exact-current
  Simulator runtime.
- **PASS:** At `2026-08-19T18:36:33Z`, then-selected application source `dd0ed68`
  was rebuilt from docs-only main `a45c325` as a Staging Simulator bundle.
  Offline checks confirmed the exact staging bundle ID, expected public project
  URL, publishable-key shape, blank invitation host, custom-scheme fallback,
  and Xcode-generated simulated sandbox/development capability values without
  exposing credentials. The over-install exactly matched the verified build,
  kept the pre-existing data-container count at 19, and left the app stopped.
  The dedicated tester was then shut down without contacting hosted staging.
  Only the 44 MiB app and simulator-entitlement receipt were retained; the
  1.5 GiB DerivedData was removed. This is historical selected-build
  preparation, not exact-current authenticated-runtime, invitation, or
  physical-device evidence.
- **PASS:** At `2026-08-22T23:48:42Z`, then-selected application source `6ee1d22`
  was installed as `com.narenyenuganti.HealthComp.staging` on the dedicated
  iOS 18.4 tester. The installed executable exactly matched the retained
  44 MiB build at SHA-256
  `b8a8d4b1863326e553cc83a8eb49417b4476e718b0f7b37ffe2df03f6c9ceb70`,
  and the state-preserving data container contained 23 files. Simulator
  Settings showed an active Apple Account session without retaining an
  identity, but that display does not prove the HealthComp Sign in with Apple
  profile. The app remained stopped, no staging request was made, and the
  worktree was clean after restoring an incidental Xcode resolved-file
  rewrite. This proves historical offline preparation for named source
  `6ee1d22`, not authenticated staging runtime for the then-selected artifact
  `aa16411` or current selected artifact `c5932ed`.
- **PARTIAL:** Following explicit approval, exact bundle
  `com.narenyenuganti.HealthComp.staging` launched once from
  `2026-08-22T23:55:00Z` through `23:55:30Z`, settled on the clean welcome
  screen, and was terminated without pressing Sign in with Apple or taking an
  in-app action. The data-container count remained 23 files and the post-window
  process count was zero. The bounded process log contained two occurrences of
  Supabase Swift v2.55.1's advisory initial-session warning and two successful
  network-activity completion markers, but no retained HTTP status marker.
  Pinned-source inspection confirms the warning is emitted by the SDK's default
  initial-session path and is not itself refresh-failure evidence. The receipt
  cannot distinguish an already-absent session from one removed during terminal
  refresh. The preserved profile root remained unmounted, maintaining the
  fail-closed cross-profile boundary. This does not prove authenticated staging
  transport or Account B profile mount.
- **PARTIAL:** Historical candidate `0e08e2a` was built as the exact staging
  Simulator bundle with frozen package resolution and the expected simulated
  Sign in with Apple, HealthKit/background-delivery, sandbox APNs, development
  App Attest, bundle, and public configuration boundaries. Its state-preserving
  over-install retained one authenticated profile root and seven profile files;
  the installed executable matched SHA-256
  `4308ed164cabe956eaa785038700c16968715cf1516e6e86be5492c622865df7`.
  Following explicit approval, one Simulator launch action ran at
  `2026-08-23T18:11:40Z` with no retry. Accessibility exposed only a protected/
  blank surface, the app was already stopped at settled readback, and neither
  attributable transport nor diagnostic lines were available. The profile
  remained one root and seven files with one primary competition journal and
  two files in its server-cursor directory; no profile file changed after the
  launch timestamp. Receipt SHA-256:
  `cc8c28a12bbf1b2b5773c3e479972874de61cb9b74e67b3e13466faef035d6e4`.
  This proves exact-candidate build/install and authenticated local preservation,
  not successful runtime execution of the Activity-isolation fix. An unrelated
  storage cleanup later removed the complete Simulator device set. A targeted
  read-only Time Machine snapshot recovery restored only the dedicated tester
  and required registry; independent validation matched the exact executable,
  one profile root, and seven files. The separately approved retry then issued
  exactly one launch from `2026-08-23T21:36:23Z` through bounded termination at
  `23:29:26Z`. It reached authenticated Sharing immediately but retained `No
  Competition` and `Some competition activity could not be refreshed.` A
  credential-free Simulator-to-staging TLS probe succeeded, while the app
  process window contained 72 CFNetwork connection-loss / `-1005` markers and
  no precise HTTP response-status marker. After termination the exact
  executable, one profile root, seven files, one five-envelope primary journal,
  and zero-entry inventory remained. Only the inventory document changed; no
  second profile root appeared, and no pull-to-refresh or other in-app action
  occurred. Recovery-retry receipt SHA-256:
  `8dc3a1885446c373dd530f7d0a703af3e08a95270359220f35138a43874450d1`.
  This advances authenticated session-recovery and local-isolation evidence,
  not the warning-free remote Activity refresh gate. A fresh read-only
  preflight then revalidated the stopped exact executable, the same profile and
  journal counts, and credential-free staging TLS. Following explicit
  approval, the exact bundle launched once from `2026-08-24T00:38:44Z` through
  `00:41:24Z`; authenticated Sharing again showed `No Competition` plus the
  historical-refresh warning. Exactly one downward pull-to-refresh gesture was
  performed, with no retry or other in-app action. The immediate readback and a
  bounded ten-second observation retained the same UI. After termination, the
  profile tree was byte-for-byte unchanged at one root, seven files, one
  five-envelope journal, zero inventory entries, zero outbox entries, and zero
  App Attest files; no second root appeared. Predetermined log aggregates found
  zero `-1005`, `-7026`, missing-entitlement, and crash/fatal markers, but no
  precise attributable HTTP status marker was retained. Pull-refresh receipt
  SHA-256:
  `8ca2762c5a4acbb4b431f06ef1e65e174387129a8da0e26819db2c174cd7cedc`.
  This historical attempt proves one fail-closed refresh and continued profile
  isolation. It is superseded for Account A discovery/materialization by the
  exact-main `224840e` PASS below, but remains neither score-submission nor App
  Attest evidence.
- **PASS:** Following separate approval, a certificate-verified `psql` session
  ran one timeout-bounded, repeatable-read, `READ ONLY` Account A staging
  inventory ending at `2026-08-24T03:40:32Z`. The transaction returned exactly
  one active profile, one accepted membership in one client-visible scheduled
  competition, exactly two participant rows for that competition, and one
  gap-free competition change log with zero detected gaps. The transaction
  explicitly rolled back. The local profile identifier was used only as an
  in-memory query parameter; no identifier, name, Apple identity, token, score,
  Health datum, or row body was returned, displayed, or retained. The 24-key
  aggregate-only receipt is mode `0600` and has SHA-256
  `e7af774da15905ebc3a7308237903c35fd8c365d9673a9fe60563c7ae28fe0b3`.
  This proves hosted eligibility and gap-free history for Account A in that window;
  it does not prove the authenticated app request reached or decoded that state.
- **PASS:** On exact merged main `224840e`, the reviewed score-row identifier
  correction passed its RED-to-GREEN regression, 57 focused tests, 480/480
  canonical app tests, secret/configuration guards, and both PR-head and post-
  merge Backend/iOS CI. A separately approved bounded staging sequence then
  built that commit, state-preservingly over-installed it without uninstalling,
  verified the installed arm64 executable slice, launched exactly once, and
  performed exactly one Account A pull-to-refresh. Privacy-safe settled UI
  readback found one authenticated competition, no sign-in prompt, and no
  refresh error. The app terminated, the Simulator returned to Shutdown, and
  aggregate persistence retained three competition-event files and two server-
  cursor files. Receipt SHA-256:
  `66eef307a8c9744d2e10313cb3a6d8a2640b95112fd29bbd21b0a29492161fae`.
  This closes the Account A warning-free discovery/materialization sub-gate;
  remaining lifecycle isolation, physical services, deletion,
  replacement installation, restore, and production remain incomplete.
- **PASS:** PR #70 application source `fb55f93`, preserved by evidence-only
  main `1d73abe`, was rebuilt with the established ignored Staging
  configuration. The first runtime artifact was incorrectly reused from the
  unsigned compile gate and had no Mach-O `__entitlements` section; its Apple
  `-7026` / AuthenticationServices `1000` failures are artifact-selection
  evidence, not an Account B Apple-service defect. A normal frozen-package
  Staging build produced a strictly valid locally signed artifact whose arm64
  executable SHA-256 is
  `38076f3bab8606639ba8bf3c1fb9e9706a128d5f498baf24610666bb60eea127` and
  whose embedded Simulator entitlements include Sign in with Apple, HealthKit
  with background delivery, sandbox APNs, and development App Attest. A state-
  preserving over-install retained zero profile roots before launch. The
  corrected artifact then restored the distinct Account B session without
  consuming another native attempt, reached Sharing with one active competition
  and no refresh warning, and mounted exactly one root with nine files. The
  selected process window retained zero selected connection, Apple-auth,
  missing-entitlement, crash, or fatal markers but no precise HTTP status
  marker. After termination, the root and files remained, process count was
  zero, and the Simulator shut down. In the later sequence ending at
  `2026-08-25T01:49:39Z`, user-requested sign-out received the server global-
  logout response after remote installation retirement. Local SDK removal
  verification then failed closed, activated the identity-free removal
  tombstone, and exposed only the retry surface; profile storage was already
  zero roots and zero files. The designed recovery suppressed the stale
  credential and reached Welcome. Exactly one fresh native Account B
  authorization completed through human password entry, cleared the tombstone,
  returned to warning-free Sharing with one active competition, and mounted
  exactly one root with nine files. The bounded aggregate contained zero
  connection-loss, Apple-auth-failure, missing-entitlement, crash/fatal, and
  non-2xx markers. Termination left zero app processes and the same one root/
  nine files before shutdown. Receipt SHA-256:
  `edf7b209cd193f267021365aaffa73eebf505c855ec6327666a207b90e882d45`.
  No identity, credential, token, private identifier, score, Health datum, or
  screenshot was retained.
- **PASS:** The integrated PR #26 recovery change
  pins Supabase Swift 2.55.1 and passed 90/90 focused recovery tests, 459/459
  canonical app tests, 241/241 CompetitionCore tests in both Debug and
  Release, unsigned Debug/Staging/Release device builds, deterministic project
  generation, and a zero-finding CodeRabbit re-review. Its signed Staging
  Simulator over-install left the data-container file count unchanged at 19
  and restored the authenticated Sharing UI. The current process produced 42
  process-local HTTP-200 markers and zero `-1005`, HealthKit-entitlement, or crash markers
  from `2026-08-17 02:46:15.068` through `02:49:22.348` PDT. No invitation was
  created or consumed. The first hosted iOS attempt stopped before app tests
  because Xcode 16.4 required the dormant OpenCombine pin. The second accepted
  that pin, passed deterministic generation and both Core configurations, then
  required Supabase's optional OpenTelemetry package in the resolved-file
  superset. The exact compatible OpenTelemetry pin and its Linux-only Swift
  Atomics dependency are now retained with OpenCombine and passed strict local
  resolution unchanged. The third hosted attempt accepted the complete package
  graph and passed deterministic generation and both Core configurations, then
  ran the app suite with only the known cancellation fixture test failing. Its
  cancellation-precedence correction passed the strengthened exact test 100/100
  locally. Exact-head run `32020898831` then passed the complete hosted matrix,
  and PR #26 was guarded-squash-merged as pre-icon application commit `ae28c6a`
  with a tree identical to the reviewed PR head. PR #29 later added only the
  reviewed app-icon assets and selected merge commit `9d19937`.
- **PASS:** Then-selected release artifact `dd0ed68` was signed, over-installed, and
  launched on the physical iPhone. At `2026-08-19T15:06Z`, it reached the
  authenticated Sharing UI without a warning. Its Account UI confirmed the
  authenticated state and raw-HealthKit-on-device boundary. A controlled
  terminate/relaunch and bounded readback ending at `2026-08-19T15:07Z`
  remained free of both the prior refresh warning and `Activity authorization
  is unavailable.` Current source requests Health authorization during startup,
  so this proves corrected authenticated transport and a completed startup
  authorization request under the retained same-bundle grant, not fresh native
  Sign in with Apple or active HealthKit behavior. Simulator receipts are not
  physical-device evidence for `6ee1d22`.
- **PASS:** On `2026-08-22` PDT, then-selected artifact `6ee1d22` was built for
  the paired physical iPhone with frozen package resolution, automatically
  signed by the paid team, and verified for strict code signing, unexpired
  provisioning, exact staging bundle/project configuration, Sign in with Apple,
  HealthKit background delivery, sandbox APNs, and development App Attest. The
  exact bundle over-installed without launching and preserved the stable
  profile subtree: 17 entries, seven directories, three outbox files, one
  App Attest state file, three competition files, and two server cursors.
  Two separately approved controlled launches each started the app process
  exactly once and stopped it without an in-window retry. This proves the
  historical build/install/launch boundary for that named artifact and an
  authenticated Sharing readback with a competition-refresh warning. It does
  not prove those gates on the then-selected artifact `aa16411` or current
  selected artifact `c5932ed`, fresh Sign in with Apple, active HealthKit, or
  App Attest acceptance.

## Hosted staging

These are dated deployment and readback receipts. The September 4 inventory
refreshes project/Function state, aggregate lifecycle counts, and backup-list
availability only; provider/key validity, job health, and plan entitlements
remain last-observed setup facts.

- **PASS (inventory scope only):** The September 4 inventory, recorded at
  `2026-09-04T21:37:41Z`, used existing CLI authentication and a SELECT-only
  aggregate query. The inventory found staging
  `ACTIVE_HEALTHY`, nine `ACTIVE` Functions including `submit-score-revision`
  version 11, and fifteen applied migrations. Staging had two active profiles,
  zero anonymized profiles, three competitions, zero unfinished competitions,
  one completed/archived competition, zero overdue unfinalized competitions,
  two accepted score revisions from one distinct submitting profile, zero
  final-window attestations, one `best_available` result, zero stable results,
  one award, and one consumed invitation. These counts do not identify which
  account submitted and do not complete both-account scoring or lifecycle
  evidence. Production was `INACTIVE`. The staging backup list was empty and
  PITR was disabled, but plan entitlements/pricing were not verified. No jobs,
  delivery, authenticated app session, or physical service was exercised.
  Receipt `hosted-release-readonly-inventory-2026-09-04T213741Z.json` has SHA-256
  `bbb263d9c3036fb8b20a70df78cf1c25c5c12da53cd8a0377dacd1a5c7519a42`;
  it contains no credentials, private identifiers, or row bodies.

- **PASS:** The current Staging target is `xhfdfdrtxwptrwhvvlhg`. Approval of a
  future Production environment must verify a different project reference
  before any promotion.
- **PASS:** At `2026-08-16T05:34:16Z`, `supabase migration list --linked`
  returned fourteen identical local/remote pairs in this order:
  `20260811000100`, `20260811000200`, `20260811000300`, `20260811000400`,
  `20260811000450`, `20260811000500`, `20260811000550`, `20260811000600`,
  `20260811000650`, `20260811000700`, `20260811000750`, `20260811000800`,
  `20260811000850`, and `20260811000900`. In the retained `2026-08-21` rollout
  receipt, the linked dry run then proposed exactly
  `20260822001000_add_pre_ios27_app_attest_compatibility.sql`; it applied
  successfully, and post-deployment readback was gap-free through
  `20260822001000` with every local and remote version paired exactly once.
  Receipt SHA-256: `c086a75e402df327465e8cfd950a0fd52b961cd2d53e9c3b18c5ab53c2ca5b05`.
- **PASS:** In the earlier read-only audit,
  `supabase db push --linked --dry-run` returned `up to date` for the then-
  fourteen-migration set. The later receipt above proves the fifteenth
  migration applied with exact gap-free local/remote parity. The CLI was
  unlinked afterward and no project-ref file remained.
- **PASS:** The corrected five-minute finalizer and one-minute notification
  repair jobs completed successfully in the retained August setup/readback
  windows; continued job health requires a fresh readback.
- **PASS:** In the retained August setup/readback windows, Apple Auth,
  environment-scoped Function secrets, worker Vault
  values, and the topic-restricted sandbox APNs key were read back without
  exposing secret values.
- **PASS:** A SELECT-only hosted inventory ending at
  `2026-08-17T07:12:08Z` found two active profiles, two active sandbox
  installations, two pending competitions, two live unclaimed invitations,
  and zero consumed invitations. The pending-competition distribution across
  the two active profiles was `[0,2]`; no profile, installation, competition,
  invitation, token, or digest identifier was selected or retained.
- **PASS:** The same privacy-bounded inventory found zero App Attest keys,
  account-deletion records, daily-score revisions, and competition results.
  No third invitation or hosted mutation was created during the audit.
- **PASS:** After both invitations expired, a fresh privacy-safe scope snapshot
  returned count `2` and opaque scope SHA-256
  `0ebe0077d5312b7245ce55065dc2d30437e1af052f14ae98ee391af92542f314`.
  Following action-time approval, the exact reviewed guard from
  [Competition Support](../runbooks/competition-support.md#supported-operator-actions)
  ran as one explicit serializable transaction through the authenticated
  Supabase Management API database-query route. The transport was the
  Management API rather than `psql`; the transaction retained the approved
  count/fingerprint checks, bounded timeouts, service-role request claim,
  cleanup-count assertion, and explicit commit.
- **PASS:** Readback through the dedicated read-only Management API route at
  `2026-08-19T04:16:02.604717Z` found zero pending competitions, two expired
  competitions, two retained invitation-history rows, zero claimed or consumed
  invitations, and zero remaining eligible invitations. No identifier or token
  was selected, no lifecycle row was edited directly, and no replacement
  invitation was created.
- **PASS:** Fresh Sign in with Apple succeeded on prior selected artifact
  `9d19937`, but a controlled relaunch at `2026-08-19T07:02Z` reproduced
  `Some competition activity could not be refreshed.` A privacy-safe hosted
  readback sequence ending at `2026-08-19T07:06:16.64042Z` confirmed zero
  pending and two expired competitions; accepted-membership, retained-
  unclaimed-invitation, and lifecycle-change distributions were each `[1,1]`.
  Prior client source mapped each expired descriptor to
  `competitionNotMaterialized` and then to a per-competition warning. PR #34
  now prunes declined, expired, and cancelled inventory descriptors before
  materialization while preserving the local journal and retained server
  history. Then-selected artifact `dd0ed68` remained warning-free through first
  authenticated launch, controlled terminate/relaunch, and a bounded refresh
  readback ending at `2026-08-19T15:07Z`. No identifier, account detail, token,
  or Health datum was selected.
- **PASS:** In a user-approved physical sequence ending at
  `2026-08-19T17:13:03Z`, then-selected artifact `dd0ed68` completed sign-out,
  reached its clean welcome screen, completed fresh native Sign in with Apple,
  and returned to authenticated Sharing without a warning. No account identity,
  authorization payload, token, private screenshot, raw HealthKit datum, or
  exact Activity value is retained. This closes that artifact's Sign in with
  Apple gate only; it does not prove fresh authentication on `6ee1d22` or create
  invitation, convergence, HealthKit activity, background-delivery,
  APNs-delivery, App Attest, deletion, or replacement-installation evidence.
- **PASS:** Following fresh action-time approval, then-selected artifact
  `dd0ed68` created exactly one replacement invitation from the isolated
  Simulator endpoint. The same opaque custom-scheme link cold-launched that
  then-selected physical artifact, displayed the explicit claim decision,
  and was accepted once. A read-only hosted readback ending at
  `2026-08-19T21:56:37Z` found one scheduled competition for the replacement,
  exactly two participant rows, and exactly one corresponding invitation row
  with both claimant and consumption time present. Both endpoints then showed
  the same scheduled competition after controlled relaunch. No token, account
  identity, profile/competition identifier, private screenshot, raw HealthKit
  datum, or exact Activity value is retained. This is controlled custom-scheme
  evidence, not universal-link evidence.
- **PASS:** Application source `dd0ed68` routes live invitation
  creation through `create-competition-invite` and claims through
  `claim-competition-invite`; those route boundaries remain present in selected
  artifact `c5932ed` and integrated evidence main `32c5df7`. The then-selected
  artifact completed both actions above,
  and hosted state records their create/consume effects. At
  `2026-08-20T02:32:28Z`, read-only dashboard summaries reported exactly one
  invocation since the last deployment and no errors for each Function. No new
  request was sent, and no token, identity, request body, Function identifier,
  or execution identifier was retained.
- **PASS:** At `2026-08-20T01:18:06Z`, exact reviewed verifier commit
  `4fca597757befafc9ed10cafecc4af4b73e65026` ran against
  `healthcomp-staging` only after SSL enforcement was enabled and read back.
  The certificate-verified session passed all 15 database adversarial
  assertions, explicitly rolled back, independently confirmed zero synthetic
  rows remaining, and returned no private values. The sole nonblank
  privacy-safe receipt has SHA-256
  `852fc2d64c0daa93677726cda4fdddf4acd088b68884aa247939188f408660af`.
- **PASS:** In a user-approved sequential Simulator sequence ending at
  `2026-08-20T05:56:37Z`, then-selected artifact `dd0ed68` remotely retired
  Account A's installation, reached zero local profile roots and files, and mounted one
  distinct Account B root. The hosted aggregate moved from two active / three
  revoked installations, to one / four after sign-out, to two / four after
  Account B registration. Account B contained only the legitimate
  server-rematerialized scheduled competition, two cursors, and its one active
  installation; no outbox, notification preference, or App Attest file was
  present. The same profile-transition test remains in the exact-current suite,
  seeds a private prior-profile outbox, and rejects cross-profile loading. No
  identity, identifier, token, local fingerprint, or private screenshot is
  retained. The iOS 18.4
  Simulator transport-cache recovery touched only rebuildable alternative-
  service rows and did not alter profile data.
- **PASS:** In a historical follow-up ending at `2026-08-23T08:36:05Z`,
  then-selected source `6ee1d22` completed Account B's server-confirmed sign-out,
  reached zero profile roots and files, and then authenticated the earlier
  Account A through exactly one native HealthComp Sign in with Apple attempt.
  Account A mounted one root with seven files and a preserved five-envelope
  history journal; no second root was present. The bounded log aggregate
  contained only HTTP 200/204 markers and zero non-2xx, connection-lost,
  `-7026`, or missing-entitlement markers. The root remained after app
  termination. The receipt SHA-256 is
  `7bdb11a5e30aa71ea1bb8710d3ef0bc5b5bfdd91d61b42bcd184c694fe59e8fe`.
  The UI still showed `No Competition` and the historical-refresh warning, so
  this is historical sequential profile isolation for named source `6ee1d22`,
  rather than current selected-artifact or completed two-account lifecycle
  convergence.
- **PARTIAL:** The database portion of the adversarial participant-isolation
  and tamper matrix and current-source create/claim route continuity are
  proven, and both directions of the named-source sequential Simulator profile-
  root boundary passed for their cited historical artifacts. The successful
  create/accept runtime receipt remains historical.
  The consumed replacement-invitation replay is separately **PENDING** below;
  the remaining lifecycle isolation cases remain pending.
- **PASS:** PR #74 merged as `6dae97b` after exact-head review and CI, then only
  `submit-score-revision` advanced to active staging version 10. A downloaded
  source readback matched the merged entry point, both local shared
  dependencies, and Deno import map byte-for-byte. The credential-free probe
  retained the exact `400 invalid_request` fail-closed boundary. No migration,
  secret, other Function, or production resource changed during that
  deployment.
- **PASS:** Then-selected signed artifact `aa16411` completed fresh native authentication,
  reached warning-free authenticated Sharing, and produced one new-day
  HealthKit-derived score revision. The bounded hosted window contained exactly
  one HTTP-200 challenge and one HTTP-401 score submission with closed
  diagnostic `invalid_assertion_object`; the local queue added one terminal
  App Attest rejection and no pending entry. PR #76 reproduced the exact legacy
  signed-flag boundary, merged the narrow verification fix as `bb2910f`, and
  only `submit-score-revision` advanced from staging version 10 to active
  version 11. All four downloaded assets matched merged main byte-for-byte and
  the credential-free probe retained `400 invalid_request`; the other eight
  Function versions were unchanged. A later single-launch physical window
  accepted exactly one new HealthKit-derived revision: one challenge and one
  grant were created and consumed, one daily score revision was added, and the
  locally accepted outbox entry was removed after durable persistence. Exact
  server-side replays of that consumed challenge and consumed grant returned
  `app_attest_context_unavailable` and `app_attest_grant_unavailable`. The
  aggregate state was unchanged by the probe. Receipt SHA-256:
  `efb3ebf8dc877efc62fc9f682484e12116dd92a133c6a9d659a1dba5a6646f44`.
  Replacement-installation enrollment remains separately required.

## Paid-team signing and installation

- **PASS:** The retained signing setup readback found the paid Apple Developer
  team as an Admin team with one provisioned device; account membership is a
  last-observed fact.
- **PASS:** Automatic signing produced selected artifact
  `HealthComp-Staging-c5932ed-20260901.app` from exact build commit `c5932ed`
  and application source `76b797d` as a 23,180 KiB Staging device build for
  `23LUYD78QK.com.narenyenuganti.HealthComp.staging`. Its executable matched
  SHA-256 `1658b606f986ce39fc878673fc3b5b7e7fe495e72f386109be1181f4397a6e71`.
  Strict signing, exact public staging configuration, publishable-key shape,
  custom-scheme-only routing, paid-team capabilities, and frozen package-lock
  SHA-256 `436fe2d4c83e2e7bbe1f236afb6dcb81b0d5b530e4fa75aaf920a6da51519a21`
  passed. The copied 0600 local configuration and 1.5 GiB scratch root were
  removed while the root configuration was preserved. Privacy-safe build
  receipt `physical-current-build-c5932ed-2026-09-01T232030Z.json` has SHA-256
  `c98c3880971fbc0c02f3402b95ca5f85096243ce75d6f71222e5958602fa23a4`.
- **PASS:** The generated staging development profile expires
  `2027-08-16T05:23:35Z` and authorizes sandbox APNs, Sign in with Apple,
  HealthKit, HealthKit background delivery, and App Attest.
- **PASS:** On `2026-09-01`, previously selected artifact `c3a8fb2`
  over-installed the
  historical same-bundle app without erasing data. Before and after installation,
  aggregate profile state remained exactly one root, ten files, and 48,118 bytes.
  Exactly one launch restored authenticated Sharing without a sign-in prompt or
  warning. The app terminated with zero remaining processes, all temporary
  snapshot roots were removed, and iPhone Mirroring was minimized. Privacy-safe
  receipt SHA-256:
  `0383fde3ee55bceff2dbccbdf0a14195687471c12211822ad5f410a40c92e1e7`.
- **PASS:** On September 2 UTC, selected artifact `c5932ed` over-installed
  without erasing profile state. Pre-install state contained one profile root,
  eleven files, and thirteen observer receipts; post-install state was preserved
  exactly. One launch reached authenticated Sharing with no sign-in/setup,
  connection-error, or Health-prompt surface. This proves installation and
  retained-session continuity, not fresh native authorization or an accepted
  foreground score/App Attest submission. Receipt
  `physical-background-observer-process-replaced-c5932ed-2026-09-02T064419Z.json`
  has SHA-256 `1ba673b9763339a4a06ce0c88726c59464c5f57c2eb4664ce7f7521bfb453c83`.
  Its background gate remained false: no new receipt appeared and the final
  process differed from the armed process. No crash report was found in that
  window; the cause of process replacement was not established.
- **PARTIAL:** A later September 2 window on the same selected artifact
  increased the sealed event baseline from 38 to 44 receipts. All six new
  receipts were unique `observerWakeupBackground` entries, issue-free, and
  carried positive publication revisions; no foreground or disqualifying new
  receipt appeared, and all preexisting receipts were unchanged. The final
  readback found a different process, so same-process provenance was unproven
  and `gate_passed` remained `false`. Receipt
  `physical-background-observer-receipts-process-continuity-unproven-c5932ed-2026-09-02T221010Z.json`
  has SHA-256 `79bf470b8af7320b1b31b1ee7c2d073cdb0fa972dd9021dc48b1f1d077762bb7`.
  These selected-artifact receipts establish their dated subset only; current
  phone state requires a fresh readback.
- **PASS:** Build 1 from prior selected source commit
  `9d199377f5d72cb7bc90133c190e4e7681abfb41` was signed with the paid-team
  profile, freshly installed after device inventory confirmed that no
  HealthComp bundle was present, displayed the selected white app icon in
  Spotlight, and launched to the native Health Access prompt. At
  `2026-08-19T06:53Z`, after fresh action-time approval, the native
  `Turn On All` and final `Allow` actions enabled every category requested by
  HealthComp, and the selected build reached the authenticated Sharing UI using
  its restored session. This checked-in receipt contains no account identity,
  token, private screenshot, raw HealthKit datum, or exact Activity value. This proves
  prior-artifact signing, installation, icon rendering, launch, and Health
  authorization UI behavior; it does not prove those service paths on current
  selected artifact `c5932ed`, active-competition derived scores, or background
  delivery.
- **PASS:** At `2026-08-19T08:18:49Z`, then-selected source commit `dd0ed68` was
  signed with the same paid-team profile and over-installed on the physical
  iPhone. The app remained installed as
  `com.narenyenuganti.HealthComp.staging`, retained its authenticated session
  and local state, and passed the clean physical relaunch receipt ending at
  `2026-08-19T15:07Z`. This is same-bundle upgrade evidence, not the pending
  remove/reinstall replacement lifecycle.
- **PARTIAL:** Build 1 from historical source commit
  `1ca67af76b738bd7fbb19277b238b448a555f8ef`
  was installed and launched on the paired physical iPhone. Native Sign in
  with Apple completed, staging Supabase profile bootstrap required and
  accepted a user-selected display name, and the authenticated Sharing UI was
  read back at `2026-08-16T07:02:20Z`. No Apple account identity, token, or
  private screenshot was retained. This is historical capability evidence,
  not current-build Sign in with Apple evidence for selected release artifact
  `c5932ed`.
- **PARTIAL:** After the restored session was signed out, fresh native Sign in
  with Apple authorization completed directly on the physical iPhone for
  prior selected artifact `9d19937`. At `2026-08-19T06:59Z`, iPhone Mirroring
  read back the authenticated Sharing UI. Then-selected artifact `dd0ed68` later
  preserved that session through over-install and relaunch. This remains a
  historical supporting receipt. The later native authorization on then-
  selected artifact `dd0ed68` superseded the `9d19937` limitation at that time;
  neither historical receipt proves fresh authorization on current artifact
  `c5932ed`. No Apple account identity, authorization payload, token, or private
  screenshot is included.
- **PASS:** In the later user-approved sequence ending at
  `2026-08-19T17:13:03Z`, then-selected artifact `dd0ed68` itself completed sign-out,
  displayed its clean welcome screen, completed fresh native Sign in with
  Apple, and returned to authenticated Sharing without a warning. The evidence
  retains no account identity, authorization payload, token, private
  screenshot, raw HealthKit datum, or exact Activity value.
- **PASS:** On `2026-08-22` PDT, then-selected source commit `6ee1d22` was signed with
  the paid-team profile, passed strict signature and capability validation, and
  over-installed without erasing the existing profile-scoped app container;
  the stable profile-subtree counts remained unchanged. Exactly one
  controlled process launch occurred and the app was
  stopped afterward. Authenticated Sharing was visible with a competition-
  refresh warning. This historical receipt for named source `6ee1d22` does not
  prove selected artifact `c5932ed`'s fresh native Apple authorization,
  active HealthKit score, or App Attest request.
- **PASS:** In a separately approved historical physical sequence on
  `2026-08-23`, then-selected source `6ee1d22` launched exactly once at
  `07:08:39Z`, initiated exactly one native Sign in with Apple action at
  `07:09:19.909Z`, and the user directly confirmed sign-in after handling the
  system prompt. A privacy-safe post-confirmation readback found one profile-
  scoped root with ten aggregate files; it retained no identity, token, file
  content, profile identifier, HealthKit value, score, or screenshot. The
  mirror became privacy-black and interrupted, so this passes native physical
  authorization but not warning-free refresh. Receipt SHA-256:
  `f6decf0e161e306ab6f340db88e0c0edf50e3fe6fa297e1a3a05d1456aed0441`.

## Physical-device gates

| Gate | Status | Required evidence |
| --- | --- | --- |
| Signed staging launch | PASS | Selected artifact `c5932ed` is signed and strictly validated with executable SHA-256 `1658b606f986ce39fc878673fc3b5b7e7fe495e72f386109be1181f4397a6e71`. The September 2 selected installation receipt above proves state-preserving over-install and authenticated retained-session launch without a sign-in/setup, connection-error, or Health-prompt surface. It does not assert current phone state |
| Sign in with Apple | PARTIAL | Then-selected artifact `aa16411` completed one fresh native authorization and warning-free authenticated readback. Selected artifact `c5932ed` later preserved and restored the authenticated session through its September 2 over-install/launch. Fresh native authorization on the selected artifact remains pending |
| HealthKit | PARTIAL | Grant, revoke, and re-enable startup paths completed historically; then-selected artifact `aa16411` displayed an active-competition derived score and submitted one HealthKit-derived revision. The current checkpoint records September 29 accepted-score/binding evidence and September 30 warm background-observer receipts for `c93da2c`. These do not requalify every permission transition, establish foreground-refresh causality, or prove server acceptance from a background callback |
| Warm background observer | PASS (scoped readback) | September 30 `c93da2c` readback found 12 new unique, issue-free, positive-revision background receipts after an observed active-to-Home transition and fresh baseline, with matching sampled executable path/PID/profile. Receipt SHA-256: `6c6f91fb089458fe3e6944fb16061891aaf6f26b9f389ea133cd0602b3f93f5f`. The current checkpoint records the window, bounded eviction and proof limits. Continuous process lifetime, source-inode identity, cold-launch provenance and server score acceptance were not proved. Historical pre-fix `c3a8fb2` labels and the September 2 `c5932ed` readback with a changed process remain excluded; no old baseline was reused |
| APNs | PARTIAL | iOS authorization and one active sandbox installation were verified at `2026-08-16T07:04:49.701324Z`; foreground, background, and cold-route delivery remain pending |
| App Attest | PARTIAL | Then-selected artifact `aa16411` accepted one HealthKit-derived revision through one consumed challenge and grant, and exact server-side replay of each capability failed closed. Receipt SHA-256: `efb3ebf8dc877efc62fc9f682484e12116dd92a133c6a9d659a1dba5a6646f44`. Selected artifact `c5932ed` has installation and retained-session evidence but no attributable accepted foreground assertion receipt. Selected-artifact acceptance and replacement-installation enrollment remain pending |
| Account deletion | PENDING | Reauthorization, server-confirmed completion, local wipe, no resurrection, and preserved Former competitor history |
| Universal link | DEFERRED | User-approved private-beta deferral because no HTTPS invitation domain will be provided; custom-scheme fallback is not universal-link evidence |
| Replacement installation | PENDING | Same-phone remove/reinstall, new installation and App Attest enrollment, retired-installation isolation, and no local-data resurrection |

## Multi-user and operational gates

- **PARTIAL:** The retained account readbacks established two authenticated
  staging profiles in their dated windows; their current sessions were not
  refreshed for this snapshot.
  Then-selected artifact `dd0ed68` completed one replacement invitation,
  controlled custom-scheme sharing, cold physical acceptance, single hosted
  consumption, two-participant membership, and scheduled-state convergence on
  the approved one-physical-iPhone-plus-Simulator topology. This remains
  historical runtime evidence after selection advanced through `aa16411` and
  `c3a8fb2`; current selected artifact is `c5932ed`. PR #34
  continues to preserve terminal history and local journals without the former
  false warning.
- **PASS:** Historical receipts localized the generic activity warning to
  terminal-descriptor handling and then to an on-device Activity-read failure
  masking otherwise valid remote materialization. PR #34 and PR #62 corrected
  those boundaries. Exact merged main `224840e` then completed one Account A
  pull-to-refresh with one authenticated competition, no sign-in prompt, and no
  refresh warning. Later application source `fb55f93` subsequently restored
  Account B to the same warning-free one-competition state and repeated it
  after server-confirmed sign-out, zero-root teardown, and exactly one fresh
  native authorization. Both named-source receipts mounted exactly one
  isolated profile root and retained zero selected connection-loss, Apple-auth-
  failure, missing-entitlement, crash/fatal, or non-2xx markers. This does not
  replace physical-service or remaining two-account lifecycle evidence.
- **PARTIAL:** The replacement competition started on `2026-08-20` in its
  frozen `America/Los_Angeles` time zone. Then-selected physical artifact `aa16411`
  had two accepted revisions across two competition days from one
  participant at the August 25 readback. A bounded named-source Account B
  Simulator launch materialized
  the opponent's accepted aggregate score in warning-free authenticated
  Sharing with one isolated nine-file profile root. Receipt SHA-256:
  `e12fd592672636894d5a0b73724273d1dc3d0768d9a80a922aab5282405a2dfb`.
  No Account B score revision was created; Days 1...7, offline catch-up,
  tallying/results, history, rematch, mute, archive, and deep-link relaunch
  remain pending. Sequential Simulator profile-root teardown/remount, non-
  cross-load of the private outbox, cursor scoping, and remote installation
  retirement/re-registration pass.
- **PARTIAL:** The September 4 inventory now records one completed/archived
  competition, one `best_available` result, one award, and no unfinished or
  overdue unfinalized competition. Accepted revisions still come from only one
  distinct profile, with no final-window attestations or stable result.
  Aggregate counts cannot identify that profile as Account A or B. Waiting on
  the existing competition cannot close the remaining two-account scoring and
  full lifecycle gates. Preserve its completed history while preparing the
  missing two-participant evidence; Account B's own accepted score remains
  unproven by the retained account-specific receipts.
- **PARTIAL:** The rollback-only hosted database matrix proved its fixed
  synthetic cross-account reads and mutations, replayed claims, modified
  points, stale/conflicting revisions, result rewrites, deleted-profile access,
  private-column/raw-table denial, and unregistered-installation cases fail
  closed. Current-source create/claim route continuity is also proven, while
  the successful create/accept runtime receipt remains historical;
  the remaining lifecycle isolation evidence remains pending.
- **PENDING:** The consumed replacement-invitation token was not retained, so
  that historical token cannot supply the required replay receipt. The
  rollback-only synthetic verifier does not substitute for this lifecycle
  check. Create exactly one fresh transient staging invitation, consume it
  once, replay it once, and retain only privacy-safe aggregate evidence.
- **BLOCKED:** The September 4 staging inventory lists zero backups and PITR
  disabled. Restore rehearsal and an approved disposable target remain absent;
  plan entitlements/pricing require verification before deciding whether paid
  resources are required.
- **PARTIAL:** A read-only inventory ending at `2026-08-23T06:06:35Z` found a
  dedicated `healthcomp-production` project active and healthy in the same
  organization as staging. At that readback it had zero deployed Edge Functions and zero
  configured secret names. No repository link, API-key read, database access,
  provider inspection, migration inspection, deployment, secret change, or
  production mutation occurred. Production configuration, promotion, backup
  policy, and release evidence remain pending.
- **PARTIAL:** September 4 project inventory reports `healthcomp-production`
  as `INACTIVE`, superseding its August 23 active/healthy status. This readback
  did not inspect production configuration or deploy anything; production
  activation/preparation and the complete promotion gate remain pending.

## Completion rule

For the current controlled friends beta, use the
[October24 scope and four-item completion checklist](#controlled-friends-beta-scope--october-24-2026).
Deferred checks are not blockers for that boundary and must remain labelled
unverified, not passed. The broader rule below applies to full production
qualification, not to reinstating the owner-deferred tests in this beta.

Do not describe HealthComp as production-ready until every in-scope automated,
two-account staging, adversarial, physical-device, deletion, restore, secret,
privacy, and release-evidence gate is **PASS** under the approved one-physical-
iPhone-plus-Simulator topology. Simulator evidence is valid for invitation,
convergence, account switching, and participant isolation under that approved
topology. It is not a substitute for a gate that specifically requires
physical-device or service-level evidence. A successful build, installed app,
dashboard configuration, or source entitlement alone is likewise not service-
level evidence. A **DEFERRED** capability is not a blocker for this private-
beta boundary, but it must not be claimed as supported or verified.
