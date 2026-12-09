-- Run after 007 as postgres in a test Supabase project's SQL Editor.
-- All fixtures and actions roll back. Any failed assertion aborts this test.
begin;
create temporary table social_test_ids as
select gen_random_uuid() a, gen_random_uuid() b, gen_random_uuid() outsider,
       gen_random_uuid() post, gen_random_uuid() comment;
grant select on social_test_ids to authenticated;
insert into auth.users(id) select a from social_test_ids union all select b from social_test_ids union all select outsider from social_test_ids;
insert into public.profiles(id,username)
select a,'t_'||left(replace(a::text,'-',''),20) from social_test_ids union all
select b,'t_'||left(replace(b::text,'-',''),20) from social_test_ids union all
select outsider,'t_'||left(replace(outsider::text,'-',''),20) from social_test_ids;
insert into public.posts(id,user_id,body,image_path)
select post,a,'Test meal',a::text||'/'||post::text||'.jpg' from social_test_ids;
set local role authenticated;
select set_config('request.jwt.claim.sub',a::text,true) from social_test_ids;
select public.send_friend_request(b) from social_test_ids;
select public.send_friend_request(b) from social_test_ids;
do $$ begin
 if (select count(*) from public.friend_requests where sender_id=(select a from social_test_ids))<>1 then raise exception 'Duplicate request'; end if;
 begin
  perform public.respond_friend_request((select id from public.friend_requests where sender_id=(select a from social_test_ids)),true);
  raise exception 'Sender accepted own request';
 exception when raise_exception then
  if sqlerrm='Sender accepted own request' then raise; end if;
 end;
end $$;
select set_config('request.jwt.claim.sub',b::text,true) from social_test_ids;
do $$ begin
 if exists(select 1 from public.posts where id=(select post from social_test_ids)) then raise exception 'Pending request exposed posts'; end if;
 if not exists(select 1 from public.notifications where kind='friend_request' and actor_id=(select a from social_test_ids)) then raise exception 'Missing request notification'; end if;
end $$;
select public.respond_friend_request(id,true) from public.friend_requests where sender_id=(select a from social_test_ids);
do $$ begin
 if not exists(select 1 from public.posts where id=(select post from social_test_ids)) then raise exception 'Accepted friend cannot read post'; end if;
end $$;
insert into public.comments(id,post_id,user_id,body) select comment,post,b,'Looks good' from social_test_ids;
insert into public.likes(post_id,user_id) select post,b from social_test_ids;
select set_config('request.jwt.claim.sub',a::text,true) from social_test_ids;
do $$ begin
 if (select count(*) from public.notifications where actor_id=(select b from social_test_ids) and kind in ('friend_accepted','like','comment'))<>3 then raise exception 'Missing activity'; end if;
 if not exists(select 1 from public.follows where following_id=(select b from social_test_ids)) then raise exception 'Not reciprocal'; end if;
end $$;
insert into public.comment_likes(comment_id,user_id) select comment,a from social_test_ids;
update public.notifications set read_at=now() where actor_id=(select b from social_test_ids);
insert into public.notification_preferences(user_id,likes,comments) select a,false,false from social_test_ids;
select set_config('request.jwt.claim.sub',b::text,true) from social_test_ids;
do $$ begin
 if not exists(select 1 from public.notifications where kind='comment_like' and actor_id=(select a from social_test_ids)) then raise exception 'Missing comment-like activity'; end if;
end $$;
insert into public.comments(post_id,user_id,body) select post,b,'Muted comment' from social_test_ids;
select set_config('request.jwt.claim.sub',outsider::text,true) from social_test_ids;
do $$ begin
 if exists(select 1 from public.notifications where actor_id in (select a from social_test_ids union all select b from social_test_ids)) then raise exception 'Notification privacy failure'; end if;
 if exists(select 1 from public.friend_requests where sender_id=(select a from social_test_ids)) then raise exception 'Request privacy failure'; end if;
 if exists(select 1 from public.posts where id=(select post from social_test_ids)) then raise exception 'Post privacy failure'; end if;
 begin
  insert into public.follows(follower_id,following_id) select outsider,a from social_test_ids;
  raise exception 'Direct follow bypassed acceptance';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claim.sub',a::text,true) from social_test_ids;
do $$ begin
 if (select count(*) from public.notifications where kind='comment' and actor_id=(select b from social_test_ids))<>1 then raise exception 'Comment mute failed'; end if;
end $$;
select public.remove_friend(b) from social_test_ids;
select set_config('request.jwt.claim.sub',b::text,true) from social_test_ids;
do $$ begin
 if exists(select 1 from public.posts where id=(select post from social_test_ids)) then raise exception 'Removed friend retains access'; end if;
end $$;
reset role;
rollback;
select 'Social RLS and notification tests passed; fixtures rolled back.' as result;
