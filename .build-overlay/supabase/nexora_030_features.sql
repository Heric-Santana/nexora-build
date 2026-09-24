-- Nexora 0.3.0: grupos, mídia, reações, bloqueios e privacidade.
-- Migração incremental e idempotente para o schema 0.2.0.

begin;

alter table public.profiles add column if not exists about text;
alter table public.profiles add column if not exists last_seen_at timestamptz;
alter table public.profiles add column if not exists show_last_seen boolean not null default true;
alter table public.profiles drop constraint if exists profiles_about_length;
alter table public.profiles add constraint profiles_about_length
  check (about is null or char_length(about) <= 140);

alter table public.messages add column if not exists attachment_name text;
alter table public.messages add column if not exists attachment_mime text;
alter table public.messages add column if not exists attachment_size bigint;
alter table public.messages drop constraint if exists messages_attachment_size;
alter table public.messages add constraint messages_attachment_size
  check (attachment_size is null or attachment_size between 1 and 20971520);

create table if not exists public.message_reactions (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  emoji text not null check (char_length(emoji) between 1 and 16),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id, emoji)
);

create table if not exists public.blocked_users (
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

alter table public.message_reactions enable row level security;
alter table public.blocked_users enable row level security;

drop policy if exists reactions_select_members on public.message_reactions;
create policy reactions_select_members on public.message_reactions
for select to authenticated using (
  (select private.is_active_user()) and exists (
    select 1 from public.messages m
    where m.id = message_id
      and private.is_conversation_member(m.conversation_id)
  )
);

drop policy if exists reactions_insert_self on public.message_reactions;
create policy reactions_insert_self on public.message_reactions
for insert to authenticated with check (
  user_id = (select auth.uid())
  and (select private.is_active_user())
  and exists (
    select 1 from public.messages m
    where m.id = message_id
      and private.is_conversation_member(m.conversation_id)
  )
);

drop policy if exists reactions_delete_self on public.message_reactions;
create policy reactions_delete_self on public.message_reactions
for delete to authenticated using (user_id = (select auth.uid()));

drop policy if exists blocked_users_self on public.blocked_users;
create policy blocked_users_self on public.blocked_users
for select to authenticated using (blocker_id = (select auth.uid()));
drop policy if exists blocked_users_insert_self on public.blocked_users;
create policy blocked_users_insert_self on public.blocked_users
for insert to authenticated with check (blocker_id = (select auth.uid()));
drop policy if exists blocked_users_delete_self on public.blocked_users;
create policy blocked_users_delete_self on public.blocked_users
for delete to authenticated using (blocker_id = (select auth.uid()));

drop policy if exists conversations_insert_group on public.conversations;
create policy conversations_insert_group on public.conversations
for insert to authenticated with check (
  (select private.is_active_user())
  and kind = 'group'
  and created_by = (select auth.uid())
  and title is not null
);

drop policy if exists members_insert_group_owner on public.conversation_members;
create policy members_insert_group_owner on public.conversation_members
for insert to authenticated with check (
  (select private.is_active_user())
  and exists (
    select 1 from public.conversations c
    where c.id = conversation_id
      and c.kind = 'group'
      and c.created_by = (select auth.uid())
  )
  and exists (select 1 from public.profiles p where p.id = user_id and p.status = 'active')
);

create or replace function public.create_group_conversation(
  group_title text,
  member_ids uuid[]
)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  current_user_id uuid := (select auth.uid());
  result_id uuid;
begin
  if current_user_id is null or not (select private.is_active_user()) then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if char_length(trim(group_title)) not between 3 and 80 then
    raise exception 'invalid group title' using errcode = '22023';
  end if;
  if coalesce(array_length(member_ids, 1), 0) < 1
     or coalesce(array_length(member_ids, 1), 0) > 255 then
    raise exception 'invalid member count' using errcode = '22023';
  end if;

  insert into public.conversations(kind, title, created_by)
  values ('group', trim(group_title), current_user_id)
  returning id into result_id;

  insert into public.conversation_members(conversation_id, user_id, role)
  values (result_id, current_user_id, 'owner');

  insert into public.conversation_members(conversation_id, user_id, role)
  select result_id, p.id, 'member'
  from public.profiles p
  where p.id = any(member_ids)
    and p.id <> current_user_id
    and p.status = 'active'
  on conflict do nothing;

  return result_id;
end;
$$;

revoke all on function public.create_group_conversation(text, uuid[]) from public, anon;
grant execute on function public.create_group_conversation(text, uuid[]) to authenticated;

grant select, insert, delete on public.message_reactions to authenticated;
grant select, insert, delete on public.blocked_users to authenticated;
grant update (about, show_last_seen, last_seen_at) on public.profiles to authenticated;
grant update (muted_until, archived_at, last_read_at) on public.conversation_members to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'chat-media',
  'chat-media',
  false,
  20971520,
  array['image/jpeg','image/png','image/webp','audio/mp4','audio/mpeg','audio/aac','application/pdf','application/zip','text/plain','application/octet-stream']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists chat_media_select_members on storage.objects;
create policy chat_media_select_members on storage.objects
for select to authenticated using (
  bucket_id = 'chat-media'
  and private.is_conversation_member((storage.foldername(name))[1]::uuid)
);

drop policy if exists chat_media_insert_members on storage.objects;
create policy chat_media_insert_members on storage.objects
for insert to authenticated with check (
  bucket_id = 'chat-media'
  and private.is_conversation_member((storage.foldername(name))[1]::uuid)
  and (storage.foldername(name))[2] = (select auth.uid())::text
);

drop policy if exists chat_media_delete_owner on storage.objects;
create policy chat_media_delete_owner on storage.objects
for delete to authenticated using (
  bucket_id = 'chat-media'
  and owner_id = (select auth.uid()::text)
);

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'message_reactions'
  ) then
    alter publication supabase_realtime add table public.message_reactions;
  end if;
end;
$$;

commit;
