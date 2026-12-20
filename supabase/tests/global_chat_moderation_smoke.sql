-- After 009 in a disposable local database only. No external accounts or keys.
begin;
insert into auth.users(id,email,email_confirmed_at)
select ('00000000-0000-4000-8000-00000000009'||n)::uuid,'fixture'||n||'@example.invalid',now()
    from generate_series(1,6) n;
insert into horizon_chat_private.profiles(user_id,nickname,chat_prefix)
select id, 'AdminTest'||right(id::text,1), case when right(id::text,1)='4' then 'Сооснователь' end
from auth.users where id::text like '00000000-0000-4000-8000-00000000009%';
insert into horizon_chat_private.admins(user_id) values ('00000000-0000-4000-8000-000000000095');
do $$
begin
    if exists(select from horizon_chat_private.owners) then raise exception 'auto-enrollment'; end if;
    insert into horizon_chat_private.owners values ('00000000-0000-4000-8000-000000000091');
    begin delete from horizon_chat_private.owners; raise exception 'removed last owner';
    exception when sqlstate 'PT409' then null; end;
    begin delete from auth.users where id='00000000-0000-4000-8000-000000000091';
        raise exception 'owner cascade'; exception when foreign_key_violation or sqlstate '23001' then null; end;
    if has_function_privilege('authenticated','horizon_chat_private.is_owner(uuid)','execute')
       or has_function_privilege('anon','public.chat_admin_page(text,bigint)','execute')
       or has_function_privilege('service_role','public.chat_admin_capability(uuid,text,boolean)','execute')
       or has_table_privilege('authenticated','horizon_chat_private.chat_bans','select')
       or has_table_privilege('authenticated','horizon_chat_private.moderation_log','select')
       or has_table_privilege('authenticated','horizon_chat_private.owners','insert') then
        raise exception 'excessive privileges'; end if;
end;
$$;

create function pg_temp.actor(n int) returns void language plpgsql as $$
declare uid text := '00000000-0000-4000-8000-00000000009'||n;
begin
    perform set_config('request.jwt.claim.sub',uid,true);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated',
                       'is_owner',true,'admin',true)::text,true);
end;
$$;
set local role authenticated;
select pg_temp.actor(3);
select set_config('t.publish', public.chat_send_public_message('Ban history') ->> 'id',true);
select pg_temp.actor(6);
select set_config('t.legacy', public.chat_send_message('Legacy private') ->> 'id',true);
select pg_temp.actor(1);
select set_config('t.own', public.chat_send_public_message('Owner public') ->> 'id',true);
select pg_temp.actor(4);
do $$
declare k bigint := current_setting('t.publish')::bigint;
begin
    if public.chat_get_profile() ? 'is_admin' or public.chat_get_profile()->>'is_owner' <> 'false'
        or public.chat_get_profile()->>'prefix'<>'Сооснователь' then raise exception 'decorative access'; end if;
    begin insert into horizon_chat_private.owners values ('00000000-0000-4000-8000-000000000094');
        raise exception 'owner self-enrollment'; exception when insufficient_privilege then null; end;
    begin perform public.chat_admin_people(''); raise exception 'cosmetic directory';
        exception when sqlstate 'PT403' then null; end;
    begin perform public.chat_admin_action('block',k); raise exception 'cosmetic ban';
        exception when sqlstate 'PT403' then null; end;
    if not public.chat_report_message(k,'other') or not public.chat_hide_message(k) then
        raise exception 'personal hide or report'; end if;
end;
$$;
select pg_temp.actor(5);
do $$
begin
    if public.chat_admin_queue()->>'open_reports'<>'1' or public.chat_get_profile()->>'is_owner'<>'false' then
        raise exception 'legacy admin access'; end if;
    begin perform public.chat_admin_action('hide',current_setting('t.own')::bigint);
        raise exception 'legacy admin escalated'; exception when sqlstate 'PT403' then null; end;
    begin perform public.chat_admin_people(''); raise exception 'legacy directory';
        exception when sqlstate 'PT403' then null; end;
end;
$$;
select pg_temp.actor(1);
do $$
declare viewer uuid := '00000000-0000-4000-8000-000000000092';
begin
    if public.chat_get_profile()->>'is_owner'<>'true' or public.chat_admin_page('stats')->>'blocked'<>'0'
        or jsonb_array_length(public.chat_admin_people('AdminTest',null,true))<>1 then
        raise exception 'owner initial state'; end if;
    begin perform public.chat_admin_capability(viewer,'owner',true); raise exception 'owner via RPC';
        exception when sqlstate 'PT400' then null; end;
    begin perform public.chat_admin_capability('00000000-0000-4000-8000-000000000091','block',false);
        raise exception 'owner modified'; exception when sqlstate 'PT409' then null; end;
    if not public.chat_admin_capability(viewer,'reports',true) then raise exception 'grant'; end if;
    if public.chat_admin_capability(viewer,'reports',true)
        or not public.chat_admin_people('Test2') @> '[{"capabilities":["reports"]}]'::jsonb then
        raise exception 'duplicate grant or missing directory'; end if;
