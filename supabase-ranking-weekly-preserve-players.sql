-- Mantém os ouvintes já cadastrados no ranking como participantes de cada ciclo semanal.
-- A pontuação reinicia, mas os nomes/participantes não são removidos.

insert into public.radio_ranking_weekly_scores (week_id, visitor_id, listening_seconds, updated_at)
select c.week_id, r.visitor_id, 0, now()
from public.radio_ranking_weekly_contests c
cross join public.radio_listener_rankings r
where c.settled_at is null
on conflict (week_id, visitor_id) do nothing;

create or replace function public.ensure_radio_ranking_week()
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_week_id bigint;
  v_starts_at timestamptz;
  v_ends_at timestamptz;
  v_now timestamptz;
begin
  perform pg_advisory_xact_lock(72419031, 7);
  loop
    select c.week_id, c.starts_at, c.ends_at
      into v_week_id, v_starts_at, v_ends_at
      from public.radio_ranking_weekly_contests c
      where c.settled_at is null
      order by c.week_id desc
      limit 1
      for update;

    if not found then
      v_starts_at := clock_timestamp();
      v_ends_at := v_starts_at + interval '7 days';
      insert into public.radio_ranking_weekly_contests (starts_at, ends_at)
      values (v_starts_at, v_ends_at)
      returning week_id into v_week_id;
      insert into public.radio_ranking_weekly_scores (week_id, visitor_id, listening_seconds, updated_at)
      select v_week_id, r.visitor_id, 0, now()
      from public.radio_listener_rankings r
      on conflict (week_id, visitor_id) do nothing;
    end if;

    v_now := clock_timestamp();
    if v_ends_at > v_now then
      return v_week_id;
    end if;

    insert into public.radio_ranking_weekly_prizes (week_id, visitor_id, reward_coins)
    select s.week_id, s.visitor_id, 30000
    from public.radio_ranking_weekly_scores s
    where s.week_id = v_week_id and s.listening_seconds > 0
    order by s.listening_seconds desc, s.updated_at asc, s.visitor_id
    limit 3
    on conflict (week_id, visitor_id) do nothing;

    update public.radio_ranking_weekly_contests
      set settled_at = v_now
      where week_id = v_week_id and settled_at is null;

    insert into public.radio_ranking_weekly_contests (starts_at, ends_at)
    values (v_ends_at, v_ends_at + interval '7 days')
    returning week_id into v_week_id;

    insert into public.radio_ranking_weekly_scores (week_id, visitor_id, listening_seconds, updated_at)
    select v_week_id, r.visitor_id, 0, now()
    from public.radio_listener_rankings r
    on conflict (week_id, visitor_id) do nothing;
  end loop;
end;
$$;

revoke all on function public.ensure_radio_ranking_week() from public, anon, authenticated;
