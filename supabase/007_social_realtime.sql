-- Run after 001–006. Preserves existing posts and follows.
begin;
create table if not exists public.friend_requests (
 id uuid primary key default gen_random_uuid(),
 sender_id uuid not null references public.profiles(id) on delete cascade,
 recipient_id uuid not null references public.profiles(id) on delete cascade,
 status text not null default 'pending' check (status in ('pending','accepted')),
 created_at timestamptz not null default now(),
 check (sender_id <> recipient_id)
);
create unique index if not exists friend_pair on public.friend_requests (least(sender_id,recipient_id), greatest(sender_id,recipient_id));
create index if not exists friend_recipient on public.friend_requests(recipient_id,status);
create table if not exists public.notification_preferences (
 user_id uuid primary key references public.profiles(id) on delete cascade,
 likes boolean not null default true, comments boolean not null default true
);
create table if not exists public.notifications (
 id uuid primary key default gen_random_uuid(),
 recipient_id uuid not null references public.profiles(id) on delete cascade,
 actor_id uuid not null references public.profiles(id) on delete cascade,
 kind text not null check (kind in ('friend_request','friend_accepted','like','comment','comment_like')),
 post_id uuid references public.posts(id) on delete cascade,
 source_id uuid not null,
 read_at timestamptz,
 created_at timestamptz not null default now(),
 unique(recipient_id,actor_id,kind,source_id)
);
create index if not exists notifications_inbox on public.notifications(recipient_id,created_at desc);
alter table public.friend_requests enable row level security;
alter table public.notifications enable row level security;
alter table public.notification_preferences enable row level security;
revoke all on public.friend_requests,public.notifications,public.notification_preferences from public,anon,authenticated;
grant select on public.friend_requests,public.notifications to authenticated;
grant update(read_at) on public.notifications to authenticated;
grant select,insert,update on public.notification_preferences to authenticated;
drop policy if exists requests_read on public.friend_requests;
create policy requests_read on public.friend_requests for select to authenticated using (auth.uid() in (sender_id,recipient_id));
drop policy if exists notifications_read on public.notifications;
create policy notifications_read on public.notifications for select to authenticated using (recipient_id=auth.uid());
drop policy if exists notifications_seen on public.notifications;
create policy notifications_seen on public.notifications for update to authenticated using (recipient_id=auth.uid()) with check (recipient_id=auth.uid());
drop policy if exists preferences_owner on public.notification_preferences;
create policy preferences_owner on public.notification_preferences for all to authenticated using (user_id=auth.uid()) with check (user_id=auth.uid());
-- New relationships can only be created through accepted requests.
revoke insert on public.follows from authenticated;
drop policy if exists follow_create on public.follows;

create or replace function public.send_friend_request(target uuid) returns void
language plpgsql security definer set search_path='' as $$
declare me uuid := auth.uid();
begin
 if me is null or me=target then raise exception 'Choose another member.'; end if;
 perform pg_advisory_xact_lock(hashtext(least(me,target)::text || greatest(me,target)::text));
 if exists(select 1 from public.follows where follower_id=me and following_id=target)
 and exists(select 1 from public.follows where follower_id=target and following_id=me) then return; end if;
 insert into public.friend_requests(sender_id,recipient_id) values(me,target) on conflict do nothing;
end; $$;
create or replace function public.respond_friend_request(request_id uuid, accept_request boolean) returns void
language plpgsql security definer set search_path='' as $$
declare r public.friend_requests; me uuid := auth.uid();
begin
 select * into r from public.friend_requests where id=request_id for update;
 if not found or me is null or r.recipient_id<>me or r.status<>'pending' then raise exception 'Request is no longer available.'; end if;
 if accept_request then
  insert into public.follows(follower_id,following_id) values(r.sender_id,r.recipient_id),(r.recipient_id,r.sender_id) on conflict do nothing;
  update public.friend_requests set status='accepted' where id=r.id;
 else delete from public.friend_requests where id=r.id;
 end if;
