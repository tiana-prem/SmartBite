-- Optional database verification after 006; all counter changes roll back.
begin;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', true);
do $$
begin
 if not public.consume_smartbite_quota('scan') then raise exception 'First scan denied'; end if;
 if not public.consume_smartbite_quota('scan') then raise exception 'Second scan denied'; end if;
 if not public.consume_smartbite_quota('scan') then raise exception 'Third scan denied'; end if;
 if public.consume_smartbite_quota('scan') then raise exception 'Minute limit failed'; end if;
 if public.consume_smartbite_quota('invalid') then raise exception 'Invalid feature allowed'; end if;
 perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000002', true);
 if not public.consume_smartbite_quota('scan') then raise exception 'Independent user denied'; end if;
 perform set_config('request.jwt.claim.sub', '', true);
 if public.consume_smartbite_quota('scan') then raise exception 'Unauthenticated request allowed'; end if;
end $$;
rollback;
