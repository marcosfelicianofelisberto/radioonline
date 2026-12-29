-- Permite que cada dispositivo recupere seu tempo histórico de audição salvo no ranking.
-- A função só retorna o total associado ao visitor_id enviado; não altera o placar semanal.
create or replace function public.get_listener_historical_time(p_visitor_id text)
returns table (listening_seconds bigint)
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_visitor_id is null or char_length(p_visitor_id) < 8 or char_length(p_visitor_id) > 64 then
    return;
  end if;

  return query
  select r.listening_seconds
  from public.radio_listener_rankings r
  where r.visitor_id = p_visitor_id
  limit 1;
end;
$$;

revoke all on function public.get_listener_historical_time(text) from public;
grant execute on function public.get_listener_historical_time(text) to anon, authenticated;
