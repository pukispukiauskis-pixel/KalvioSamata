-- ============================================================================
-- Kalvio Sąmata – Supabase duomenų bazės schema (su Row Level Security – RLS)
-- Įklijuokite šį skriptą į Supabase Dashboard -> SQL Editor ir paspauskite Run.
-- ============================================================================

-- 1. Išsaugotos sąmatos / projektai (po vieną eilutę kiekvienam projektui)
create table if not exists public.user_estimates (
  user_id uuid not null references auth.users(id) on delete cascade,
  id text not null,
  payload jsonb not null,
  updated_at timestamptz not null default now(),
  deleted boolean not null default false,
  primary key (user_id, id)
);

-- 2. „Planas vs. Faktas“ duomenys ir aktyvus laikmatis (tik vidiniam naudojimui)
create table if not exists public.user_project_tracking (
  user_id uuid not null references auth.users(id) on delete cascade,
  estimate_id text not null,
  payload jsonb not null,
  updated_at timestamptz not null default now(),
  deleted boolean not null default false,
  primary key (user_id, estimate_id)
);

-- 3. Darbo aplinkos duomenys (metalų katalogas/kainos, nustatymai, atraižos, furnitūros komplektai)
create table if not exists public.user_workspace_state (
  user_id uuid not null references auth.users(id) on delete cascade,
  doc_key text not null,
  payload jsonb not null,
  updated_at timestamptz not null default now(),
  primary key (user_id, doc_key)
);

-- Indeksai greitam sinchronizavimui pagal updated_at
create index if not exists idx_user_estimates_updated_at
  on public.user_estimates (user_id, updated_at desc);

create index if not exists idx_user_project_tracking_updated_at
  on public.user_project_tracking (user_id, updated_at desc);

create index if not exists idx_user_workspace_state_updated_at
  on public.user_workspace_state (user_id, updated_at desc);

-- ============================================================================
-- Row Level Security (RLS): kiekvienas vartotojas mato ir keičia TIK savo duomenis
-- ============================================================================
alter table public.user_estimates enable row level security;
alter table public.user_project_tracking enable row level security;
alter table public.user_workspace_state enable row level security;

drop policy if exists "user_estimates_owner_all" on public.user_estimates;
create policy "user_estimates_owner_all"
  on public.user_estimates
  for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "user_project_tracking_owner_all" on public.user_project_tracking;
create policy "user_project_tracking_owner_all"
  on public.user_project_tracking
  for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "user_workspace_state_owner_all" on public.user_workspace_state;
create policy "user_workspace_state_owner_all"
  on public.user_workspace_state
  for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- ============================================================================
-- Realtime sinchronizacija realiu laiku tarp telefono ir kompiuterio
-- ============================================================================
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'user_estimates'
  ) then
    alter publication supabase_realtime add table public.user_estimates;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'user_project_tracking'
  ) then
    alter publication supabase_realtime add table public.user_project_tracking;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'user_workspace_state'
  ) then
    alter publication supabase_realtime add table public.user_workspace_state;
  end if;
end $$;
