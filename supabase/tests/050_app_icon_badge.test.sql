begin;
create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, pg_catalog;
select no_plan();

create function pg_temp.pid(n integer) returns uuid language sql immutable as $$
  select md5('badge-profile-' || n)::uuid
$$;
create function pg_temp.uid(n integer) returns uuid language sql immutable as $$
  select md5('badge-auth-' || n)::uuid
$$;
create function pg_temp.iid(n integer) returns uuid language sql immutable as $$
  select md5('badge-install-' || n)::uuid
$$;
create function pg_temp.tok(n integer) returns text language sql immutable as $$
  select md5('badge-token-' || n) || md5('badge-token-' || n)
$$;
create function pg_temp.as_user(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.uid(n))::text, true);
$$;
create function pg_temp.as_service() returns void language sql as $$
  select set_config('request.jwt.claims', '{"role":"service_role"}', true);
$$;
create function pg_temp.invite(sender integer, recipient integer) returns uuid language plpgsql as $$
declare
  code text;
begin
  perform pg_temp.as_user(recipient);
  code := public.get_my_challenge_link()->>'code';
  perform pg_temp.as_service();
  return public.create_competition_invite_from_link(
    extensions.digest(gen_random_uuid()::text, 'sha256'),
    'UTC', pg_temp.uid(sender), gen_random_uuid(), 1::smallint, code
  );
end;
$$;
create function pg_temp.reset_work() returns void language sql as $$
  update private.competition_notification_work
  set state = 'pending', lease_token = null, lease_expires_at = null,
      leased_apns_token_sha256 = null, completed_at = null
  where state in ('leased', 'sent', 'suppressed');
$$;

insert into auth.users(id) select pg_temp.uid(n) from generate_series(1, 6) n;
insert into public.profiles(id, auth_user_id, display_name, username, show_in_search, challenge_policy, state)
  select pg_temp.pid(n), pg_temp.uid(n), 'Badge ' || n, 'badgeuser' || n, true, 'friends_and_link', 'active'
  from generate_series(1, 6) n;
insert into public.device_installations(
  profile_id, installation_id, apns_token, environment, state,
  supports_challenges, supports_reactions, supports_friends, supports_group_matches, supports_badge
)
  select pg_temp.pid(n), pg_temp.iid(n), pg_temp.tok(n), 'sandbox', 'active',
    true, true, true, true, true
  from generate_series(2, 6) n;
insert into private.friendships(profile_low, profile_high)
  select least(pg_temp.pid(a), pg_temp.pid(b)), greatest(pg_temp.pid(a), pg_temp.pid(b))
  from (values (1, 4), (1, 5), (1, 6), (4, 5), (5, 6)) pairs(a, b);

select ok(
  not has_function_privilege('authenticated', 'public.lease_competition_notification_work(integer,integer,boolean,boolean)', 'execute')
  and not has_function_privilege('anon', 'public.lease_competition_notification_work(integer,integer,boolean,boolean)', 'execute')
  and has_function_privilege('service_role', 'public.lease_competition_notification_work(integer,integer,boolean,boolean)', 'execute'),
  'badge lease overload is service_role-only'
);

select ok(
  has_function_privilege('authenticated', 'public.register_current_device_installation(uuid,text,text,boolean,boolean,boolean,text[],boolean,boolean)', 'execute')
  and not has_function_privilege('anon', 'public.register_current_device_installation(uuid,text,text,boolean,boolean,boolean,text[],boolean,boolean)', 'execute')
  and not has_function_privilege('service_role', 'public.register_current_device_installation(uuid,text,text,boolean,boolean,boolean,text[],boolean,boolean)', 'execute'),
  'badge installation overload is authenticated-only'
);

select pg_temp.as_user(1);
select throws_ok(
  $$select public.register_current_device_installation(pg_temp.iid(1), pg_temp.tok(1), 'sandbox', true, true, true, '{}'::text[], true, null)$$,
  '22023', 'invalid_installation_request',
  'null supports_badge is rejected'
);

select lives_ok(
  $$select public.register_current_device_installation(pg_temp.iid(1), pg_temp.tok(1), 'sandbox', true, true, true, '{}'::text[], true, true)$$,
  'new installation advertises supports_badge'
);
select is(
  (select supports_badge from public.device_installations where profile_id = pg_temp.pid(1) and installation_id = pg_temp.iid(1)),
  true,
  'supports_badge is persisted as true'
);

select lives_ok(
  $$select public.register_current_device_installation(pg_temp.iid(1), pg_temp.tok(1), 'sandbox', true, true, true, '{}'::text[], true)$$,
  '8-arg overload stays callable for older builds'
);
select is(
  (select supports_badge from public.device_installations where profile_id = pg_temp.pid(1) and installation_id = pg_temp.iid(1)),
  false,
  'older overload clears supports_badge to false'
);

select lives_ok(
  $$select public.register_current_device_installation(pg_temp.iid(1), pg_temp.tok(1), 'sandbox', true, true, true, '{}'::text[], true, true)$$,
  're-enables supports_badge on user 1 installation'
);
select lives_ok(
  $$select public.register_current_device_installation(pg_temp.iid(101), pg_temp.tok(101), 'sandbox', true, true, true, '{}'::text[], true, false)$$,
  'registers legacy installation without badge support on user 1'
);

