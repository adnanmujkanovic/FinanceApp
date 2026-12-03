-- 0010: investments (Revolut brokerage and robo-advisor) and "internal" statement lines.
--
-- * public.investment_positions / investment_snapshots hold what the family owns and what the portfolio was worth at the
--   statement date. Amounts are euro cents (the BAM is fixed to the euro at 1.95583, so BAM is exact).
--   There is no live price feed: value is the figure printed on the statement, positions show units and what they cost.
-- * public.import_investments() replaces a platform's positions with the ones from the newest statement.
-- * public.import_bank_statement() now skips lines of kind 'internal' (top-ups, exchanges, transfers to investments):
--   they are stored as 'ignored', never as expenses or income.
-- Admin-only, like the other import functions.

create table public.investment_positions (
  id             uuid primary key default gen_random_uuid(),
  household_id   uuid not null references public.households(id) on delete cascade,
  platform       text not null,
  symbol         text not null,
  isin           text not null,
  name           text not null default '',
  units          numeric(24, 8) not null,
  cost_eur_cents bigint not null,
  as_of          date not null,
  updated_at     timestamptz not null default now(),
  unique (household_id, platform, isin)
);

create table public.investment_snapshots (
  id                     uuid primary key default gen_random_uuid(),
  household_id           uuid not null references public.households(id) on delete cascade,
  platform               text not null,
  label                  text not null,
  as_of                  date not null,
  value_eur_cents        bigint,
  realized_pnl_eur_cents bigint,
  dividends_eur_cents    bigint,
  updated_at             timestamptz not null default now(),
  unique (household_id, platform, label, as_of)
);

alter table public.investment_positions enable row level security;
alter table public.investment_snapshots enable row level security;
create policy investment_positions_read on public.investment_positions
  for select to authenticated using (household_id in (select public.my_household_ids()));
create policy investment_snapshots_read on public.investment_snapshots
  for select to authenticated using (household_id in (select public.my_household_ids()));

create function public.import_investments(p_household uuid, p_payload jsonb) returns jsonb
language plpgsql set search_path = public as $$
declare
  v_platform text := lower(coalesce(p_payload ->> 'platform', ''));
  v_as_of date := (p_payload ->> 'as_of')::date;
  p jsonb; s jsonb;
  n_pos int := 0; n_snap int := 0;
begin
  if v_platform = '' or v_as_of is null then raise exception 'payload needs platform and as_of'; end if;

  -- The newest statement is the whole picture for this platform.
  delete from investment_positions where household_id = p_household and platform = v_platform;
  for p in select * from jsonb_array_elements(coalesce(p_payload -> 'positions', '[]'::jsonb)) loop
    insert into investment_positions (household_id, platform, symbol, isin, name, units, cost_eur_cents, as_of)
    values (p_household, v_platform, p ->> 'symbol', p ->> 'isin', coalesce(p ->> 'name', ''),
            (p ->> 'units')::numeric, (p ->> 'cost_eur_cents')::bigint, v_as_of)
    on conflict (household_id, platform, isin) do update
      set units = excluded.units, cost_eur_cents = excluded.cost_eur_cents, name = excluded.name,
          symbol = excluded.symbol, as_of = excluded.as_of, updated_at = now();
    n_pos := n_pos + 1;
  end loop;

  for s in select * from jsonb_array_elements(coalesce(p_payload -> 'snapshots', '[]'::jsonb)) loop
    insert into investment_snapshots (household_id, platform, label, as_of, value_eur_cents, realized_pnl_eur_cents, dividends_eur_cents)
    values (p_household, v_platform, s ->> 'label', v_as_of, (s ->> 'value_eur_cents')::bigint,
            (s ->> 'realized_pnl_eur_cents')::bigint, (s ->> 'dividends_eur_cents')::bigint)
    on conflict (household_id, platform, label, as_of) do update
      set value_eur_cents = excluded.value_eur_cents, realized_pnl_eur_cents = excluded.realized_pnl_eur_cents,
          dividends_eur_cents = excluded.dividends_eur_cents, updated_at = now();
    n_snap := n_snap + 1;
  end loop;

  return jsonb_build_object('positions', n_pos, 'snapshots', n_snap, 'as_of', v_as_of);
end;
$$;
revoke all on function public.import_investments(uuid, jsonb) from public, anon, authenticated;

