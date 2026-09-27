alter table public.conversations
  add column if not exists description text;

alter table public.conversations
  drop constraint if exists conversations_description_length;

alter table public.conversations
  add constraint conversations_description_length
  check (description is null or char_length(btrim(description)) between 1 and 500);

alter table public.calls
  alter column callee_id drop not null;

alter table public.calls
  drop constraint if exists calls_distinct_users;

alter table public.calls
  add constraint calls_distinct_users
  check (callee_id is null or caller_id <> callee_id);

create table if not exists public.call_participants (
  call_id uuid not null references public.calls(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'ringing'
    check (status in ('ringing', 'active', 'declined', 'left', 'ended')),
  created_at timestamptz not null default now(),
  answered_at timestamptz,
  ended_at timestamptz,
  primary key (call_id, user_id)
);

create index if not exists call_participants_user_status_idx
  on public.call_participants(user_id, status, created_at desc);

alter table public.call_participants enable row level security;

insert into public.call_participants(call_id, user_id, status, answered_at, ended_at)
select
  id,
  callee_id,
  case status
    when 'ringing' then 'ringing'
    when 'active' then 'active'
    when 'declined' then 'declined'
    else 'ended'
  end,
  answered_at,
  ended_at
from public.calls
where callee_id is not null
on conflict (call_id, user_id) do nothing;

create or replace function private.is_group_admin(target_conversation_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.conversation_members member
    join public.conversations conversation
      on conversation.id = member.conversation_id
    where member.conversation_id = target_conversation_id
      and member.user_id = (select auth.uid())
      and member.role in ('owner', 'admin')
      and conversation.kind = 'group'
  );
$$;

create or replace function private.is_call_participant(target_call_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.call_participants participant
    where participant.call_id = target_call_id
      and participant.user_id = (select auth.uid())
  );
$$;

create or replace function private.is_call_caller(target_call_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.calls call
    where call.id = target_call_id
      and call.caller_id = (select auth.uid())
  );
$$;

revoke all on function private.is_group_admin(uuid) from public;
revoke all on function private.is_call_participant(uuid) from public;
revoke all on function private.is_call_caller(uuid) from public;

drop policy if exists calls_insert_caller on public.calls;
drop policy if exists calls_select_participant on public.calls;
drop policy if exists calls_update_participant on public.calls;

create policy calls_select_participant
on public.calls for select
to authenticated
using (
  (select private.is_active_user())
  and (
    caller_id = (select auth.uid())
    or private.is_call_participant(id)
  )
);

drop policy if exists call_participants_select_allowed on public.call_participants;
create policy call_participants_select_allowed
on public.call_participants for select
to authenticated
using (
  (select private.is_active_user())
  and (
    user_id = (select auth.uid())
    or private.is_call_caller(call_id)
  )
);

drop policy if exists conversations_update_group_admin on public.conversations;
create policy conversations_update_group_admin
on public.conversations for update
to authenticated
using (
  kind = 'group'
  and private.is_group_admin(id)
)
with check (
  kind = 'group'
  and private.is_group_admin(id)
);

create or replace function public.update_group_info(
  target_conversation_id uuid,
  group_title text,
  group_description text,
  group_avatar_url text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null or not (select private.is_active_user()) then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if not private.is_group_admin(target_conversation_id) then
    raise exception 'administrator required' using errcode = '42501';
  end if;
  if char_length(btrim(group_title)) not between 3 and 80 then
    raise exception 'invalid group title' using errcode = '22023';
  end if;
  if group_description is not null
     and char_length(btrim(group_description)) > 500 then
    raise exception 'invalid group description' using errcode = '22023';
  end if;

  update public.conversations
  set title = btrim(group_title),
      description = nullif(btrim(group_description), ''),
      avatar_url = nullif(btrim(group_avatar_url), ''),
      updated_at = now()
  where id = target_conversation_id
    and kind = 'group';
end;
$$;

create or replace function public.add_group_members(
  target_conversation_id uuid,
  target_user_ids uuid[]
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  inserted_count integer;
  current_count integer;
begin
  if (select auth.uid()) is null or not (select private.is_active_user()) then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if not private.is_group_admin(target_conversation_id) then
    raise exception 'administrator required' using errcode = '42501';
  end if;

  select count(*) into current_count
  from public.conversation_members
  where conversation_id = target_conversation_id;

  if current_count + coalesce(array_length(target_user_ids, 1), 0) > 256 then
    raise exception 'member limit exceeded' using errcode = '22023';
  end if;

  insert into public.conversation_members(conversation_id, user_id, role)
  select target_conversation_id, profile.id, 'member'
  from public.profiles profile
  where profile.id = any(target_user_ids)
    and profile.status = 'active'
    and profile.id <> (select auth.uid())
  on conflict (conversation_id, user_id) do nothing;

  get diagnostics inserted_count = row_count;
  return inserted_count;
end;
$$;

create or replace function public.remove_group_member(
  target_conversation_id uuid,
  target_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  requester_role text;
  target_role text;
begin
  select role into requester_role
  from public.conversation_members
  where conversation_id = target_conversation_id
    and user_id = (select auth.uid());

  select role into target_role
  from public.conversation_members
  where conversation_id = target_conversation_id
    and user_id = target_user_id;

  if requester_role not in ('owner', 'admin') then
    raise exception 'administrator required' using errcode = '42501';
  end if;
  if target_user_id = (select auth.uid()) then
    raise exception 'use leave group' using errcode = '22023';
  end if;
  if target_role = 'owner' or (requester_role = 'admin' and target_role = 'admin') then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  delete from public.conversation_members
  where conversation_id = target_conversation_id
    and user_id = target_user_id;
end;
$$;

create or replace function public.set_group_member_admin(
  target_conversation_id uuid,
  target_user_id uuid,
  make_admin boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1
    from public.conversation_members
    where conversation_id = target_conversation_id
      and user_id = (select auth.uid())
      and role = 'owner'
  ) then
    raise exception 'owner required' using errcode = '42501';
  end if;

  update public.conversation_members
  set role = case when make_admin then 'admin' else 'member' end
  where conversation_id = target_conversation_id
    and user_id = target_user_id
    and role <> 'owner';
end;
$$;

create or replace function public.leave_group(target_conversation_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := (select auth.uid());
  current_role text;
  successor_id uuid;
begin
  select role into current_role
  from public.conversation_members
  where conversation_id = target_conversation_id
    and user_id = current_user_id;

  if current_role is null then
    raise exception 'not a group member' using errcode = '42501';
  end if;

  if current_role = 'owner' then
    select user_id into successor_id
    from public.conversation_members
    where conversation_id = target_conversation_id
      and user_id <> current_user_id
    order by case role when 'admin' then 0 else 1 end, joined_at
    limit 1;

    if successor_id is null then
      delete from public.conversations
      where id = target_conversation_id and kind = 'group';
      return;
    end if;

    update public.conversation_members
    set role = 'owner'
    where conversation_id = target_conversation_id
      and user_id = successor_id;
  end if;

  delete from public.conversation_members
  where conversation_id = target_conversation_id
    and user_id = current_user_id;
end;
$$;

create or replace function public.start_conversation_call(
  target_conversation_id uuid,
  call_kind text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := (select auth.uid());
  conversation_kind text;
  direct_callee uuid;
  result public.calls;
begin
  if current_user_id is null or not (select private.is_active_user()) then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if call_kind not in ('audio', 'video') then
    raise exception 'invalid call kind' using errcode = '22023';
  end if;
  if not private.is_conversation_member(target_conversation_id) then
    raise exception 'not a conversation member' using errcode = '42501';
  end if;

  select kind into conversation_kind
  from public.conversations
  where id = target_conversation_id;

  if conversation_kind = 'direct' then
    select user_id into direct_callee
    from public.conversation_members
    where conversation_id = target_conversation_id
      and user_id <> current_user_id
    limit 1;
  end if;

  if not exists (
    select 1 from public.conversation_members
    where conversation_id = target_conversation_id
      and user_id <> current_user_id
  ) then
    raise exception 'no recipients' using errcode = '22023';
  end if;

  insert into public.calls(conversation_id, caller_id, callee_id, kind)
  values (target_conversation_id, current_user_id, direct_callee, call_kind)
  returning * into result;

  insert into public.call_participants(call_id, user_id)
  select result.id, user_id
  from public.conversation_members
  where conversation_id = target_conversation_id
    and user_id <> current_user_id;

  return to_jsonb(result);
end;
$$;

create or replace function public.answer_conversation_call(target_call_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.call_participants
  set status = 'active', answered_at = coalesce(answered_at, now())
  where call_id = target_call_id
    and user_id = (select auth.uid())
    and status = 'ringing';
  if not found then
    raise exception 'call not available' using errcode = '42501';
  end if;
  update public.calls
  set status = 'active', answered_at = coalesce(answered_at, now())
  where id = target_call_id and status = 'ringing';
end;
$$;

create or replace function public.decline_conversation_call(target_call_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_kind text;
begin
  update public.call_participants
  set status = 'declined', ended_at = now()
  where call_id = target_call_id
    and user_id = (select auth.uid())
    and status = 'ringing';
  if not found then return; end if;

  select conversation.kind into target_kind
  from public.calls call
  join public.conversations conversation on conversation.id = call.conversation_id
  where call.id = target_call_id;

  if target_kind = 'direct' or not exists (
    select 1 from public.call_participants
    where call_id = target_call_id and status in ('ringing', 'active')
  ) then
    update public.calls
    set status = 'declined', ended_at = now()
    where id = target_call_id;
  end if;
end;
$$;

create or replace function public.leave_conversation_call(target_call_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := (select auth.uid());
  target_caller uuid;
  target_kind text;
  ended_for_all boolean := false;
begin
  select call.caller_id, conversation.kind
  into target_caller, target_kind
  from public.calls call
  join public.conversations conversation on conversation.id = call.conversation_id
  where call.id = target_call_id;

  if current_user_id = target_caller or target_kind = 'direct' then
    if current_user_id <> target_caller and not private.is_call_participant(target_call_id) then
      raise exception 'not a call participant' using errcode = '42501';
    end if;
    update public.calls
    set status = 'ended', ended_at = now()
    where id = target_call_id;
    update public.call_participants
    set status = 'ended', ended_at = now()
    where call_id = target_call_id and status in ('ringing', 'active');
    ended_for_all := true;
  else
    update public.call_participants
    set status = 'left', ended_at = now()
    where call_id = target_call_id
      and user_id = current_user_id
      and status in ('ringing', 'active');
  end if;

  return ended_for_all;
end;
$$;

revoke all on function public.update_group_info(uuid, text, text, text) from public;
revoke all on function public.add_group_members(uuid, uuid[]) from public;
revoke all on function public.remove_group_member(uuid, uuid) from public;
revoke all on function public.set_group_member_admin(uuid, uuid, boolean) from public;
revoke all on function public.leave_group(uuid) from public;
revoke all on function public.start_conversation_call(uuid, text) from public;
revoke all on function public.answer_conversation_call(uuid) from public;
revoke all on function public.decline_conversation_call(uuid) from public;
revoke all on function public.leave_conversation_call(uuid) from public;
revoke all on function public.update_group_info(uuid, text, text, text) from anon;
revoke all on function public.add_group_members(uuid, uuid[]) from anon;
revoke all on function public.remove_group_member(uuid, uuid) from anon;
revoke all on function public.set_group_member_admin(uuid, uuid, boolean) from anon;
revoke all on function public.leave_group(uuid) from anon;
revoke all on function public.start_conversation_call(uuid, text) from anon;
revoke all on function public.answer_conversation_call(uuid) from anon;
revoke all on function public.decline_conversation_call(uuid) from anon;
revoke all on function public.leave_conversation_call(uuid) from anon;

grant execute on function public.update_group_info(uuid, text, text, text) to authenticated;
grant execute on function public.add_group_members(uuid, uuid[]) to authenticated;
grant execute on function public.remove_group_member(uuid, uuid) to authenticated;
grant execute on function public.set_group_member_admin(uuid, uuid, boolean) to authenticated;
grant execute on function public.leave_group(uuid) to authenticated;
grant execute on function public.start_conversation_call(uuid, text) to authenticated;
grant execute on function public.answer_conversation_call(uuid) to authenticated;
grant execute on function public.decline_conversation_call(uuid) to authenticated;
grant execute on function public.leave_conversation_call(uuid) to authenticated;

grant select on public.call_participants to authenticated;

do $$
begin
  if not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'call_participants'
  ) then
    alter publication supabase_realtime add table public.call_participants;
  end if;
end $$;
