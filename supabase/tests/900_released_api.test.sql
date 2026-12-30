-- Callable catalogue for build 1.0.15 (15). Unchanged from 1.0.14 (14).
begin;

set local role postgres;
create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, pg_catalog;

select plan(1);

select is_empty($released$
  with callable as (
    select p.proname::text as fn,
           pg_get_function_result(p.oid) as returns,
           coalesce(array_agg(a.arg order by a.n) filter (where a.n is not null), '{}') as args,
           coalesce(array_agg(a.arg order by a.n)
             filter (where a.n <= p.pronargs - p.pronargdefaults), '{}') as required
    from pg_proc p
    left join lateral (
      select coalesce(u.name, '') || ' ' || format_type(u.type, null) as arg,
             row_number() over (order by u.ord) as n
      from unnest(
        coalesce(p.proallargtypes, p.proargtypes::oid[]), p.proargmodes, p.proargnames
      ) with ordinality as u(type, mode, name, ord)
      where coalesce(u.mode, 'i') in ('i', 'b', 'v')
    ) a on true
    where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
      and (has_function_privilege('authenticated', p.oid, 'execute')
        or has_function_privilege('anon', p.oid, 'execute'))
    group by p.oid
  ),
  released(fn, returns, args, required) as (values
    ('accept_competition_challenge', 'jsonb', '{"competition_id uuid"}'::text[], '{"competition_id uuid"}'::text[]),
    ('accept_group_match', 'jsonb', '{"competition_id uuid"}'::text[], '{"competition_id uuid"}'::text[]),
    ('archive_competition', 'jsonb', '{"competition_id uuid"}'::text[], '{"competition_id uuid"}'::text[]),
    ('attest_final_window', 'jsonb', '{"competition_id uuid","semantic_event_id uuid","attestation_version bigint","basis text","accepted_revisions bigint[]","expected_window_commitment_sha256 text"}'::text[], '{"competition_id uuid","semantic_event_id uuid","attestation_version bigint","basis text","accepted_revisions bigint[]","expected_window_commitment_sha256 text"}'::text[]),
    ('block_challenger', 'jsonb', '{"competition_id uuid"}'::text[], '{"competition_id uuid"}'::text[]),
    ('block_profile', 'jsonb', '{"profile_id uuid"}'::text[], '{"profile_id uuid"}'::text[]),
    ('bootstrap_current_profile', 'jsonb', '{"suggested_display_name text"}'::text[], '{}'::text[]),
    ('cancel_competition', 'jsonb', '{"competition_id uuid"}'::text[], '{"competition_id uuid"}'::text[]),
    ('cancel_group_match', 'jsonb', '{"competition_id uuid"}'::text[], '{"competition_id uuid"}'::text[]),
    ('claim_competition_invite', 'uuid', '{"token_digest bytea"}'::text[], '{"token_digest bytea"}'::text[]),
    ('clear_profile_photo', 'jsonb', '{}'::text[], '{}'::text[]),
    ('create_group_match', 'jsonb', '{"format text","seats jsonb","time_zone_identifier text","creation_idempotency_key uuid"}'::text[], '{"format text","seats jsonb","time_zone_identifier text","creation_idempotency_key uuid"}'::text[]),
    ('decline_competition_challenge', 'jsonb', '{"competition_id uuid"}'::text[], '{"competition_id uuid"}'::text[]),
    ('decline_group_match', 'jsonb', '{"competition_id uuid"}'::text[], '{"competition_id uuid"}'::text[]),
    ('enable_sleep_scoring', 'jsonb', '{"competition_id uuid"}'::text[], '{"competition_id uuid"}'::text[]),
    ('fetch_competition_changes', 'jsonb', '{"competition_id uuid","after_server_seq bigint","page_size integer"}'::text[], '{"competition_id uuid","after_server_seq bigint"}'::text[]),
    ('get_career_sharing', 'jsonb', '{}'::text[], '{}'::text[]),
    ('get_career_summary', 'jsonb', '{"target_profile_id uuid"}'::text[], '{"target_profile_id uuid"}'::text[]),
    ('get_friend_settings', 'jsonb', '{}'::text[], '{}'::text[]),
    ('get_my_challenge_link', 'jsonb', '{}'::text[], '{}'::text[]),
    ('issue_app_attest_challenge', 'jsonb', '{"installation_id uuid","payload_sha256 text","key_id text"}'::text[], '{"installation_id uuid","payload_sha256 text","key_id text"}'::text[]),
    ('leave_group_match', 'jsonb', '{"competition_id uuid"}'::text[], '{"competition_id uuid"}'::text[]),
    ('list_blocked_profiles', 'jsonb', '{}'::text[], '{}'::text[]),
    ('list_challenges', 'jsonb', '{}'::text[], '{}'::text[]),
    ('list_competition_metrics', 'jsonb', '{}'::text[], '{}'::text[]),
    ('list_competition_reactions', 'jsonb', '{}'::text[], '{}'::text[]),
    ('list_current_notification_mutes', 'jsonb', '{}'::text[], '{}'::text[]),
    ('list_friends', 'jsonb', '{}'::text[], '{}'::text[]),
    ('list_group_matches', 'jsonb', '{}'::text[], '{}'::text[]),
    ('list_profile_photos', 'jsonb', '{"profile_ids uuid[]"}'::text[], '{"profile_ids uuid[]"}'::text[]),
    ('list_sleep_scoring', 'jsonb', '{}'::text[], '{}'::text[]),
    ('nudge_competition_participant', 'jsonb', '{"competition_id uuid"}'::text[], '{"competition_id uuid"}'::text[]),
    ('nudge_competition_participant', 'jsonb', '{"competition_id uuid","recipient_profile_id uuid"}'::text[], '{"competition_id uuid","recipient_profile_id uuid"}'::text[]),
    ('own_profile_photo', 'jsonb', '{}'::text[], '{}'::text[]),
    ('preview_competition_invite', 'jsonb', '{"token_digest bytea"}'::text[], '{"token_digest bytea"}'::text[]),
    ('preview_group_match', 'jsonb', '{"competition_id uuid"}'::text[], '{"competition_id uuid"}'::text[]),
    ('register_current_device_installation', 'jsonb', '{"installation_id uuid","apns_token text","environment text"}'::text[], '{"installation_id uuid","apns_token text","environment text"}'::text[]),
    ('register_current_device_installation', 'jsonb', '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean"}'::text[], '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean"}'::text[]),
    ('register_current_device_installation', 'jsonb', '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean","supports_reactions boolean"}'::text[], '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean","supports_reactions boolean"}'::text[]),
    ('register_current_device_installation', 'jsonb', '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean","supports_reactions boolean","muted_push_kinds text[]"}'::text[], '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean","supports_reactions boolean","muted_push_kinds text[]"}'::text[]),
    ('register_current_device_installation', 'jsonb', '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean","supports_reactions boolean","muted_push_kinds text[]","supports_group_matches boolean"}'::text[], '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean","supports_reactions boolean","muted_push_kinds text[]","supports_group_matches boolean"}'::text[]),
    ('register_current_device_installation', 'jsonb', '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean","supports_reactions boolean","supports_friends boolean","muted_push_kinds text[]"}'::text[], '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean","supports_reactions boolean","supports_friends boolean","muted_push_kinds text[]"}'::text[]),
    ('register_current_device_installation', 'jsonb', '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean","supports_reactions boolean","supports_friends boolean","muted_push_kinds text[]","supports_group_matches boolean"}'::text[], '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean","supports_reactions boolean","supports_friends boolean","muted_push_kinds text[]","supports_group_matches boolean"}'::text[]),
    ('register_current_device_installation', 'jsonb', '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean","supports_reactions boolean","supports_friends boolean","muted_push_kinds text[]","supports_group_matches boolean","supports_badge boolean"}'::text[], '{"installation_id uuid","apns_token text","environment text","supports_challenges boolean","supports_reactions boolean","supports_friends boolean","muted_push_kinds text[]","supports_group_matches boolean","supports_badge boolean"}'::text[]),
    ('remove_current_device_installation', 'jsonb', '{"installation_id uuid"}'::text[], '{"installation_id uuid"}'::text[]),
    ('remove_friend', 'jsonb', '{"profile_id uuid"}'::text[], '{"profile_id uuid"}'::text[]),
    ('report_profile', 'jsonb', '{"profile_id uuid"}'::text[], '{"profile_id uuid"}'::text[]),
    ('report_profile_photo', 'jsonb', '{"profile_id uuid"}'::text[], '{"profile_id uuid"}'::text[]),
    ('reset_my_challenge_link', 'jsonb', '{}'::text[], '{}'::text[]),
    ('resolve_challenge_link', 'jsonb', '{"code text"}'::text[], '{"code text"}'::text[]),
    ('resolve_invitation_recipient', 'jsonb', '{"profile_id uuid"}'::text[], '{"profile_id uuid"}'::text[]),
    ('respond_to_friend_request', 'jsonb', '{"profile_id uuid","accept boolean"}'::text[], '{"profile_id uuid","accept boolean"}'::text[]),
    ('search_people', 'jsonb', '{"query text"}'::text[], '{"query text"}'::text[]),
    ('send_friend_request', 'jsonb', '{"profile_id uuid"}'::text[], '{"profile_id uuid"}'::text[]),
    ('set_career_sharing', 'jsonb', '{"enabled boolean"}'::text[], '{"enabled boolean"}'::text[]),
    ('set_competition_metrics', 'jsonb', '{"competition_id uuid","move boolean","exercise boolean","stand boolean","sleep boolean"}'::text[], '{"competition_id uuid","move boolean","exercise boolean","stand boolean","sleep boolean"}'::text[]),
    ('set_competition_reaction', 'jsonb', '{"competition_id uuid","day_ordinal integer","reaction text"}'::text[], '{"competition_id uuid","day_ordinal integer","reaction text"}'::text[]),
    ('set_competition_reaction', 'jsonb', '{"competition_id uuid","day_ordinal integer","reaction text","target_profile_id uuid"}'::text[], '{"competition_id uuid","day_ordinal integer","reaction text","target_profile_id uuid"}'::text[]),
    ('set_current_notification_mute', 'jsonb', '{"opponent_profile_id uuid","is_muted boolean"}'::text[], '{"opponent_profile_id uuid","is_muted boolean"}'::text[]),
    ('set_profile_photo', 'jsonb', '{"photo_version uuid"}'::text[], '{"photo_version uuid"}'::text[]),
    ('set_username', 'jsonb', '{"username text"}'::text[], '{"username text"}'::text[]),
    ('sign_up_with_username', 'jsonb', '{"username text"}'::text[], '{"username text"}'::text[]),
    ('submit_attested_score_revision', 'jsonb', '{"grant_id uuid","competition_id uuid","semantic_event_id uuid","day_ordinal integer","client_revision bigint","evaluated_at timestamp with time zone","move_mode text","stand_mode text","move_basis_points integer","exercise_basis_points integer","stand_basis_points integer","availability_reason text","scoring_policy_identity text","payload_sha256 text","expected_wire_content_sha256 text"}'::text[], '{"grant_id uuid","competition_id uuid","semantic_event_id uuid","day_ordinal integer","client_revision bigint","evaluated_at timestamp with time zone","move_mode text","stand_mode text","move_basis_points integer","exercise_basis_points integer","stand_basis_points integer","availability_reason text","scoring_policy_identity text","payload_sha256 text","expected_wire_content_sha256 text"}'::text[]),
    ('submit_sleep_night', 'jsonb', '{"competition_id uuid","day_ordinal integer","sleep_basis_points integer"}'::text[], '{"competition_id uuid","day_ordinal integer","sleep_basis_points integer"}'::text[]),
    ('unblock_profile', 'jsonb', '{"profile_id uuid"}'::text[], '{"profile_id uuid"}'::text[]),
    ('update_current_profile', 'jsonb', '{"new_display_name text"}'::text[], '{"new_display_name text"}'::text[]),
    ('update_friend_settings', 'jsonb', '{"show_in_search boolean","challenge_policy text"}'::text[], '{"show_in_search boolean","challenge_policy text"}'::text[]),
    ('username_available', 'jsonb', '{"username text"}'::text[], '{"username text"}'::text[])
  )
  select r.fn, r.args from released r
  where not exists (
    select 1 from callable c
    where c.fn = r.fn and c.returns = r.returns
      and r.args <@ c.args and c.required <@ r.required
  )
  or (select count(*) from callable c
      where c.fn = r.fn
        and array(select split_part(x, ' ', 1) from unnest(r.args) x)
          <@ array(select split_part(x, ' ', 1) from unnest(c.args) x)
        and array(select split_part(x, ' ', 1) from unnest(c.required) x)
          <@ array(select split_part(x, ' ', 1) from unnest(r.args) x)) <> 1
$released$,
  'builds up to 1.0.14 (14) can still call every function they shipped with; if not, keep the old function and add the change as optional arguments or a new overload');

select * from finish();
rollback;
