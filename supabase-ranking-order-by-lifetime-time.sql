-- Ordena a lista pública pelo tempo total acumulado.
-- listening_seconds continua representando o ciclo semanal para que a apuração dos prêmios permaneça independente.
create or replace function public.get_listener_ranking(p_visitor_id text default null, p_limit integer default 50)
returns table (
  rank_position bigint,
  nickname text,
  listening_seconds bigint,
  lifetime_listening_seconds bigint,
  is_me boolean,
  current_station_slug text
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_week_id bigint;
begin
  v_week_id := public.ensure_radio_ranking_week();
  return query
  with ranked as (
    select s.visitor_id,
           r.nickname,
           s.listening_seconds as weekly_listening_seconds,
           r.listening_seconds as lifetime_listening_seconds,
           r.current_station_slug,
           r.updated_at,
           row_number() over (
             order by coalesce(r.listening_seconds, 0) desc,
                      lower(coalesce(r.nickname, '')) asc,
                      s.visitor_id asc
           ) as rank_position
    from public.radio_ranking_weekly_scores s
    join public.radio_listener_rankings r on r.visitor_id = s.visitor_id
    where s.week_id = v_week_id
  )
  select ranked.rank_position,
         ranked.nickname,
         ranked.weekly_listening_seconds,
         ranked.lifetime_listening_seconds,
         (ranked.visitor_id = p_visitor_id),
         case when ranked.updated_at >= now() - interval '45 seconds'
              then nullif(ranked.current_station_slug, '')
              else null
         end
  from ranked
  where ranked.rank_position <= least(greatest(coalesce(p_limit, 50), 1), 100)
     or (p_visitor_id is not null and ranked.visitor_id = p_visitor_id)
  order by ranked.rank_position;
end;
$$;

revoke all on function public.get_listener_ranking(text, integer) from public;
grant execute on function public.get_listener_ranking(text, integer) to anon, authenticated;
