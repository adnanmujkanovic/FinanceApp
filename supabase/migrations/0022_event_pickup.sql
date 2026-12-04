-- Who brings the kids home after an activity.
alter table public.family_events add column if not exists pickup_member_id uuid;