-- import_bank_statement replaced: lines of kind 'internal' are recorded as ignored.
create or replace function public.import_bank_statement(
  p_household uuid,
  p_statement jsonb,
  p_review_threshold_fening bigint default 200000,   -- 2,000 KM: bigger lines wait for a human
  p_fix_balance boolean default false                -- true: move the account's opening balance so the app agrees with the bank
) returns jsonb
language plpgsql set search_path = public as $$
declare
  v_bank text := lower(p_statement ->> 'bank');
  v_account uuid;
  v_stmt uuid;
  v_end date := (p_statement ->> 'period_end')::date;
  v_closing bigint := (p_statement ->> 'closing_fening')::bigint;
  ln jsonb;
  v_hash text; v_amount bigint; v_date date; v_kind text; v_merchant text; v_desc text; v_bal bigint;
  v_id uuid; v_status text; v_cat uuid;
  n_matched int := 0; n_exp int := 0; n_inc int := 0; n_review int := 0; n_dup int := 0;
  v_expected bigint; v_held bigint; v_diff bigint;
  v_review jsonb := '[]'::jsonb;
  v_line uuid;
begin
  select id into v_account from accounts
   where household_id = p_household and name ilike '%' || v_bank || '%'
   order by sort_order limit 1;
  if v_account is null then
    raise exception 'no account whose name contains "%": rename one in the app or add it', v_bank;
  end if;

  insert into bank_statements (household_id, account_id, bank, source_ref, period_start, period_end, opening_fening, closing_fening)
  values (p_household, v_account, v_bank, p_statement ->> 'source_ref', (p_statement ->> 'period_start')::date, v_end,
          (p_statement ->> 'opening_fening')::bigint, v_closing)
  on conflict (household_id, source_ref) do update set closing_fening = excluded.closing_fening
  returning id into v_stmt;

  for ln in select * from jsonb_array_elements(p_statement -> 'lines') loop
    v_date     := (ln ->> 'booked_on')::date;
    v_amount   := (ln ->> 'amount_fening')::bigint;
    v_kind     := coalesce(ln ->> 'kind', 'other');
    v_merchant := coalesce(ln ->> 'merchant', '');
    v_desc     := coalesce(ln ->> 'description', '');
    v_bal      := (ln ->> 'balance_after_fening')::bigint;
    v_hash     := md5((p_statement ->> 'account_ref') || '|' || v_date || '|' || v_amount || '|' || v_bal || '|' || v_desc);

    if exists (select 1 from bank_lines where household_id = p_household and line_hash = v_hash) then
      n_dup := n_dup + 1;
      continue;
    end if;

    v_id := null; v_status := null;

    -- Money moving between the family's own accounts (card top-ups, currency exchange, transfers to an investment
    -- account) is neither spending nor income: keep the line for the record, create nothing.
    if v_kind = 'internal' then
      insert into bank_lines (household_id, statement_id, line_hash, booked_on, amount_fening, description, merchant, kind, balance_after_fening, status)
      values (p_household, v_stmt, v_hash, v_date, v_amount, v_desc, v_merchant, v_kind, v_bal, 'ignored');
      continue;
    end if;

    if v_kind = 'transfer' or abs(v_amount) >= p_review_threshold_fening then
      -- A payment order approved by email ("Payment order N") is the same money leaving: link instead of holding.
      if v_amount < 0 then
        select e.id into v_id from expenses e
         where e.household_id = p_household and not e.deleted and 'order' = any(e.labels)
           and e.amount_fening = -v_amount
           and (e.account_id = v_account or e.account_id is null)
           and (e.occurred_at at time zone 'Europe/Sarajevo')::date between v_date - 5 and v_date + 5
           and not exists (select 1 from bank_lines b where b.expense_id = e.id)
         order by abs((e.occurred_at at time zone 'Europe/Sarajevo')::date - v_date), e.occurred_at
         limit 1;
        if v_id is not null then
          n_matched := n_matched + 1;
          update expenses
             set account_id = coalesce(account_id, v_account),
                 item = case when item like 'Payment order %' and nullif(v_merchant, '') is not null then left(v_merchant, 40) else item end,
                 updated_at = now()
           where id = v_id;
          insert into bank_lines (household_id, statement_id, line_hash, booked_on, amount_fening, description, merchant, kind, balance_after_fening, status, expense_id)
          values (p_household, v_stmt, v_hash, v_date, v_amount, v_desc, v_merchant, v_kind, v_bal, 'matched', v_id);
          continue;
        end if;
      end if;
      v_status := 'review';
    elsif v_amount < 0 then
      select e.id into v_id from expenses e
       where e.household_id = p_household and not e.deleted
         and e.amount_fening = -v_amount
         and (e.account_id = v_account or e.account_id is null)
         and (e.occurred_at at time zone 'Europe/Sarajevo')::date between v_date - 3 and v_date + 3
         and not exists (select 1 from bank_lines b where b.expense_id = e.id)
       order by abs((e.occurred_at at time zone 'Europe/Sarajevo')::date - v_date), e.occurred_at
       limit 1;
      if v_id is not null then
        v_status := 'matched';
        n_matched := n_matched + 1;
        -- the bank says which account paid; fill it in if the entry was logged without one
        update expenses set account_id = v_account, updated_at = now() where id = v_id and account_id is null;
      else
        v_cat := null;
        if v_kind = 'fee' then
          select id into v_cat from categories where household_id = p_household and name = 'Fees and interest' and not archived;
        end if;
        insert into expenses (household_id, occurred_at, item, amount_fening, account_id, labels, category_id, category_source, updated_at)
        values (p_household, (v_date::timestamp + time '12:00') at time zone 'Europe/Sarajevo',
                coalesce(nullif(v_merchant, ''), left(v_desc, 40)), -v_amount, v_account, array['bank'],
                v_cat, case when v_cat is null then 'none' else 'rule' end, now())
        returning id into v_id;
        v_status := 'imported';
        n_exp := n_exp + 1;
      end if;
      insert into bank_lines (household_id, statement_id, line_hash, booked_on, amount_fening, description, merchant, kind, balance_after_fening, status, expense_id)
      values (p_household, v_stmt, v_hash, v_date, v_amount, v_desc, v_merchant, v_kind, v_bal, v_status, v_id);
      continue;
    else
      select i.id into v_id from incomes i
       where i.household_id = p_household and not i.deleted
         and i.amount_fening = v_amount
         and (i.account_id = v_account or i.account_id is null)
         and (i.received_at at time zone 'Europe/Sarajevo')::date between v_date - 3 and v_date + 3
         and not exists (select 1 from bank_lines b where b.income_id = i.id)
       order by abs((i.received_at at time zone 'Europe/Sarajevo')::date - v_date), i.received_at
       limit 1;
      if v_id is not null then
        v_status := 'matched';
        n_matched := n_matched + 1;
        update incomes set account_id = v_account, updated_at = now() where id = v_id and account_id is null;
      else
        insert into incomes (household_id, received_at, source, amount_fening, account_id, updated_at)
        values (p_household, (v_date::timestamp + time '12:00') at time zone 'Europe/Sarajevo',
                coalesce(nullif(v_merchant, ''), 'Bank deposit'), v_amount, v_account, now())
        returning id into v_id;
        v_status := 'imported';
        n_inc := n_inc + 1;
      end if;
      insert into bank_lines (household_id, statement_id, line_hash, booked_on, amount_fening, description, merchant, kind, balance_after_fening, status, income_id)
      values (p_household, v_stmt, v_hash, v_date, v_amount, v_desc, v_merchant, v_kind, v_bal, v_status, v_id);
      continue;
    end if;

    -- held for review (transfer-like or very large)
    insert into bank_lines (household_id, statement_id, line_hash, booked_on, amount_fening, description, merchant, kind, balance_after_fening, status)
    values (p_household, v_stmt, v_hash, v_date, v_amount, v_desc, v_merchant, v_kind, v_bal, 'review')
    returning id into v_line;
    n_review := n_review + 1;
    v_review := v_review || jsonb_build_object('line_id', v_line, 'date', v_date, 'amount_fening', v_amount, 'description', left(v_desc, 80));
  end loop;

  -- Does the app agree with the bank at the end of the statement? Lines held for review are not in the app yet,
  -- so they are added to what the app is expected to show.
  select a.opening_balance_fening
         + coalesce((select sum(i.amount_fening) from incomes i
                      where i.account_id = v_account and not i.deleted
                        and (i.received_at at time zone 'Europe/Sarajevo')::date <= v_end), 0)
         - coalesce((select sum(e.amount_fening) from expenses e
                      where e.account_id = v_account and not e.deleted
                        and (e.occurred_at at time zone 'Europe/Sarajevo')::date <= v_end), 0)
    into v_expected from accounts a where a.id = v_account;

  select coalesce(sum(b.amount_fening), 0) into v_held
    from bank_lines b join bank_statements s on s.id = b.statement_id
   where s.account_id = v_account and b.status = 'review' and b.booked_on <= v_end;

  v_diff := v_closing - (v_expected + v_held);

  if p_fix_balance and v_diff <> 0 then
    update accounts set opening_balance_fening = opening_balance_fening + v_diff, updated_at = now() where id = v_account;
  end if;

  return jsonb_build_object(
    'statement_id', v_stmt, 'account_id', v_account,
    'matched', n_matched, 'imported_expenses', n_exp, 'imported_incomes', n_inc,
    'held_for_review', n_review, 'already_imported', n_dup,
    'app_balance_fening', v_expected + v_held, 'bank_closing_fening', v_closing,
    'difference_fening', v_diff, 'balance_fixed', (p_fix_balance and v_diff <> 0),
    'review', v_review
  );
end;
$$;

revoke all on function public.import_bank_statement(uuid, jsonb, bigint, boolean) from public, anon, authenticated;
