-- 0027: a "savings only" income (e.g. rent) can feed a savings goal when it is received.
alter table public.income_sources add column if not exists savings_goal_id uuid;
