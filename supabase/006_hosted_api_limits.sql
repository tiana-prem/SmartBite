-- Request counters only; no photos, prompts, provider keys, or recipe content stored.
begin;
create schema if not exists smartbite_private;
create table if not exists smartbite_private.api_usage (
 subject text not null,
 feature text not null check (feature in ('scan', 'recipes')),
 day date not null,
 daily_count integer not null default 0,
 minute timestamptz not null,
 minute_count integer not null default 0,
 primary key (subject, feature, day)
);
alter table smartbite_private.api_usage enable row level security;
revoke all on smartbite_private.api_usage from public, anon, authenticated;
create or replace function public.consume_smartbite_quota(feature text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
 uid uuid := auth.uid();
 today date := (now() at time zone 'UTC')::date;
 current_minute timestamptz := date_trunc('minute', now());
 row_count integer;
 user_daily integer := case when feature = 'scan' then 20 else 200 end;
 user_minute integer := case when feature = 'scan' then 3 else 30 end;
 global_daily integer := case when feature = 'scan' then 200 else 2000 end;
 global_minute integer := case when feature = 'scan' then 20 else 120 end;
begin
 if uid is null or feature not in ('scan', 'recipes') or feature is null then return false; end if;
 -- Serialize the short counter transaction across function instances.
 perform pg_advisory_xact_lock(hashtext('smartbite:' || feature));
 delete from smartbite_private.api_usage as u where u.day < today - 2 and u.feature = consume_smartbite_quota.feature;
 insert into smartbite_private.api_usage(subject, feature, day, minute)
 values ('global', feature, today, current_minute), (uid::text, feature, today, current_minute)
 on conflict do nothing;
 select count(*) into row_count from smartbite_private.api_usage as u
 where u.feature = consume_smartbite_quota.feature and u.day = today and u.subject in ('global', uid::text)
 and (u.daily_count >= case when u.subject = 'global' then global_daily else user_daily end
 or (u.minute = current_minute and u.minute_count >= case when u.subject = 'global' then global_minute else user_minute end));
 if row_count > 0 then return false; end if;
 update smartbite_private.api_usage as u set daily_count = u.daily_count + 1,
 minute_count = case when u.minute = current_minute then u.minute_count + 1 else 1 end, minute = current_minute
 where u.feature = consume_smartbite_quota.feature and u.day = today and u.subject in ('global', uid::text);
 return true;
end;
$$;
revoke all on function public.consume_smartbite_quota(text) from public, anon;
grant execute on function public.consume_smartbite_quota(text) to authenticated;
notify pgrst, 'reload schema';
commit;
