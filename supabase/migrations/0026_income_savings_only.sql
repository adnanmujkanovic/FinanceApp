-- 0026: an expected income can be marked "savings only" (e.g. rent), so it is not counted as money to spend.
alter table public.income_sources add column if not exists savings_only boolean not null default false;
