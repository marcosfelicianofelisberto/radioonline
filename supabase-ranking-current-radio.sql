-- Presença da rádio atual no ranking do Groove.
-- Compatível com a tabela e funções da migração supabase-ranking.sql.

alter table public.radio_listener_rankings
  add column if not exists current_station_slug text;

comment on column public.radio_listener_rankings.current_station_slug is
  'Slug público da estação ativa mais recente; o RPC do ranking só o expõe por 45 segundos.';

-- Novo overload usado pelo app atual; o RPC original de três argumentos
-- permanece disponível para compatibilidade com clientes antigos.
create or replace function public.record_listening(
  p_visitor_id text,
  p_nickname text,
  p_seconds bigint,
  p_station_slug text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_nick text;
  v_station_slug text;
begin
  if p_visitor_id is null or char_length(p_visitor_id) < 8 or char_length(p_visitor_id) > 64 then
    return;
  end if;
  if p_seconds is null or p_seconds < 0 then
    return;
  end if;

  v_nick := left(coalesce(nullif(btrim(regexp_replace(coalesce(p_nickname, ''), '[<>[:cntrl:]]', '', 'g')), ''), 'Ouvinte Groove'), 24);
  v_station_slug := nullif(btrim(coalesce(p_station_slug, '')), '');
  if char_length(v_station_slug) > 120 then
    v_station_slug := null;
  end if;

  insert into public.radio_listener_rankings (visitor_id, nickname, listening_seconds, current_station_slug, updated_at)
  values (p_visitor_id, v_nick, p_seconds, v_station_slug, now())
  on conflict (visitor_id) do update
    set nickname = excluded.nickname,
        listening_seconds = greatest(public.radio_listener_rankings.listening_seconds, excluded.listening_seconds),
        current_station_slug = excluded.current_station_slug,
        updated_at = now();
end;
$$;

revoke all on function public.record_listening(text, text, bigint, text) from public;
grant execute on function public.record_listening(text, text, bigint, text) to anon, authenticated;

-- O slug da estação só é publicado se a presença foi atualizada nos últimos
-- 45 segundos. O identificador privado do visitante nunca sai desta função.
drop function if exists public.get_listener_ranking(text, integer);
create function public.get_listener_ranking(p_visitor_id text default null, p_limit integer default 50)
returns table (rank_position bigint, nickname text, listening_seconds bigint, is_me boolean, current_station_slug text)
language sql
stable
security definer
set search_path = public
as $$
  with ranked as (
    select r.visitor_id,
           r.nickname,
           r.listening_seconds,
           r.current_station_slug,
           r.updated_at,
           row_number() over (order by r.listening_seconds desc, r.updated_at asc, r.visitor_id) as rank_position
    from public.radio_listener_rankings r
  )
  select r.rank_position,
         r.nickname,
         r.listening_seconds,
         (r.visitor_id = p_visitor_id) as is_me,
         case when r.updated_at >= now() - interval '45 seconds' then nullif(r.current_station_slug, '') else null end as current_station_slug
  from ranked r
  where r.rank_position <= least(greatest(coalesce(p_limit, 50), 1), 100)
     or (p_visitor_id is not null and r.visitor_id = p_visitor_id)
  order by r.rank_position;
$$;

revoke all on function public.get_listener_ranking(text, integer) from public;
grant execute on function public.get_listener_ranking(text, integer) to anon, authenticated;
