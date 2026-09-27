alter table public.contacts
  add column if not exists alias text;

alter table public.contacts
  drop constraint if exists contacts_alias_length;

alter table public.contacts
  add constraint contacts_alias_length
  check (alias is null or char_length(btrim(alias)) between 1 and 80);

create or replace function public.get_my_contacts()
returns table(
  id uuid,
  full_name text,
  username text,
  avatar_url text,
  status text
)
language sql
stable
set search_path = ''
as $$
  select
    p.id,
    coalesce(nullif(btrim(c.alias), ''), p.full_name) as full_name,
    p.username,
    p.avatar_url,
    p.status
  from public.contacts c
  join public.profiles p on p.id = c.contact_id
  where c.owner_id = (select auth.uid())
    and p.status = 'active'
  order by coalesce(nullif(btrim(c.alias), ''), p.full_name, p.username, '') asc;
$$;

create or replace function public.get_my_conversations()
returns table(
  id uuid,
  kind text,
  display_name text,
  avatar_url text,
  last_message text,
  last_message_at timestamptz,
  unread_count bigint
)
language sql
stable
set search_path = ''
as $$
  select
    c.id,
    c.kind,
    coalesce(
      case when c.kind = 'direct' then nullif(btrim(my_contact.alias), '') end,
      c.title,
      other_profile.full_name,
      case
        when other_profile.username is not null
          then '@' || other_profile.username
      end,
      'Conversa'
    ) as display_name,
    case
      when c.kind = 'direct' then other_profile.avatar_url
      else c.avatar_url
    end as avatar_url,
    case
      when last_message.deleted_at is not null then 'Mensagem apagada'
      else last_message.body
    end as last_message,
    last_message.created_at as last_message_at,
    (
      select count(*)
      from public.messages unread
      where unread.conversation_id = c.id
        and unread.sender_id <> (select auth.uid())
        and unread.created_at > me.last_read_at
        and unread.deleted_at is null
    ) as unread_count
  from public.conversation_members me
  join public.conversations c on c.id = me.conversation_id
  left join public.conversation_members other_member
    on other_member.conversation_id = c.id
    and other_member.user_id <> (select auth.uid())
    and c.kind = 'direct'
  left join public.profiles other_profile
    on other_profile.id = other_member.user_id
  left join public.contacts my_contact
    on my_contact.owner_id = (select auth.uid())
    and my_contact.contact_id = other_member.user_id
  left join lateral (
    select m.body, m.created_at, m.deleted_at
    from public.messages m
    where m.conversation_id = c.id
    order by m.created_at desc
    limit 1
  ) last_message on true
  where me.user_id = (select auth.uid())
    and me.archived_at is null
  order by coalesce(last_message.created_at, c.created_at) desc;
$$;

grant execute on function public.get_my_contacts() to authenticated;
grant execute on function public.get_my_conversations() to authenticated;
