-- Nexora 0.5.0: chamadas privadas de voz e vídeo.
begin;

create table if not exists public.calls (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  caller_id uuid not null references auth.users(id) on delete cascade,
  callee_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('audio', 'video')),
  status text not null default 'ringing'
    check (status in ('ringing', 'active', 'declined', 'missed', 'ended')),
  created_at timestamptz not null default now(),
  answered_at timestamptz,
  ended_at timestamptz,
  constraint calls_distinct_users check (caller_id <> callee_id)
);

create index if not exists calls_callee_status_idx
  on public.calls (callee_id, status, created_at desc);
create index if not exists calls_caller_created_idx
  on public.calls (caller_id, created_at desc);
create index if not exists calls_conversation_created_idx
  on public.calls (conversation_id, created_at desc);

alter table public.calls enable row level security;

drop policy if exists calls_select_participant on public.calls;
create policy calls_select_participant on public.calls
  for select to authenticated
  using (
    (select private.is_active_user())
    and (select auth.uid()) in (caller_id, callee_id)
    and private.is_conversation_member(conversation_id)
  );

drop policy if exists calls_insert_caller on public.calls;
create policy calls_insert_caller on public.calls
  for insert to authenticated
  with check (
    (select private.is_active_user())
    and caller_id = (select auth.uid())
    and private.is_conversation_member(conversation_id)
    and exists (
      select 1 from public.conversation_members member
      where member.conversation_id = calls.conversation_id
        and member.user_id = calls.callee_id
    )
  );

drop policy if exists calls_update_participant on public.calls;
create policy calls_update_participant on public.calls
  for update to authenticated
  using (
    (select private.is_active_user())
    and (select auth.uid()) in (caller_id, callee_id)
  )
  with check (
    (select auth.uid()) in (caller_id, callee_id)
    and private.is_conversation_member(conversation_id)
  );

revoke all on table public.calls from public, anon, authenticated;
grant select, insert on table public.calls to authenticated;
grant update (status, answered_at, ended_at) on table public.calls to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'calls'
  ) then
    alter publication supabase_realtime add table public.calls;
  end if;
end $$;

commit;
