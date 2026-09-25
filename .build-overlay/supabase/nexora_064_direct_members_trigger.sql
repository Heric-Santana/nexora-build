-- Nexora 0.6.4 - participantes de conversa direta criados por gatilho interno

begin;

create or replace function private.add_direct_members_after_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.kind = 'direct' then
    insert into public.conversation_members(conversation_id, user_id, role)
    values
      (new.id, new.direct_user_a, 'member'),
      (new.id, new.direct_user_b, 'member')
    on conflict (conversation_id, user_id) do nothing;
  end if;
  return new;
end;
$$;

revoke all on function private.add_direct_members_after_insert()
  from public, anon, authenticated;

drop trigger if exists conversations_add_direct_members
  on public.conversations;
create trigger conversations_add_direct_members
  after insert on public.conversations
  for each row
  when (new.kind = 'direct')
  execute function private.add_direct_members_after_insert();

create or replace function public.start_direct_conversation(
  other_user_id uuid
)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  current_user_id uuid := (select auth.uid());
  user_a uuid;
  user_b uuid;
  result_id uuid;
begin
  if current_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  if current_user_id = other_user_id then
    raise exception 'cannot create a conversation with yourself'
      using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.profiles
    where id = current_user_id and status = 'active'
  ) then
    raise exception 'current user is not active' using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.profiles
    where id = other_user_id and status = 'active'
  ) then
    raise exception 'contact is not active' using errcode = '22023';
  end if;

  user_a := least(current_user_id, other_user_id);
  user_b := greatest(current_user_id, other_user_id);

  perform pg_advisory_xact_lock(
    hashtextextended(user_a::text || ':' || user_b::text, 0)
  );

  select id into result_id
  from public.conversations
  where kind = 'direct'
    and direct_user_a = user_a
    and direct_user_b = user_b;

  if result_id is null then
    insert into public.conversations(
      kind, created_by, direct_user_a, direct_user_b
    ) values (
      'direct', current_user_id, user_a, user_b
    )
    returning id into result_id;
  end if;

  return result_id;
end;
$$;

revoke all on function public.start_direct_conversation(uuid)
  from public, anon;
grant execute on function public.start_direct_conversation(uuid)
  to authenticated;

commit;
