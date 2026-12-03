-- Household members can add and update investments by hand (the statement import still works as before).
create policy investment_positions_write on public.investment_positions
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));
create policy investment_snapshots_write on public.investment_snapshots
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));
