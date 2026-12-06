-- A phone may still hold rows pointing at an account that was deleted on the server. Instead of rejecting the whole
-- sync with a foreign key error, drop the dangling reference (the row is kept, just without an account).
create or replace function public.null_missing_account()
returns trigger language plpgsql as $$
begin
  if new.account_id is not null
     and not exists (select 1 from public.accounts a where a.id = new.account_id) then
    new.account_id := null;
  end if;
  return new;
end $$;

create trigger expenses_null_missing_account before insert or update on public.expenses
  for each row execute function public.null_missing_account();
create trigger incomes_null_missing_account before insert or update on public.incomes
  for each row execute function public.null_missing_account();
create trigger planned_payments_null_missing_account before insert or update on public.planned_payments
  for each row execute function public.null_missing_account();
create trigger income_sources_null_missing_account before insert or update on public.income_sources
  for each row execute function public.null_missing_account();
create trigger loans_null_missing_account before insert or update on public.loans
  for each row execute function public.null_missing_account();
