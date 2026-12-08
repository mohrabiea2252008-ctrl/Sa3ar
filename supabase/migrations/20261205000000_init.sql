-- Sa3ar per-user data. Paste into Supabase -> SQL Editor -> Run (or `supabase db push`).
-- Row Level Security: each signed-in user can only read and write their own rows.

create table if not exists public.watchlist (
  user_id    uuid not null references auth.users (id) on delete cascade,
  product_id text not null,
  name       text not null default '',
  price      numeric(12, 2) not null default 0,
  added_at   timestamptz not null default now(),
  primary key (user_id, product_id)
);

create table if not exists public.price_points (
  id         bigint generated always as identity primary key,
  user_id    uuid not null references auth.users (id) on delete cascade,
  product_id text not null,
  egp        numeric(12, 2) not null check (egp >= 0),
  at         timestamptz not null default now()
);
create index if not exists price_points_user_product on public.price_points (user_id, product_id, at);

create table if not exists public.scans (
  id         bigint generated always as identity primary key,
  user_id    uuid not null references auth.users (id) on delete cascade,
  detected   text not null,
  product_id text,
  price      numeric(12, 2),
  created_at timestamptz not null default now()
);
create index if not exists scans_user_time on public.scans (user_id, created_at desc);

alter table public.watchlist    enable row level security;
alter table public.price_points enable row level security;
alter table public.scans        enable row level security;

create policy "own watchlist" on public.watchlist
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own price points" on public.price_points
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own scans" on public.scans
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
