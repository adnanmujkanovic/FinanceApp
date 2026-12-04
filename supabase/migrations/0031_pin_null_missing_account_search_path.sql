-- 0031: pin the search_path of the trigger function that nulls dangling account references (Supabase linter 0011).
alter function public.null_missing_account() set search_path = public;
