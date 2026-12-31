-- TEMPORARY FOR TESTING ONLY: allow signed-in users without two-step verification (aal2).
-- Revert before real customers or accountants use the app by adding a new migration that restores:
-- select auth.uid() is not null and coalesce(auth.jwt() ->> 'aal', '') = 'aal2'.
create or replace function private.has_two_step() returns boolean
language sql stable set search_path = '' as $$ select auth.uid() is not null $$;
