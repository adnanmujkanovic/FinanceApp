-- 0030: one table for dated family records: birthdays and gifts, health, car, school notes, trip packing.
create table public.family_records (
  id            uuid primary key default gen_random_uuid(),
  household_id  uuid not null references public.households(id) on delete cascade,
  kind          text not null,
  title         text not null,
  person        text not null default '',
  due_at        timestamptz,
  amount_fening bigint not null default 0,
  note          text not null default '',
  repeat_yearly boolean not null default false,
  done          boolean not null default false,
  deleted       boolean not null default false,
  updated_at    timestamptz not null default now()
);
create index family_records_h on public.family_records (household_id, updated_at);
create trigger family_records_keep_newer before update on public.family_records for each row execute function public.keep_newer();
alter table public.family_records enable row level security;
create policy family_records_all on public.family_records for all to authenticated
  using (household_id in (select public.my_household_ids())) with check (household_id in (select public.my_household_ids()));
