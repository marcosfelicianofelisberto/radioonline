-- Ranking de ouvintes do Groove (Supabase)
-- Como ativar: https://supabase.com/dashboard/project/viseoaiicisucdmzuhlt/sql/new
-- Cole este arquivo inteiro e clique em "Run". Pode rodar mais de uma vez sem problema.

create table if not exists public.radio_listener_rankings (
  visitor_id text primary key,
  nickname text not null default 'Ouvinte Groove',
  listening_seconds bigint not null default 0 check (listening_seconds >= 0),
  updated_at timestamptz not null default now()
);

create index if not exists radio_listener_rankings_time_idx
  on public.radio_listener_rankings (listening_seconds desc, updated_at asc);

alter table public.radio_listener_rankings enable row level security;

-- Ninguém acessa a tabela direto (evita ler o ID de outros ouvintes
-- ou sobrescrever o tempo de outra pessoa). O acesso é só pelas funções abaixo.
drop policy if exists "ranking_public_read" on public.radio_listener_rankings;
drop policy if exists "ranking_public_insert" on public.radio_listener_rankings;
drop policy if exists "ranking_public_update" on public.radio_listener_rankings;
revoke all on table public.radio_listener_rankings from anon, authenticated;

-- Grava o tempo ouvido. O valor nunca diminui (greatest) e o apelido é limpo.
create or replace function public.record_listening(p_visitor_id text, p_nickname text, p_seconds bigint)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_nick text;
begin
  if p_visitor_id is null or char_length(p_visitor_id) < 8 or char_length(p_visitor_id) > 64 then
    return;
  end if;
  if p_seconds is null or p_seconds < 0 then
    return;
  end if;
  v_nick := left(coalesce(nullif(btrim(regexp_replace(coalesce(p_nickname, ''), '[<>[:cntrl:]]', '', 'g')), ''), 'Ouvinte Groove'), 24);
  insert into public.radio_listener_rankings (visitor_id, nickname, listening_seconds, updated_at)
  values (p_visitor_id, v_nick, p_seconds, now())
  on conflict (visitor_id) do update
    set nickname = excluded.nickname,
        listening_seconds = greatest(public.radio_listener_rankings.listening_seconds, excluded.listening_seconds),
        updated_at = now();
end;
$$;

-- Devolve o Top N (padrão 50) e sempre a posição de quem está pedindo (is_me = true).
create or replace function public.get_listener_ranking(p_visitor_id text default null, p_limit int default 50)
returns table (rank_position bigint, nickname text, listening_seconds bigint, is_me boolean)
language sql
stable
security definer
set search_path = public
as $$
  with ranked as (
    select r.visitor_id, r.nickname, r.listening_seconds,
           row_number() over (order by r.listening_seconds desc, r.updated_at asc, r.visitor_id) as rank_position
    from public.radio_listener_rankings r
  )
  select r.rank_position, r.nickname, r.listening_seconds, (r.visitor_id = p_visitor_id) as is_me
  from ranked r
  where r.rank_position <= least(greatest(coalesce(p_limit, 50), 1), 100)
     or (p_visitor_id is not null and r.visitor_id = p_visitor_id)
  order by r.rank_position;
$$;

revoke all on function public.record_listening(text, text, bigint) from public;
revoke all on function public.get_listener_ranking(text, int) from public;
grant execute on function public.record_listening(text, text, bigint) to anon, authenticated;
grant execute on function public.get_listener_ranking(text, int) to anon, authenticated;
