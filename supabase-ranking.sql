-- Ranking de ouvintes do Groove
-- Execute no SQL Editor do projeto Supabase antes de publicar/usar o ranking.

create table if not exists public.radio_listener_rankings (
  visitor_id text primary key,
  nickname text not null default 'Ouvinte Groove',
  listening_seconds bigint not null default 0 check (listening_seconds >= 0),
  updated_at timestamptz not null default now()
);

alter table public.radio_listener_rankings enable row level security;

drop policy if exists "ranking_public_read" on public.radio_listener_rankings;
create policy "ranking_public_read"
on public.radio_listener_rankings
for select
to anon, authenticated
using (true);

drop policy if exists "ranking_public_insert" on public.radio_listener_rankings;
create policy "ranking_public_insert"
on public.radio_listener_rankings
for insert
to anon, authenticated
with check (true);

drop policy if exists "ranking_public_update" on public.radio_listener_rankings;
create policy "ranking_public_update"
on public.radio_listener_rankings
for update
to anon, authenticated
using (true)
with check (true);

create index if not exists radio_listener_rankings_time_idx
  on public.radio_listener_rankings (listening_seconds desc);
