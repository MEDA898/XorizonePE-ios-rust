-- Run after 000007 in an isolated database, as owner. All fixtures roll back.
begin;
insert into auth.users (id,email,email_confirmed_at)
values ('d1030981-6ba0-4b13-9103-000000000071','realtime-example@example.invalid',now());
set local role authenticated;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000071',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000071","role":"authenticated"}',true);
select public.chat_set_nickname('RealtimeSmoke');
do $$
declare m jsonb;
begin
    m := public.chat_send_message('Legacy-private signal should not bump');
    perform set_config('revtest.private_id',m->>'id',true);
    if (select revision from public.horizon_chat_feed_revision where id=1) <> 0 then
        raise exception 'private insert leaked a public signal';
    end if;
    begin
        update public.horizon_chat_feed_revision set revision=80 where id=1;
        raise exception 'authenticated forged a signal';
    exception when insufficient_privilege then null;
    end;
end;
$$;
reset role;

update horizon_chat_private.messages set moderated_at=pg_catalog.clock_timestamp()
where id=current_setting('revtest.private_id')::bigint;
delete from horizon_chat_private.messages where id=current_setting('revtest.private_id')::bigint;
do $$
begin
    if (select revision from public.horizon_chat_feed_revision where id=1) <> 0 then
        raise exception 'private moderation/delete leaked a public signal';
    end if;
end;
$$;
update horizon_chat_private.profiles set last_sent_at=null where nickname='RealtimeSmoke';
set local role authenticated;
do $$
declare m jsonb := public.chat_send_public_message('Public signal should bump once');
begin
    perform set_config('revtest.public_id',m->>'id',true);
    if (select revision from public.horizon_chat_feed_revision where id=1) <> 1 then
        raise exception 'explicit public send did not bump exactly once';
    end if;
end;
$$;
reset role;

update horizon_chat_private.messages set moderated_at=pg_catalog.clock_timestamp()
where id=current_setting('revtest.public_id')::bigint;
-- Editing who/when moderated a currently invisible row does not change the feed.
update horizon_chat_private.messages set moderated_at=pg_catalog.clock_timestamp()
where id=current_setting('revtest.public_id')::bigint;
do $$
begin
    if (select revision from public.horizon_chat_feed_revision where id=1) <> 2 then
        raise exception 'moderation update did not bump exactly once';
    end if;
end;
$$;
update horizon_chat_private.messages set moderated_at=null
where id=current_setting('revtest.public_id')::bigint;
delete from horizon_chat_private.messages
where id=current_setting('revtest.public_id')::bigint;
select set_config('request.jwt.claim.sub','',true);
select set_config('request.jwt.claims','{}',true);
set local role anon;
do $$
declare j jsonb;
begin
    select pg_catalog.to_jsonb(s) into j from public.horizon_chat_feed_revision s where id=1;
    if j is distinct from '{"id":1,"revision":4}'::jsonb then
        raise exception 'public signal must contain only id and expected revision: %',j;
    end if;
    if has_table_privilege(current_user,'public.horizon_chat_feed_revision','insert')
       or has_table_privilege(current_user,'public.horizon_chat_feed_revision','update')
       or has_table_privilege(current_user,'public.horizon_chat_feed_revision','delete')
       or has_table_privilege(current_user,'horizon_chat_private.messages','select')
       or has_function_privilege(current_user,'horizon_chat_private.bump_public_feed_revision()','execute') then
        raise exception 'unexpected public/guest privilege';
    end if;
end;
$$;
reset role;
do $$
begin
    if not exists (
        select 1 from pg_catalog.pg_publication_tables p
        where p.pubname='supabase_realtime' and p.schemaname='public' and p.tablename='horizon_chat_feed_revision'
    ) or exists (
        select 1 from pg_catalog.pg_publication_tables p
        where p.pubname='supabase_realtime' and p.schemaname='horizon_chat_private'
    ) then
        raise exception 'wrong publication membership';
    end if;
end;
$$;

insert into horizon_chat_private.messages (author_id, body, created_at, guest_visible)
values ('d1030981-6ba0-4b13-9103-000000000071','Forced marker on pre-cutover row',now()-interval '1 day',true);
do $$
begin
    if (select revision from public.horizon_chat_feed_revision where id=1) <> 4 then
        raise exception 'pre-cutover insert leaked a public signal';
    end if;
end;
$$;

insert into horizon_chat_private.messages (author_id,body,created_at,guest_visible)
select 'd1030981-6ba0-4b13-9103-000000000071', 'Bulk-public-' || n, pg_catalog.clock_timestamp(), true
from generate_series(1,41) n order by n;
select set_config('revtest.afterbulk',(select revision::text from public.horizon_chat_feed_revision where id=1),true);
delete from horizon_chat_private.messages where body='Bulk-public-1';
do $$
begin
    if (select revision from public.horizon_chat_feed_revision where id=1) <>
       current_setting('revtest.afterbulk')::bigint then
        raise exception 'past-window delete leaked a signal';
    end if;
end;
$$;

-- An aborted subtransaction must not leave a revision for an uncommitted write.
do $$
begin
    begin
        insert into horizon_chat_private.messages (author_id,body,created_at,guest_visible)
        values ('d1030981-6ba0-4b13-9103-000000000071','rolled-back public post',pg_catalog.clock_timestamp(),true);
        raise sqlstate 'PT400' using message='rollback fixture';
    exception when sqlstate 'PT400' then null;
    end;
    if (select revision from public.horizon_chat_feed_revision where id=1) <>
       current_setting('revtest.afterbulk')::bigint then
        raise exception 'rolled-back write incremented revision';
    end if;
end;
$$;
rollback;
