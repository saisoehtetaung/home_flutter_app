-- Allow household owners to manage members even before the first
-- household_members row exists (fixes first-member upsert/insert under RLS).
create or replace function public.is_household_owner(target_household_id uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1
    from public.households h
    where h.id = target_household_id
      and h.owner_id = auth.uid()
      and h.deleted_at is null
  )
  or exists (
    select 1
    from public.household_members hm
    where hm.household_id = target_household_id
      and hm.user_id = auth.uid()
      and hm.role = 'owner'
      and hm.deleted_at is null
  );
$$;
