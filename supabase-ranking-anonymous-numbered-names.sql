-- Nomes numerados e estáveis para ouvintes sem apelido no ranking.
-- A sequência conta apenas perfis que usam o nome automático.

create sequence if not exists public.radio_listener_anonymous_number_seq;

alter table public.radio_listener_rankings
  add column if not exists anonymous_number bigint;

-- Atualiza registros anônimos já existentes para o novo formato.
update public.radio_listener_rankings
set anonymous_number = nextval('public.radio_listener_anonymous_number_seq'::regclass)
where anonymous_number is null
  and lower(btrim(nickname)) in ('ouvinte groove', 'ouvinte');

select setval(
  'public.radio_listener_anonymous_number_seq'::regclass,
  (select coalesce(max(anonymous_number), 0) + 1 from public.radio_listener_rankings),
  false
);

update public.radio_listener_rankings
set nickname = 'Usuário ' || anonymous_number::text
where lower(btrim(nickname)) in ('ouvinte groove', 'ouvinte')
  and anonymous_number is not null;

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
  v_anonymous_number bigint;
  v_display_nick text;
begin
  if p_visitor_id is null or char_length(p_visitor_id) < 8 or char_length(p_visitor_id) > 64 then
    return;
  end if;
  if p_seconds is null or p_seconds < 0 then
    return;
  end if;

  v_nick := nullif(btrim(regexp_replace(coalesce(p_nickname, ''), '[<>[:cntrl:]]', '', 'g')), '');
  if lower(coalesce(v_nick, '')) in ('ouvinte groove', 'ouvinte') then
    v_nick := null;
  end if;
  if v_nick is not null then
    v_nick := left(v_nick, 24);
  end if;

  v_station_slug := nullif(btrim(coalesce(p_station_slug, '')), '');
  if char_length(v_station_slug) > 120 then
    v_station_slug := null;
  end if;

  select r.anonymous_number into v_anonymous_number
  from public.radio_listener_rankings r
  where r.visitor_id = p_visitor_id;

  if v_nick is null and v_anonymous_number is null then
    v_anonymous_number := nextval('public.radio_listener_anonymous_number_seq'::regclass);
  end if;
  v_display_nick := coalesce(v_nick, 'Usuário ' || v_anonymous_number::text);

  insert into public.radio_listener_rankings
    (visitor_id, nickname, listening_seconds, current_station_slug, anonymous_number, updated_at)
  values
    (p_visitor_id, v_display_nick, p_seconds, v_station_slug, case when v_nick is null then v_anonymous_number else null end, now())
  on conflict (visitor_id) do update
    set nickname = case
          when v_nick is null then 'Usuário ' || coalesce(public.radio_listener_rankings.anonymous_number, excluded.anonymous_number)::text
          else v_nick
        end,
        listening_seconds = greatest(public.radio_listener_rankings.listening_seconds, excluded.listening_seconds),
        current_station_slug = excluded.current_station_slug,
        anonymous_number = coalesce(public.radio_listener_rankings.anonymous_number, excluded.anonymous_number),
        updated_at = now();
end;
$$;

-- Compatibilidade para versões antigas do site que ainda chamam o RPC de 3 argumentos.
create or replace function public.record_listening(
  p_visitor_id text,
  p_nickname text,
  p_seconds bigint
)
returns void
language sql
security definer
set search_path = public
as $$
  select public.record_listening(p_visitor_id, p_nickname, p_seconds, null);
$$;

revoke all on function public.record_listening(text, text, bigint, text) from public;
revoke all on function public.record_listening(text, text, bigint) from public;
grant execute on function public.record_listening(text, text, bigint, text) to anon, authenticated;
grant execute on function public.record_listening(text, text, bigint) to anon, authenticated;