end; $$;
create or replace function public.cancel_friend_request(request_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 delete from public.friend_requests where id=request_id and sender_id=auth.uid() and status='pending';
end; $$;
create or replace function public.remove_friend(target uuid) returns void
language plpgsql security definer set search_path='' as $$
declare me uuid := auth.uid();
begin
 if me is null or me=target then raise exception 'Invalid member.'; end if;
 -- Lock the request before the follows, matching the accept transaction order.
 perform 1 from public.friend_requests where (sender_id=me and recipient_id=target) or (sender_id=target and recipient_id=me) for update;
 delete from public.friend_requests where (sender_id=me and recipient_id=target) or (sender_id=target and recipient_id=me);
 delete from public.follows where (follower_id=me and following_id=target) or (follower_id=target and following_id=me);
end; $$;
revoke all on function public.send_friend_request(uuid),public.respond_friend_request(uuid,boolean),public.cancel_friend_request(uuid),public.remove_friend(uuid) from public,anon;
grant execute on function public.send_friend_request(uuid),public.respond_friend_request(uuid,boolean),public.cancel_friend_request(uuid),public.remove_friend(uuid) to authenticated;

create or replace function smartbite_private.social_notification() returns trigger
language plpgsql security definer set search_path='' as $$
declare recipient uuid; actor uuid; kind text; post uuid; source uuid; enabled boolean;
begin
 if tg_table_name='friend_requests' then
  if tg_op='INSERT' then recipient:=new.recipient_id; actor:=new.sender_id; kind:='friend_request';
  elsif new.status='accepted' and old.status='pending' then recipient:=new.sender_id; actor:=new.recipient_id; kind:='friend_accepted';
  else return new; end if;
  source:=new.id;
 elsif tg_table_name='comments' then
  select user_id into recipient from public.posts where id=new.post_id;
  actor:=new.user_id; kind:='comment'; post:=new.post_id; source:=new.id;
 elsif tg_table_name='likes' then
  select user_id into recipient from public.posts where id=new.post_id;
  actor:=new.user_id; kind:='like'; post:=new.post_id; source:=new.post_id;
 elsif tg_table_name='comment_likes' then
  select user_id,post_id into recipient,post from public.comments where id=new.comment_id;
  actor:=new.user_id; kind:='comment_like'; source:=new.comment_id;
 end if;
 if recipient is null or recipient=actor then return new; end if;
 select case when kind in ('like','comment_like') then p.likes when kind='comment' then p.comments else true end
 into enabled from public.notification_preferences p where user_id=recipient;
 if coalesce(enabled,true) then
  insert into public.notifications(recipient_id,actor_id,kind,post_id,source_id) values(recipient,actor,kind,post,source) on conflict do nothing;
 end if;
 return new;
end; $$;
revoke all on function smartbite_private.social_notification() from public,anon,authenticated;
drop trigger if exists request_notification on public.friend_requests;
create trigger request_notification after insert or update on public.friend_requests for each row execute function smartbite_private.social_notification();
drop trigger if exists comment_notification on public.comments;
create trigger comment_notification after insert on public.comments for each row execute function smartbite_private.social_notification();
drop trigger if exists like_notification on public.likes;
create trigger like_notification after insert on public.likes for each row execute function smartbite_private.social_notification();
drop trigger if exists comment_like_notification on public.comment_likes;
create trigger comment_like_notification after insert on public.comment_likes for each row execute function smartbite_private.social_notification();
-- Realtime uses existing row-level visibility; tables remain private.
do $$ declare t text; begin
 foreach t in array array['posts','comments','likes','comment_likes','follows','friend_requests','notifications','profiles'] loop
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
   execute format('alter publication supabase_realtime add table public.%I',t);
  end if;
 end loop;
end $$;
notify pgrst,'reload schema';
commit;
