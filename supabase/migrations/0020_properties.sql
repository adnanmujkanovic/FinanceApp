-- Homes and apartments the household owns: size and price per m2 give an estimated value for the Home balance.
create table public.properties (
  id             uuid primary key default gen_random_uuid(),
  household_id   uuid not null references public.households(id) on delete cascade,
  name           text not null,
  area_m2        double precision not null default 0,
  price_per_m2   bigint not null default 0,            -- whole currency units (KM or EUR), not cents
  currency       text not null default 'BAM',          -- BAM | EUR
  status         text not null default 'home',         -- home | rented | empty
  deleted        boolean not null default false,
  updated_at     timestamptz not null default now()
);
create index properties_h on public.properties (household_id, updated_at);
create trigger properties_keep_newer before update on public.properties for each row execute function public.keep_newer();
alter table public.properties enable row level security;
create policy properties_all on public.properties for all to authenticated
  using (household_id in (select public.my_household_ids())) with check (household_id in (select public.my_household_ids()));
