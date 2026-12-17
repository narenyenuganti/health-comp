alter table public.device_installations
  add column supports_badge boolean not null default false;

create function public.register_current_device_installation(
  installation_id uuid,
  apns_token text,
  environment text,
  supports_challenges boolean,
  supports_reactions boolean,
  supports_friends boolean,
  muted_push_kinds text[],
  supports_group_matches boolean,
  supports_badge boolean
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  input_installation_id alias for installation_id;
  input_apns_token alias for apns_token;
  input_environment alias for environment;
  input_supports_challenges alias for supports_challenges;
  input_supports_reactions alias for supports_reactions;
  input_muted_push_kinds alias for muted_push_kinds;
  input_supports_friends alias for supports_friends;
  input_supports_group_matches alias for supports_group_matches;
  input_supports_badge alias for supports_badge;
  caller_profile_id uuid;
  token_owner_profile_id uuid;
  token_owner_installation_id uuid;
  installation_record record;
begin
  if (select auth.role()) is distinct from 'authenticated'
     or (select auth.uid()) is null then
    raise exception 'authentication_required' using errcode = '42501';
  end if;

  select profile_row.id
  into caller_profile_id
  from public.profiles profile_row
  where profile_row.auth_user_id = (select auth.uid())
    and profile_row.state = 'active';

  if caller_profile_id is null then
    raise exception 'active_profile_required' using errcode = '42501';
  end if;

  if input_installation_id is null
     or input_apns_token is null
     or input_apns_token !~ '^[0-9a-f]{64,200}$'
     or input_environment not in ('sandbox', 'production')
     or input_supports_challenges is null
     or input_supports_reactions is null
     or input_supports_friends is null
     or input_supports_group_matches is null
     or input_supports_badge is null
     or input_muted_push_kinds is null
     or not coalesce(
       input_muted_push_kinds <@ array['nudge', 'reaction', 'friend_request', 'friend_accepted']::text[], false
     ) then
    raise exception 'invalid_installation_request' using errcode = '22023';
  end if;

  select installation_row.profile_id, installation_row.installation_id
  into token_owner_profile_id, token_owner_installation_id
  from public.device_installations installation_row
  where installation_row.apns_token = input_apns_token
  for update;

  if found and token_owner_profile_id <> caller_profile_id then
    raise exception 'installation_unavailable' using errcode = 'P0001';
  end if;

  if found and token_owner_installation_id <> input_installation_id then
    update public.device_installations as stale_installation
    set state = 'revoked',
        updated_at = pg_catalog.statement_timestamp()
    where stale_installation.profile_id = caller_profile_id
      and stale_installation.installation_id = token_owner_installation_id;
  end if;

  begin
    insert into public.device_installations as installation_target (
      profile_id, installation_id, apns_token, environment, state,
      supports_challenges, supports_reactions, supports_friends,
      muted_push_kinds, supports_group_matches, supports_badge
    ) values (
      caller_profile_id, input_installation_id, input_apns_token,
      input_environment, 'active', input_supports_challenges,
      input_supports_reactions, input_supports_friends,
      input_muted_push_kinds, input_supports_group_matches, input_supports_badge
    )
    on conflict on constraint device_installations_profile_installation_unique
    do update
    set apns_token = excluded.apns_token,
        environment = excluded.environment,
        state = 'active',
        supports_challenges = excluded.supports_challenges,
        supports_reactions = excluded.supports_reactions,
        supports_friends = excluded.supports_friends,
        supports_group_matches = excluded.supports_group_matches,
        supports_badge = excluded.supports_badge,
        muted_push_kinds = excluded.muted_push_kinds,
        updated_at = pg_catalog.statement_timestamp()
    returning installation_target.installation_id,
              installation_target.environment,
              installation_target.state
    into installation_record;
  exception
    when unique_violation then
      raise exception 'installation_unavailable' using errcode = 'P0001';
  end;

  return pg_catalog.jsonb_build_object(
    'installation_id', installation_record.installation_id,
    'environment', installation_record.environment,
    'state', installation_record.state
  );
end;
$$;

create or replace function public.register_current_device_installation(
  installation_id uuid,
  apns_token text,
  environment text,
  supports_challenges boolean,
  supports_reactions boolean,
  supports_friends boolean,
  muted_push_kinds text[],
  supports_group_matches boolean
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  return public.register_current_device_installation(
    installation_id,
    apns_token,
    environment,
    supports_challenges,
    supports_reactions,
    supports_friends,
    muted_push_kinds,
    supports_group_matches,
    false
  );
end;
$$;

revoke all on function public.register_current_device_installation(
  uuid, text, text, boolean, boolean, boolean, text[], boolean, boolean
) from public, anon, authenticated, service_role;

grant execute on function public.register_current_device_installation(
  uuid, text, text, boolean, boolean, boolean, text[], boolean, boolean
) to authenticated;

create function private.pending_badge_count(
  target_profile_id uuid,
  include_friend_requests boolean,
  as_of timestamptz
)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select (
    coalesce((
      select count(*)::integer
      from public.competitions c
      join public.profiles sender
        on sender.id = c.creator_profile_id
      where c.format = 'duel'
        and c.invited_profile_id = target_profile_id
        and c.lifecycle = 'pending'
        and c.invitation_expires_at > as_of
        and sender.state = 'active'
        and not private.people_blocked(c.creator_profile_id, target_profile_id)
    ), 0)
    + coalesce((
      select count(*)::integer
      from public.competitions c
      join public.competition_participants cp
        on cp.competition_id = c.id
       and cp.profile_id = target_profile_id
      where c.format <> 'duel'
        and c.lifecycle = 'pending'
        and c.invitation_expires_at > as_of
        and c.creator_profile_id <> target_profile_id
        and cp.state = 'pending'
        and not private.group_lineup_blocked(c.id)
        and not exists (
          select 1
          from public.competition_participants other_cp
          join public.profiles other_profile
            on other_profile.id = other_cp.profile_id
          where other_cp.competition_id = c.id
            and other_profile.state <> 'active'
        )
    ), 0)
    + case when include_friend_requests then coalesce((
      select count(*)::integer
      from private.friend_requests r
      join public.profiles sender
        on sender.id = r.sender_profile_id
      where r.recipient_profile_id = target_profile_id
        and sender.state = 'active'
        and not private.people_blocked(r.sender_profile_id, target_profile_id)
    ), 0) else 0 end
  );
$$;

revoke all on function private.pending_badge_count(uuid, boolean, timestamptz)
  from public, anon, authenticated, service_role;

create function public.lease_competition_notification_work(
  batch_size integer,
  lease_seconds integer,
  supports_friends boolean,
  supports_badge boolean
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  input_batch_size alias for batch_size;
  input_lease_seconds alias for lease_seconds;
  input_supports_friends alias for supports_friends;
  input_supports_badge alias for supports_badge;
  as_of timestamptz := pg_catalog.statement_timestamp();
  result jsonb;
begin
  if (select auth.role()) is distinct from 'service_role' then
    raise exception 'service_role_required' using errcode = '42501';
  end if;
  if input_batch_size is null or input_batch_size not between 1 and 100 then
    raise exception 'invalid_batch_size' using errcode = '22023';
  end if;
  if input_lease_seconds is null or input_lease_seconds not between 15 and 300 then
    raise exception 'invalid_lease_seconds' using errcode = '22023';
  end if;
  if input_supports_friends is null then
    raise exception 'invalid_friends_capability' using errcode = '22023';
  end if;
  if input_supports_badge is null then
    raise exception 'invalid_badge_capability' using errcode = '22023';
  end if;

  with locked_candidates as materialized (
    select work_row.id,
           work_row.available_at,
           work_row.created_at,
           installation_row.apns_token,
           installation_row.environment,
           installation_row.supports_badge,
           installation_row.muted_push_kinds,
           case
             when work_row.kind in ('friend_request', 'friend_accepted')
               and (source_profile_row.state is distinct from 'active'
                 or profile_row.state is distinct from 'active'
                 or private.people_blocked(work_row.source_profile_id, work_row.recipient_profile_id)
                 or (work_row.kind = 'friend_request' and not exists (
                   select 1 from private.friend_requests r
                   where r.sender_profile_id = work_row.source_profile_id
                     and r.recipient_profile_id = work_row.recipient_profile_id))
                 or (work_row.kind = 'friend_accepted' and not private.are_friends(
                   work_row.source_profile_id, work_row.recipient_profile_id)))
               then 'superseded'
             when work_row.kind in ('friend_request', 'friend_accepted')
               and not installation_row.supports_friends then 'discarded'
             when work_row.attempt_count >= 10
               or installation_row.installation_id is null
               or installation_row.state <> 'active'
               or (competition_row.format <> 'duel' and not installation_row.supports_group_matches)
               or profile_row.id is null
               or profile_row.state <> 'active'
               or (work_row.kind in ('challenge_received', 'challenge_declined',
                     'match_cancelled')
                   and (source_profile_row.state is distinct from 'active'
                     or not installation_row.supports_challenges))
               or (work_row.kind = 'challenge_received'
                   and (competition_row.lifecycle is distinct from 'pending'
                     or competition_row.invitation_expires_at <= as_of))
               or (work_row.kind = 'nudge'
                   and (source_profile_row.state is distinct from 'active'
                     or coalesce(competition_row.lifecycle, '') not in
                       ('scheduled', 'active', 'ends_today', 'tallying')))
               then 'discarded'
             when (work_row.competition_id is not null and exists (
               select 1
               from private.competition_notification_mutes mute_row
               where mute_row.profile_id = work_row.recipient_profile_id
                 and mute_row.opponent_profile_id
                   = work_row.source_profile_id
             ))
               or work_row.kind = any(installation_row.muted_push_kinds)
               then 'suppressed'
             else 'lease'
           end as disposition
    from private.competition_notification_work work_row
    left join public.device_installations installation_row
      on installation_row.profile_id = work_row.recipient_profile_id
     and installation_row.installation_id = work_row.installation_id
    left join public.profiles profile_row
      on profile_row.id = work_row.recipient_profile_id
    left join public.profiles source_profile_row
      on source_profile_row.id = work_row.source_profile_id
    left join public.competitions competition_row
      on competition_row.id = work_row.competition_id
    where (input_supports_friends or work_row.kind not in ('friend_request', 'friend_accepted'))
      and (
        work_row.state = 'pending'
        or (
          work_row.state = 'leased'
          and work_row.lease_expires_at <= as_of
        )
      )
    order by work_row.available_at, work_row.created_at, work_row.id
    for update of work_row skip locked
    limit input_batch_size * 4
  ), housekept as (
    update private.competition_notification_work work_row
    set state = candidate.disposition,
        lease_token = null,
        lease_expires_at = null,
        leased_apns_token_sha256 = null,
        updated_at = as_of,
        completed_at = as_of
    from locked_candidates candidate
    where work_row.id = candidate.id
      and candidate.disposition in ('discarded', 'suppressed', 'superseded')
    returning work_row.id
  ), candidates as materialized (
    select candidate.id,
           candidate.apns_token,
           candidate.environment,
           candidate.supports_badge,
           candidate.muted_push_kinds,
           candidate.created_at
    from locked_candidates candidate
    where candidate.disposition = 'lease'
      and candidate.available_at <= as_of
    order by candidate.available_at, candidate.created_at, candidate.id
    limit input_batch_size
  ), leased as (
    update private.competition_notification_work work_row
    set state = 'leased',
        attempt_count = work_row.attempt_count + 1,
        lease_token = extensions.gen_random_uuid(),
        lease_expires_at = as_of
          + pg_catalog.make_interval(secs => input_lease_seconds),
        leased_apns_token_sha256 = extensions.digest(
          candidate.apns_token, 'sha256'
        ),
        updated_at = as_of,
        completed_at = null
    from candidates candidate
    where work_row.id = candidate.id
    returning work_row.id,
              work_row.lease_token,
              work_row.semantic_id,
              work_row.competition_id,
              work_row.kind,
              work_row.recipient_profile_id,
              candidate.created_at,
              candidate.apns_token,
              candidate.environment,
              candidate.supports_badge,
              candidate.muted_push_kinds
  )
  select pg_catalog.jsonb_build_object(
    'items', coalesce(
      pg_catalog.jsonb_agg(
        pg_catalog.jsonb_build_object(
          'workId', leased.id,
          'leaseToken', leased.lease_token,
          'semanticId', leased.semantic_id,
          'competitionId', leased.competition_id,
          'kind', leased.kind,
          'apnsToken', leased.apns_token,
          'environment', leased.environment
        ) || case when leased.kind in ('friend_request', 'friend_accepted')
          then '{"supportsFriends":true}'::jsonb else '{}'::jsonb end
          || case when input_supports_badge and leased.supports_badge
          then pg_catalog.jsonb_build_object(
            'badgeCount',
            private.pending_badge_count(
              leased.recipient_profile_id,
              not ('friend_request' = any(leased.muted_push_kinds)),
              as_of
            )
          )
          else '{}'::jsonb end
        order by leased.created_at, leased.id
      ),
      '[]'::jsonb
    )
  )
  into result
  from leased;

  return result;
end;
$$;

create or replace function public.lease_competition_notification_work(
  batch_size integer,
  lease_seconds integer,
  supports_friends boolean
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  return public.lease_competition_notification_work(
    batch_size,
    lease_seconds,
    supports_friends,
    false
  );
end;
$$;

revoke all on function public.lease_competition_notification_work(
  integer, integer, boolean, boolean
) from public, anon, authenticated, service_role;

grant execute on function public.lease_competition_notification_work(
  integer, integer, boolean, boolean
) to service_role;
