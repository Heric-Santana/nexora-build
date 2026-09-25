-- Nexora 0.6.0: foto de perfil, denúncias e controles de publicação.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'avatars',
  'avatars',
  true,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists avatars_public_read on storage.objects;
create policy avatars_public_read on storage.objects
for select to public
using (bucket_id = 'avatars');

drop policy if exists avatars_insert_own on storage.objects;
create policy avatars_insert_own on storage.objects
for insert to authenticated
with check (
  bucket_id = 'avatars'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

drop policy if exists avatars_update_own on storage.objects;
create policy avatars_update_own on storage.objects
for update to authenticated
using (
  bucket_id = 'avatars'
  and owner_id = (select auth.uid()::text)
)
with check (
  bucket_id = 'avatars'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

drop policy if exists avatars_delete_own on storage.objects;
create policy avatars_delete_own on storage.objects
for delete to authenticated
using (
  bucket_id = 'avatars'
  and owner_id = (select auth.uid()::text)
);

create table if not exists public.user_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users(id) on delete cascade,
  reported_user_id uuid references auth.users(id) on delete set null,
  conversation_id uuid references public.conversations(id) on delete set null,
  reason text not null check (reason in ('spam', 'harassment', 'impersonation', 'illegal', 'other')),
  details text check (char_length(details) <= 1000),
  status text not null default 'open' check (status in ('open', 'reviewing', 'resolved', 'dismissed')),
  created_at timestamptz not null default now(),
  check (reported_user_id is null or reported_user_id <> reporter_id)
);

alter table public.user_reports enable row level security;

drop policy if exists user_reports_insert_own on public.user_reports;
create policy user_reports_insert_own on public.user_reports
for insert to authenticated
with check (
  reporter_id = (select auth.uid())
  and (
    conversation_id is null
    or exists (
      select 1 from public.conversation_members cm
      where cm.conversation_id = user_reports.conversation_id
        and cm.user_id = (select auth.uid())
    )
  )
);

drop policy if exists user_reports_read_own on public.user_reports;
create policy user_reports_read_own on public.user_reports
for select to authenticated
using (reporter_id = (select auth.uid()));

grant select, insert on public.user_reports to authenticated;
revoke update, delete on public.user_reports from authenticated;

create index if not exists user_reports_reporter_created_idx
  on public.user_reports (reporter_id, created_at desc);
create index if not exists user_reports_status_created_idx
  on public.user_reports (status, created_at);
