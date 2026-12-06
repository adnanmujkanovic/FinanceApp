-- Current value of each holding (from the latest statement or app screenshot), so the app can show how the portfolio is spread.
alter table public.investment_positions add column if not exists value_eur_cents bigint;
