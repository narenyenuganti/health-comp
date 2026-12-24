alter policy competitions_participant_read on public.competitions
  using (id = any (array(select private.current_duel_competition_ids())));
alter policy competition_participants_participant_read on public.competition_participants
  using (competition_id = any (array(select private.current_duel_competition_ids())));
alter policy daily_score_revisions_participant_read on public.daily_score_revisions
  using (competition_id = any (array(select private.current_duel_competition_ids())));
alter policy participant_attestations_participant_read on public.participant_finalization_attestations
  using (competition_id = any (array(select private.current_duel_competition_ids())));
alter policy competition_results_participant_read on public.competition_results
  using (competition_id = any (array(select private.current_duel_competition_ids())));
alter policy competition_awards_participant_read on public.competition_awards
  using (competition_id = any (array(select private.current_duel_competition_ids())));

drop index public.competition_change_log_cursor_idx;
drop index public.daily_score_revisions_participant_day_idx;
