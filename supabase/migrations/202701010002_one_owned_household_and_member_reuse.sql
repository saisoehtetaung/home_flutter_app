-- One owned household per user, and allow restoring a previously removed member.

do $$
begin
  if exists (
    select owner_id
    from public.households
    where deleted_at is null
    group by owner_id
    having count(*) > 1
  ) then
    raise exception 'Cannot enforce one owned household per user: duplicate owner_id rows exist.';
  end if;
end;
$$;

create unique index if not exists households_one_owner_idx
  on public.households (owner_id)
  where deleted_at is null;

alter table public.household_members
  drop constraint if exists household_members_household_id_user_id_key;

create unique index if not exists household_members_active_user_idx
  on public.household_members (household_id, user_id)
  where deleted_at is null;
