create or replace function public.submit_sleep_night(
  competition_id uuid,
  day_ordinal integer,
  sleep_basis_points integer
)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  input_competition_id alias for competition_id;
  input_day_ordinal alias for day_ordinal;
  input_basis_points alias for sleep_basis_points;
  caller_profile_id uuid := private.require_active_caller_profile_id();
  decision_time timestamptz := pg_catalog.statement_timestamp();
  target record;
  current_points integer;
  recipient record;
begin
  if input_competition_id is null
     or input_day_ordinal is null or input_day_ordinal not between 1 and 7
     or input_basis_points is null or input_basis_points not between 0 and 10000 then
    raise exception 'invalid_sleep_night' using errcode = '22023';
  end if;

  select c.id, c.lifecycle, c.time_zone_identifier, c.start_day,
    c.best_available_deadline, c.next_server_seq, p.left_at
  into target
  from public.competitions c
  join public.competition_participants p
    on p.competition_id = c.id and p.profile_id = caller_profile_id
   and p.state = 'accepted'
  join private.competition_sleep_matches s on s.competition_id = c.id
  where c.id = input_competition_id
  for no key update of c;

  if not found
     or target.left_at is not null
     or target.lifecycle not in ('scheduled', 'active', 'ends_today', 'tallying')
     or target.best_available_deadline <= decision_time
     or exists (select 1 from public.competition_results r
       where r.competition_id = target.id)
     or exists (select 1 from public.competition_group_results gr
       where gr.competition_id = target.id)
     or input_day_ordinal > (decision_time at time zone target.time_zone_identifier)::date
       - target.start_day + 1 then
    raise exception 'sleep_not_allowed' using errcode = 'P0001';
  end if;

  select n.sleep_basis_points into current_points
  from private.competition_sleep_nights n
  where n.competition_id = target.id and n.profile_id = caller_profile_id
    and n.day_ordinal = input_day_ordinal;

  if current_points is distinct from input_basis_points then
    insert into private.competition_sleep_nights as n (
      competition_id, profile_id, day_ordinal, sleep_basis_points, updated_at
    ) values (
      target.id, caller_profile_id, input_day_ordinal, input_basis_points, decision_time
    )
    on conflict on constraint competition_sleep_nights_pkey
    do update set sleep_basis_points = excluded.sleep_basis_points,
      updated_at = decision_time;

    for recipient in
      select p.profile_id
      from public.competition_participants p
      join public.profiles pr on pr.id = p.profile_id
      where p.competition_id = target.id and p.state = 'accepted'
        and pr.state = 'active'
      order by p.profile_id
    loop
      perform realtime.send(
        pg_catalog.jsonb_build_object(
          'server_cursor_hint', (target.next_server_seq - 1)::text
        ),
        'competition_changed',
        'profile:' || recipient.profile_id::text,
        true
      );
    end loop;
  end if;

  return pg_catalog.jsonb_build_object('competition_id', target.id,
    'day_ordinal', input_day_ordinal, 'sleep_basis_points', input_basis_points);
end;
$$;
