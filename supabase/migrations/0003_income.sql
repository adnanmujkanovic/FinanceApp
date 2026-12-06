-- 0003: income (salary and other money in). Soft-deleted like expenses so sync never loses history.

create table public.incomes (
  id            uuid primary key default gen_random_uuid(),
  household_id  uuid not null references public.households(id) on delete cascade,
  received_at   timestamptz not null,
  source        text not null default 'Salary',
  amount_fening bigint not null,
  account_id    uuid references public.accounts(id) on delete set null,
  member_id     uuid references public.members(id) on delete set null,
  note          text not null default '',
  deleted       boolean not null default false,
  updated_at    timestamptz not null default now()
);
create index incomes_household_date_idx on public.incomes (household_id, received_at desc);
create index incomes_updated_idx on public.incomes (household_id, updated_at);

alter table public.incomes enable row level security;
create policy incomes_all on public.incomes
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));

create trigger incomes_keep_newer before update on public.incomes
  for each row execute function public.keep_newer();