end;
$$;
select pg_temp.actor(2);
do $$
declare k bigint := current_setting('t.publish')::bigint;
begin
    if public.chat_get_profile()->'capabilities' <> '["reports"]'::jsonb
       or public.chat_admin_page('reports')->0->>'body' is distinct from 'Ban history'
       or public.chat_admin_page('reports',k)<>'[]'::jsonb then raise exception 'reader scope'; end if;
    begin perform public.chat_admin_page('stats'); raise exception 'reader stats';
        exception when sqlstate 'PT403' then null; end;
    begin perform public.chat_admin_queue(); raise exception 'legacy queue bypass';
        exception when sqlstate 'PT403' then null; end;
    begin perform public.chat_admin_review(k,true); raise exception 'reader legacy hide';
        exception when sqlstate 'PT403' then null; end;
    begin perform public.chat_admin_review(k,false); raise exception 'reader review';
        exception when sqlstate 'PT403' then null; end;
    begin perform public.chat_admin_action('block',k); raise exception 'reader ban';
        exception when sqlstate 'PT403' then null; end;
    begin perform public.chat_admin_capability('00000000-0000-4000-8000-000000000092','block',true);
        raise exception 'reader self-elevation'; exception when sqlstate 'PT403' then null; end;
end;
$$;
select pg_temp.actor(1);
select public.chat_admin_capability('00000000-0000-4000-8000-000000000092','review',true);
select public.chat_admin_capability('00000000-0000-4000-8000-000000000092','block',true);
select pg_temp.actor(2);
do $$
declare
    k bigint := current_setting('t.publish')::bigint;
    rev bigint := (select revision from public.horizon_chat_feed_revision);
begin
    begin perform public.chat_admin_review(k,true); raise exception 'reviewer gained hidden action';
        exception when sqlstate 'PT403' then null; end;
    begin perform public.chat_admin_action('block',current_setting('t.own')::bigint);
        raise exception 'subordinate blocked owner'; exception when sqlstate 'PT409' then null; end;
    if not public.chat_admin_action('block',current_setting('t.legacy')::bigint)
        or (select revision from public.horizon_chat_feed_revision)<>rev then raise exception 'private ban signal'; end if;
    if not public.chat_admin_action('block',k) then raise exception 'report ban'; end if;
    if public.chat_admin_action('block',k) or (select revision from public.horizon_chat_feed_revision)<>rev+1
        or public.chat_admin_page('reports')->0->>'chat_blocked' is distinct from 'true' then
        raise exception 'ban signal, duplicate or wrong target'; end if;
    begin perform public.chat_admin_page('blocked'); raise exception 'ban implies listing';
        exception when sqlstate 'PT403' then null; end;
end;
$$;
select pg_temp.actor(3);
do $$
declare feed jsonb := public.chat_member_feed();
begin
    if public.chat_set_nickname('AdminTest3')->>'chat_blocked' is distinct from 'true'
       or public.chat_set_bio('Still reading')->>'chat_blocked' is distinct from 'true'
       or feed->'profile'->>'chat_blocked' is distinct from 'true'
       or not feed->'messages' @> '[{"body":"Ban history","chat_blocked":true},{"body":"Legacy private"}]' then
       raise exception 'blocked read or missing flag'; end if;
    begin perform public.chat_send_message('Legacy write'); raise exception 'legacy send while banned';
        exception when sqlstate 'PT403' then if sqlerrm<>'chat_blocked' then raise; end if; end;
    begin perform public.chat_send_public_message('Public write'); raise exception 'public send while banned';
        exception when sqlstate 'PT403' then if sqlerrm<>'chat_blocked' then raise; end if; end;
    begin perform horizon_chat_private.send_message('Direct write'); raise exception 'private send while banned';
        exception when sqlstate 'PT403' then null; end;
    begin perform horizon_chat_private.send_public_message('Direct public'); raise exception 'private public bypass';
        exception when sqlstate 'PT403' then null; end;
end;
$$;
reset role;
do $$
begin
    begin insert into horizon_chat_private.messages(author_id,body) values
        ('00000000-0000-4000-8000-000000000093','Direct insert'); raise exception 'insert bypass';
        exception when sqlstate 'PT403' then null; end;
    begin update horizon_chat_private.messages set author_id='00000000-0000-4000-8000-000000000094'
        where id=current_setting('t.publish')::bigint; raise exception 'changed author';
        exception when sqlstate 'PT409' then null; end;
end;
$$;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
select set_config('request.jwt.claims','{}',true);
do $$
declare
    feed jsonb := public.chat_list_public_messages(40);
    card jsonb := public.chat_get_player_card(current_setting('t.publish')::bigint);
