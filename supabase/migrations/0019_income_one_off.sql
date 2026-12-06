-- One-time income (bonus, profit share, gift): kept apart from the regular monthly income the advisor plans with.
alter table public.incomes add column if not exists one_off boolean not null default false;
-- advisor_snapshot() was updated in the same step to report regular_income_km, one_off_income_km and one_off_income_recent.
