-- Run after migrations 001, 002, and 003. Preserves existing profiles/posts.
begin;
alter table public.profiles add column if not exists avatar_path text;
alter table public.profiles drop constraint if exists profile_avatar_owner;
alter table public.profiles add constraint profile_avatar_owner check (
 avatar_path is null or (split_part(avatar_path, '/', 1) = id::text and avatar_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$')
);
alter table public.posts add column if not exists recipe_id text;
alter table public.posts add column if not exists recipe_name text;
alter table public.posts drop constraint if exists post_recipe_link;
alter table public.posts add constraint post_recipe_link check (
 (recipe_id is null and recipe_name is null) or
 (recipe_id is not null and recipe_name is not null and length(recipe_id) between 1 and 1000 and length(btrim(recipe_name)) between 1 and 300)
);
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 5242880, array['image/jpeg'])
on conflict (id) do update set public = false, file_size_limit = 5242880, allowed_mime_types = array['image/jpeg'];
drop policy if exists avatar_read on storage.objects;
create policy avatar_read on storage.objects for select to authenticated using (bucket_id = 'avatars');
drop policy if exists avatar_upload on storage.objects;
create policy avatar_upload on storage.objects for insert to authenticated with check (
 bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text
 and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'
);
drop policy if exists avatar_delete on storage.objects;
create policy avatar_delete on storage.objects for delete to authenticated using (
 bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text
 and not exists (select 1 from public.profiles where avatar_path = storage.objects.name)
);
-- Profile policies do not query storage, avoiding circular policy dependencies.
set local role authenticated;
select id, avatar_path from public.profiles limit 0;
select id, recipe_id, recipe_name from public.posts limit 0;
select id from storage.objects where bucket_id = 'avatars' limit 0;
reset role;
commit;
