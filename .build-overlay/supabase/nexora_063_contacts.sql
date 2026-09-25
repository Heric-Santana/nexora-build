-- Nexora 0.6.3 - agenda privada e correção de conversas diretas

begin;

create table if not exists public.contacts (
  owner_id uuid not null references auth.users(id) on delete cascade,
  contact_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (owner_id, contact_id),
  constraint contacts_not_self check (owner_id <> contact_id)
);

create index if not exists contacts_owner_created_idx
  on public.contacts (owner_id, created_at desc);

alter table public.contacts enable row level security;

drop policy if exists contacts_select_own on public.contacts;
create policy contacts_select_own on public.contacts
  for select to authenticated
  using (owner_id = (select auth.uid()));

drop policy if exists contacts_insert_own on public.contacts;
create policy contacts_insert_own on public.contacts
  for insert to authenticated
  with check (
    owner_id = (select auth.uid())
    and contact_id <> (select auth.uid())
    and exists (
      select 1 from public.profiles p
      where p.id = contact_id and p.status = 'active'
    )
  );

drop policy if exists contacts_delete_own on public.contacts;
create policy contacts_delete_own on public.contacts
  for delete to authenticated
  using (owner_id = (select auth.uid()));

drop policy if exists contacts_update_own on public.contacts;
create policy contacts_update_own on public.contacts
  for update to authenticated
  using (owner_id = (select auth.uid()))
  with check (
    owner_id = (select auth.uid())
    and contact_id <> (select auth.uid())
  );

revoke all on table public.contacts from public, anon, authenticated;
grant select, insert, update, delete on table public.contacts to authenticated;

create or replace function private.can_add_direct_member(
  target_conversation_id uuid,
  target_user_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.conversations c
    where c.id = target_conversation_id
      and c.kind = 'direct'
      and c.created_by = (select auth.uid())
      and target_user_id in (c.direct_user_a, c.direct_user_b)
  );
$$;

revoke all on function private.can_add_direct_member(uuid, uuid)
  from public, anon, authenticated;
grant execute on function private.can_add_direct_member(uuid, uuid)
  to authenticated;

drop policy if exists members_insert_direct_pair
  on public.conversation_members;
create policy members_insert_direct_pair
  on public.conversation_members
  for insert to authenticated
  with check (
    (select private.is_active_user())
    and private.can_add_direct_member(conversation_id, user_id)
  );

create or replace function public.get_my_contacts()
returns table (
  id uuid,
  full_name text,
  username text,
  avatar_url text,
  status text
)
language sql
stable
security invoker
set search_path = ''
as $$
  select p.id, p.full_name, p.username, p.avatar_url, p.status
  from public.contacts c
  join public.profiles p on p.id = c.contact_id
  where c.owner_id = (select auth.uid())
    and p.status = 'active'
  order by coalesce(p.full_name, p.username, '') asc;
$$;

revoke all on function public.get_my_contacts() from public, anon;
grant execute on function public.get_my_contacts() to authenticated;

grant update (full_name, username, about, avatar_url, show_last_seen,
  last_seen_at, updated_at)
  on table public.profiles to authenticated;

commit;
