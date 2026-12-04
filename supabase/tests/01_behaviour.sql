\set ON_ERROR_STOP off
insert into auth.users values ('aaaaaaaa-0000-0000-0000-000000000001'), ('bbbbbbbb-0000-0000-0000-000000000002'), ('cccccccc-0000-0000-0000-000000000003');

-- User A creates the household with a client-chosen member id
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
select 'A creates household' as step, public.create_household('Test household', '11111111-1111-1111-1111-111111111111', 'Alex') is not null as ok;
select 'A second create rejected' as step;
select public.create_household('Again', gen_random_uuid(), 'x');

insert into accounts (id, household_id, name, type) select '22222222-2222-2222-2222-222222222222', household_id, 'Cash', 'cash' from members where user_id = auth.uid();
insert into categories (id, household_id, name, grp) select '33333333-3333-3333-3333-333333333333', household_id, 'Eating out/coffee', 'Wants' from members where user_id = auth.uid();
insert into expenses (id, household_id, occurred_at, item, amount_fening, category_id, account_id, member_id, updated_at)
  select '6f1c2b9e-0d3a-4a4e-9b1e-2f5f3c7d8a10', household_id, '2026-12-02T08:02:11Z', 'Coffee', 1500,
         '33333333-3333-3333-3333-333333333333', '22222222-2222-2222-2222-222222222222', '11111111-1111-1111-1111-111111111111',
         '2026-12-02T08:02:11Z' from members where user_id = auth.uid();
select 'A sees own expenses' as step, count(*) from expenses;

-- CSV view format
select * from expenses_csv;

-- Outsider C sees nothing and cannot write into A's household
reset role; set role authenticated; set request.jwt.claim.sub = 'cccccccc-0000-0000-0000-000000000003';
select 'C sees expenses (expect 0)' as step, count(*) from expenses;
select 'C sees households (expect 0)' as step, count(*) from households;
select 'C insert into A household (expect error)' as step;
insert into expenses (household_id, occurred_at, amount_fening) select id, now(), 1 from households;  -- no rows visible, so inserts nothing
insert into expenses (household_id, occurred_at, amount_fening) values ((select household_id from public.members limit 1), now(), 1);

-- A reads invite code, B joins
reset role; set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
select 'invite code visible to A' as step, length(invite_code) as len from households;
create temp table code as select invite_code from households;
grant select on code to authenticated;

reset role; set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-0000-0000-000000000002';
select 'B bad code rejected' as step;
select public.join_household('nope', gen_random_uuid(), 'Partner');
select 'B joins' as step, public.join_household((select invite_code from code), '44444444-4444-4444-4444-444444444444', 'Partner') is not null as ok;
select 'B sees A expenses' as step, count(*) from expenses;
select 'B sees both members' as step, count(*) from members;

-- keep_newer: older upsert ignored, newer applied
insert into expenses (id, household_id, occurred_at, item, amount_fening, updated_at)
  select '6f1c2b9e-0d3a-4a4e-9b1e-2f5f3c7d8a10', household_id, '2026-12-02T08:02:11Z', 'OLDER EDIT', 999, '2026-12-01T00:00:00Z' from members where user_id = auth.uid()
  on conflict (id) do update set item = excluded.item, amount_fening = excluded.amount_fening, updated_at = excluded.updated_at;
select 'after older upsert (expect Coffee/1500)' as step, item, amount_fening from expenses where id = '6f1c2b9e-0d3a-4a4e-9b1e-2f5f3c7d8a10';
insert into expenses (id, household_id, occurred_at, item, amount_fening, updated_at)
  select '6f1c2b9e-0d3a-4a4e-9b1e-2f5f3c7d8a10', household_id, '2026-12-02T08:02:11Z', 'NEWER EDIT', 2000, '2026-12-03T00:00:00Z' from members where user_id = auth.uid()
  on conflict (id) do update set item = excluded.item, amount_fening = excluded.amount_fening, updated_at = excluded.updated_at;
select 'after newer upsert (expect NEWER EDIT/2000)' as step, item, amount_fening from expenses where id = '6f1c2b9e-0d3a-4a4e-9b1e-2f5f3c7d8a10';

-- planned payments + memory + rotate
insert into planned_payments (household_id, name, amount_fening, day_of_month) select household_id, 'Rent', 50000, 1 from members where user_id = auth.uid();
select 'planned payments visible to partner' as step, count(*) from planned_payments;
select 'rotate code' as step, length(public.rotate_invite_code()) as len;
reset role;
select 'anon cannot call my_household_ids' as step, has_function_privilege('anon', 'public.my_household_ids()', 'execute') as anon_can;