begin
    if not feed @> '[{"body":"Ban history","chat_blocked":true}]' or feed::text like '%Legacy private%'
        or feed::text like '%user_id%' or feed::text like '%capabilities%' or feed::text like '%blocked_at%'
        or card->>'chat_blocked' is distinct from 'true' or card ?| array['user_id','is_owner','capabilities']
        or public.chat_get_player_card(current_setting('t.legacy')::bigint) is not null then
        raise exception 'guest ban status or privacy'; end if;
    begin perform public.chat_member_feed(); raise exception 'guest member feed';
        exception when insufficient_privilege then null; end;
end;
$$;
reset role;
set local role authenticated;
select pg_temp.actor(1);
do $$
declare
    k bigint := current_setting('t.publish')::bigint;
    b bigint;
    viewer uuid := '00000000-0000-4000-8000-000000000092';
begin
    if public.chat_admin_page('stats')->>'blocked'<>'2' then raise exception 'global list'; end if;
    select (x->>'id')::bigint into strict b from jsonb_array_elements(public.chat_admin_page('blocked')) x
        where x->>'nickname'='AdminTest3';
    if not public.chat_admin_review(k,true) then raise exception 'report hide'; end if;
    if not public.chat_admin_action('unblock',b) then raise exception 'unblock'; end if;
    if public.chat_admin_action('unblock',b) or not public.chat_admin_page('hidden') @> '[{"body":"Ban history"}]'
        or public.chat_list_messages()::text like '%Ban history%' then raise exception 'unblock restored hidden'; end if;
    perform public.chat_admin_capability(viewer,'reports',false);
    perform public.chat_admin_capability(viewer,'review',false);
    perform public.chat_admin_capability(viewer,'block',false);
    perform public.chat_admin_capability('00000000-0000-4000-8000-000000000093','hidden',true);
    perform public.chat_admin_capability('00000000-0000-4000-8000-000000000093','restore',true);
end;
$$;
select pg_temp.actor(2);
do $$
begin
    if public.chat_get_profile() ? 'is_admin' then raise exception 'revoked status'; end if;
    begin perform public.chat_admin_page('reports'); raise exception 'revoked read';
        exception when sqlstate 'PT403' then null; end;
    begin perform public.chat_admin_action('block',current_setting('t.own')::bigint); raise exception 'revoked mutation';
        exception when sqlstate 'PT403' then null; end;
end;
$$;
reset role;
update horizon_chat_private.profiles set last_sent_at=null where nickname='AdminTest3';
set local role authenticated;
select pg_temp.actor(3);
do $$
declare k bigint := current_setting('t.publish')::bigint;
begin
    if public.chat_member_feed()->'profile' ? 'chat_blocked'
       or public.chat_list_messages()::text like '%Ban history%'
       or not public.chat_list_messages() @> '[{"body":"Это сообщение скрыто модерацией","moderation_hidden":true}]'
       or public.chat_admin_page('hidden')::text like '%Ban history%'
       or public.chat_get_player_card(k) is not null then raise exception 'author redaction'; end if;
    begin perform public.chat_admin_action('restore',k); raise exception 'restored own hidden post';
        exception when sqlstate 'PT409' then null; end;
    perform public.chat_restore_message(k);
    if public.chat_list_messages()::text like '%Ban history%' then raise exception 'personal restore bypass'; end if;
    perform public.chat_send_public_message('Back online');
end;
$$;
select pg_temp.actor(4);
do $$
begin
    if public.chat_list_hidden()::text like '%Ban history%' or public.chat_list_messages()::text like '%модерацией%'
       or public.chat_list_public_messages(40)::text like '%Ban history%'
       or not public.chat_list_public_messages(40) @> '[{"body":"Back online"}]' then
        raise exception 'visibility after unban'; end if;
end;
$$;
select pg_temp.actor(1);
do $$
declare k bigint := current_setting('t.publish')::bigint; old_id bigint := current_setting('t.legacy')::bigint;
begin
    if not public.chat_admin_action('restore',k) then raise exception 'moderator restore'; end if;
    if public.chat_list_public_messages(40)::text like '%chat_blocked%'
       or not public.chat_list_public_messages(40) @> '[{"body":"Ban history"}]' then
       raise exception 'stale public flag'; end if;
    if not public.chat_admin_action('hide',old_id) then raise exception 'direct hide'; end if;
    if not public.chat_admin_action('restore',old_id) then raise exception 'direct restore'; end if;
    if public.chat_list_public_messages(40)::text like '%Legacy private%' then raise exception 'legacy published'; end if;
end;
$$;
reset role;
do $$
begin
    if not exists (select from horizon_chat_private.moderation_log where action='revoke')
        or not exists (select from horizon_chat_private.moderation_log where action='block')
        or not exists (select from horizon_chat_private.moderation_log where action='restore') then
        raise exception 'missing audit records'; end if;
end;
$$;
rollback;