select pg_temp.as_service();
select throws_ok(
  $$select public.lease_competition_notification_work(25, 180, true, null)$$,
  '22023', 'invalid_badge_capability',
  'null supports_badge on lease is rejected'
);

create temporary table ids(label text primary key, id uuid);
insert into ids values ('duel-live', pg_temp.invite(2, 1));
insert into ids values ('duel-expired', pg_temp.invite(3, 1));
update public.competitions
set invitation_expires_at = now() - interval '1 minute'
where id = (select id from ids where label = 'duel-expired');
insert into ids values ('duel-outgoing', pg_temp.invite(1, 4));

select pg_temp.as_user(2);
select public.send_friend_request(pg_temp.pid(1));
select pg_temp.as_user(3);
select public.send_friend_request(pg_temp.pid(1));

select pg_temp.as_user(4);
insert into ids values ('group-pending', (
  public.create_group_match(
    'three_way',
    jsonb_build_array(
      jsonb_build_object('kind', 'human', 'profile_id', pg_temp.pid(4)),
      jsonb_build_object('kind', 'human', 'profile_id', pg_temp.pid(1)),
      jsonb_build_object('kind', 'human', 'profile_id', pg_temp.pid(5))
    ),
    'UTC',
    gen_random_uuid()
  )->>'competition_id'
)::uuid);

select pg_temp.as_user(5);
insert into ids values ('group-accepted-by-me', (
  public.create_group_match(
    'three_way',
    jsonb_build_array(
      jsonb_build_object('kind', 'human', 'profile_id', pg_temp.pid(5)),
      jsonb_build_object('kind', 'human', 'profile_id', pg_temp.pid(1)),
      jsonb_build_object('kind', 'human', 'profile_id', pg_temp.pid(6))
    ),
    'UTC',
    gen_random_uuid()
  )->>'competition_id'
)::uuid);
select pg_temp.as_user(1);
select public.accept_group_match((select id from ids where label = 'group-accepted-by-me'));

select pg_temp.as_service();
create temporary table lease_rows(label text, payload jsonb);
insert into lease_rows values ('legacy-3-arg', public.lease_competition_notification_work(100, 180, true));
select is(
  (select count(*)::bigint from jsonb_array_elements((select payload->'items' from lease_rows where label = 'legacy-3-arg')) e where e ? 'badgeCount'),
  0::bigint,
  'legacy 3-arg lease never adds badgeCount'
);

select pg_temp.reset_work();
insert into lease_rows values ('badge-4-arg', public.lease_competition_notification_work(100, 180, true, true));

select is(
  (
    select count(*)::bigint
    from jsonb_array_elements((select payload->'items' from lease_rows where label = 'badge-4-arg')) e
    where e->>'apnsToken' = pg_temp.tok(101) and e ? 'badgeCount'
  ),
  0::bigint,
  'installations without supports_badge omit badgeCount'
);

select is(
  (
    select distinct (e->>'badgeCount')::integer
    from jsonb_array_elements((select payload->'items' from lease_rows where label = 'badge-4-arg')) e
    where e->>'apnsToken' = pg_temp.tok(1) and e->>'kind' = 'challenge_received'
  ),
  4,
  'badgeCount sums 1 live duel + 1 unaccepted group invite + 2 pending friend requests, excluding expired/outgoing/accepted'
);

select pg_temp.as_user(1);
select lives_ok(
  $$select public.register_current_device_installation(pg_temp.iid(1), pg_temp.tok(1), 'sandbox', true, true, true, array['friend_request']::text[], true, true)$$,
  'user 1 turns off friend_request notifications'
);

select pg_temp.as_service();
select pg_temp.reset_work();
insert into lease_rows values ('friend-muted', public.lease_competition_notification_work(100, 180, true, true));
select is(
  (
    select distinct (e->>'badgeCount')::integer
    from jsonb_array_elements((select payload->'items' from lease_rows where label = 'friend-muted')) e
    where e->>'apnsToken' = pg_temp.tok(1) and e->>'kind' = 'challenge_received'
  ),
  2,
  'muted friend_request excludes pending friend requests from badgeCount'
);

select pg_temp.as_user(4);
select public.cancel_group_match((select id from ids where label = 'group-pending'));
select pg_temp.as_user(2);
select public.cancel_competition((select id from ids where label = 'duel-live'));

select pg_temp.as_service();
insert into lease_rows values ('after-cancels', public.lease_competition_notification_work(100, 180, true, true));
select is(
  (
    select distinct (e->>'badgeCount')::integer
    from jsonb_array_elements((select payload->'items' from lease_rows where label = 'after-cancels')) e
    where e->>'apnsToken' = pg_temp.tok(1) and e->>'kind' = 'match_cancelled'
  ),
  0,
  'cancelling the remaining pending challenges drops badgeCount to zero'
);

set constraints all immediate;
select * from finish();
rollback;
