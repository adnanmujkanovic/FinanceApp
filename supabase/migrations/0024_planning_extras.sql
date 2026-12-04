-- 0024: yearly and quarterly bills, card interest rate, property returns, expected one-off money, net-worth history.

alter table public.planned_payments
  add column if not exists every_months int not null default 1 check (every_months between 1 and 12),
  add column if not exists anchor_month int not null default 1 check (anchor_month between 1 and 12);

alter table public.accounts add column if not exists apr_percent double precision not null default 0;

alter table public.properties
  add column if not exists monthly_rent_fening bigint not null default 0,
  add column if not exists yearly_costs_fening bigint not null default 0;

-- Money we expect but do not have yet (a profit share, a bonus, a tax refund).
create table public.expectations (
  id            uuid primary key default gen_random_uuid(),
  household_id  uuid not null references public.households(id) on delete cascade,
  title         text not null,
  amount_fening bigint not null default 0,
  expected_at   timestamptz,
  received      boolean not null default false,
  deleted       boolean not null default false,
  updated_at    timestamptz not null default now()
);
create index expectations_h on public.expectations (household_id, updated_at);
create trigger expectations_keep_newer before update on public.expectations for each row execute function public.keep_newer();
alter table public.expectations enable row level security;
create policy expectations_all on public.expectations for all to authenticated
  using (household_id in (select public.my_household_ids())) with check (household_id in (select public.my_household_ids()));

-- One row per day the Home balance was opened; the app draws the trend from these.
create table public.networth_snapshots (
  household_id    uuid not null references public.households(id) on delete cascade,
  as_of           date not null,
  total_fening    bigint not null,
  property_fening bigint not null default 0,
  cash_fening     bigint not null default 0,
  debt_fening     bigint not null default 0,
  updated_at      timestamptz not null default now(),
  primary key (household_id, as_of)
);
alter table public.networth_snapshots enable row level security;
create policy networth_snapshots_all on public.networth_snapshots for all to authenticated
  using (household_id in (select public.my_household_ids())) with check (household_id in (select public.my_household_ids()));
