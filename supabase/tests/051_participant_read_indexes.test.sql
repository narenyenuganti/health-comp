begin;
create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, pg_catalog;
select plan(7);

create function pg_temp.plan_of(statement text) returns text language plpgsql as $$
declare
  line text;
  lines text := '';
begin
  for line in execute 'explain (costs off) ' || statement loop
    lines := lines || line || E'\n';
  end loop;
  return lines;
end;
$$;

set local enable_seqscan = off;
set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-0000000000a1","role":"authenticated"}',
  true
);

select alike(
  pg_temp.plan_of('select 1 from public.' || table_name),
  '%Index Cond: (%id = ANY (%',
  table_name || ' looks up the caller''s matches in an index'
)
from unnest(array[
  'competitions',
  'competition_participants',
  'daily_score_revisions',
  'participant_finalization_attestations',
  'competition_results',
  'competition_awards'
]) table_name;

reset role;

select is_empty(
  $$
    select a.indexrelid::regclass, b.indexrelid::regclass
    from pg_index a
    join pg_index b on b.indrelid = a.indrelid and b.indexrelid > a.indexrelid
    join pg_class c on c.oid = a.indrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname in ('public', 'private')
      and a.indkey = b.indkey
      and a.indclass = b.indclass
      and a.indoption = b.indoption
      and a.indpred is not distinct from b.indpred
      and a.indexprs is not distinct from b.indexprs
  $$,
  'no two indexes cover the same columns'
);

select * from finish();
rollback;
