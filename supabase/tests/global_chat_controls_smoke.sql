-- Only for an isolated test database after 000008. All fixtures roll back.
begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('d1030981-6ba0-4b13-9103-000000000081','author@example.invalid',now()),
 ('d1030981-6ba0-4b13-9103-000000000082','creator@example.invalid',now()),
 ('d1030981-6ba0-4b13-9103-000000000083','reviewer@example.invalid',now()),
 ('d1030981-6ba0-4b13-9103-000000000084','unverified@example.invalid',null);
insert into horizon_chat_private.profiles(user_id,nickname,chat_prefix) values
 ('d1030981-6ba0-4b13-9103-000000000081','AuthorSmoke','Тестер'),
 ('d1030981-6ba0-4b13-9103-000000000082','OwnerSmoke','Создатель'),
 ('d1030981-6ba0-4b13-9103-000000000083','ReviewerSmoke',null),
 ('d1030981-6ba0-4b13-9103-000000000084','UnverifiedSmoke','АДМИН');
insert into horizon_chat_private.admins(user_id) values
 ('d1030981-6ba0-4b13-9103-000000000083'), ('d1030981-6ba0-4b13-9103-000000000084');

set local role authenticated;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000081',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000081","role":"authenticated"}',true);
do $$
declare
    face text := repeat('/',341)||'w==';
    photo text := repeat('/',5461)||'w==';
    p jsonb;
    m jsonb;
begin
    if public.chat_get_profile()->>'avatar_mode' is distinct from 'pending' then
        raise exception 'missing first-use choice';
    end if;
    begin
        perform public.chat_set_avatar('custom','url',false);
        raise exception 'invalid avatar accepted';
    exception when sqlstate 'PT400' then null;
    end;
    p := public.chat_set_avatar('skin',face,false);
    if p->>'skin_face' is distinct from face then raise exception 'skin projection'; end if;
    p := public.chat_set_avatar('custom',photo,false);
    if p->>'custom_avatar' is distinct from photo or p->>'skin_face' is not null then
        raise exception 'custom projection'; end if;
    p := public.chat_set_avatar('skin',face,true);
    if p->>'custom_avatar' is distinct from photo then raise exception 'stale sync overwrote photo'; end if;
    p := public.chat_set_avatar('skin',face,false);
    if p ? 'custom_avatar' or p->>'skin_face' is distinct from face then raise exception 'return to skin'; end if;
    perform public.chat_set_avatar('off',null,false);
    p := public.chat_set_avatar('skin',face,true);
    if p->>'avatar_mode' is distinct from 'off' or p ? 'custom_avatar' or p->>'skin_face' is not null then
        raise exception 'stale sync undid removal'; end if;
    perform public.chat_set_avatar('custom',photo,false);
    m := public.chat_send_public_message('ReviewVisible');
    perform set_config('controls.target',m->>'id',true);
end;
$$;
reset role;
update horizon_chat_private.profiles set last_sent_at=null where nickname='AuthorSmoke';
set local role authenticated;
select set_config('controls.keep',public.chat_send_public_message('ReviewKeep')->>'id',true);
reset role;

set local role anon;
select set_config('request.jwt.claim.sub','',true);
select set_config('request.jwt.claims','{}',true);
do $$
declare
    target bigint := current_setting('controls.target')::bigint;
    card jsonb := public.chat_get_player_card(target);
begin
    if card->>'custom_avatar' is distinct from repeat('/',5461)||'w=='
       or card ?| array['user_id','email','avatar_mode']
       or not (public.chat_list_public_messages(40) @> jsonb_build_array(jsonb_build_object(
               'id',target,'custom_avatar',card->>'custom_avatar'))) then
        raise exception 'guest projection is missing or excessive'; end if;
    begin perform public.chat_admin_queue(); raise exception 'anonymous queue';
    exception when insufficient_privilege then null; end;
    begin perform public.chat_admin_review(target,true); raise exception 'anonymous moderation';
    exception when insufficient_privilege then null; end;
    begin perform public.chat_list_hidden(); raise exception 'anonymous hidden list';
    exception when insufficient_privilege then null; end;
    begin perform public.chat_list_blocked(); raise exception 'anonymous block list';
    exception when insufficient_privilege then null; end;
    begin perform public.chat_restore_message(target); raise exception 'anonymous restore';
    exception when insufficient_privilege then null; end;
    begin perform public.chat_set_avatar('off',null,false); raise exception 'anonymous avatar write';
    exception when insufficient_privilege then null; end;
end;
$$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000082',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000082","role":"authenticated","admin":true}',true);
do $$
declare
    target bigint := current_setting('controls.target')::bigint;
    author uuid := 'd1030981-6ba0-4b13-9103-000000000081';
begin
    if public.chat_get_profile() ? 'is_admin' then raise exception 'badge or spoofed claim granted role'; end if;
    begin insert into horizon_chat_private.admins values ('d1030981-6ba0-4b13-9103-000000000082');
        raise exception 'self-grant'; exception when insufficient_privilege then null; end;
    begin perform public.chat_admin_queue(); raise exception 'creator read moderation queue';
    exception when sqlstate 'PT403' then null; end;
    begin perform public.chat_admin_review(target,true); raise exception 'creator moderated';
    exception when sqlstate 'PT403' then null; end;
    begin perform horizon_chat_private.admin_review(target,true); raise exception 'private bypass';
    exception when sqlstate 'PT403' then null; end;
    if not public.chat_hide_message(target) then raise exception 'hide failed'; end if;
    if public.chat_list_hidden()->0->>'id' is distinct from target::text
       or public.chat_list_messages() @> '[{"body":"ReviewVisible"}]'::jsonb then
        raise exception 'hidden list incomplete'; end if;
    if not public.chat_set_block(author,true) then raise exception 'block failed'; end if;
    if public.chat_list_blocked()->0->>'id' is distinct from author::text
       or public.chat_list_hidden() <> '[]'::jsonb then raise exception 'blocked list'; end if;
end;
$$;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000083',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000083","role":"authenticated"}',true);
do $$
begin
    if public.chat_list_hidden() <> '[]'::jsonb or public.chat_list_blocked() <> '[]'::jsonb
       or public.chat_restore_message(current_setting('controls.target')::bigint) then
        raise exception 'cross-account reveal or restore'; end if;
end;
$$;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000082',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000082","role":"authenticated"}',true);
do $$
declare target bigint := current_setting('controls.target')::bigint;
begin
    perform public.chat_set_block('d1030981-6ba0-4b13-9103-000000000081',false);
    if not public.chat_restore_message(target) then raise exception 'own restore failed'; end if;
    if not public.chat_list_messages() @> '[{"body":"ReviewVisible"}]'::jsonb
       or public.chat_list_hidden() <> '[]'::jsonb or public.chat_list_blocked() <> '[]'::jsonb then
        raise exception 'restoration did not refresh feed'; end if;
    if not public.chat_report_message(target,'other')
       or not public.chat_report_message(current_setting('controls.keep')::bigint,'other') then
        raise exception 'missing reports'; end if;
    perform public.chat_hide_message(target);
end;
$$;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000084',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000084","role":"authenticated"}',true);
do $$
begin
    begin perform public.chat_admin_queue(); raise exception 'unconfirmed admin authorized';
    exception when sqlstate 'PT403' then null; end;
end;
$$;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000083',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000083","role":"authenticated"}',true);
do $$
declare
    q jsonb := public.chat_admin_queue();
    target bigint := current_setting('controls.target')::bigint;
    keep_id bigint := current_setting('controls.keep')::bigint;
    rev bigint := (select revision from public.horizon_chat_feed_revision);
begin
    if public.chat_get_profile()->>'is_admin' is distinct from 'true'
       or q->>'open_reports' is distinct from '2'
       or not q->'reports' @> '[{"body":"ReviewVisible"}]'::jsonb
       or public.chat_admin_queue(keep_id)->'reports'->0->>'id' is distinct from target::text then
        raise exception 'admin panel projection'; end if;
    if not public.chat_admin_review(keep_id,false) then raise exception 'dismissal failed'; end if;
    if public.chat_admin_review(keep_id,true) then raise exception 'reviewed report reopened'; end if;
    if not public.chat_admin_review(target,true) then raise exception 'hide failed'; end if;
    if (select revision from public.horizon_chat_feed_revision) <> rev+1
       or public.chat_admin_queue()->>'open_reports' is distinct from '0'
       or public.chat_list_messages() @> '[{"body":"ReviewVisible"}]'::jsonb
       or not public.chat_list_messages() @> '[{"body":"ReviewKeep"}]'::jsonb
       or public.chat_get_player_card(target) is not null then
        raise exception 'signed-in moderation or signal failed'; end if;
end;
$$;
reset role;
delete from horizon_chat_private.admins where user_id='d1030981-6ba0-4b13-9103-000000000083';
set local role authenticated;
do $$
begin
    begin perform public.chat_admin_queue(); raise exception 'revoked role read queue';
    exception when sqlstate 'PT403' then null; end;
    begin perform public.chat_admin_review(current_setting('controls.target')::bigint,true);
        raise exception 'revoked role moderation'; exception when sqlstate 'PT403' then null; end;
end;
$$;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000082',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000082","role":"authenticated"}',true);
do $$
begin
    if public.chat_list_hidden() <> '[]'::jsonb then raise exception 'hidden list bypass'; end if;
    perform public.chat_restore_message(current_setting('controls.target')::bigint);
    if public.chat_list_messages() @> '[{"body":"ReviewVisible"}]'::jsonb then
        raise exception 'viewer undid global moderation'; end if;
end;
$$;
reset role;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
select set_config('request.jwt.claims','{}',true);
do $$
begin
    if public.chat_list_public_messages(40) @> '[{"body":"ReviewVisible"}]'::jsonb
       or not public.chat_list_public_messages(40) @> '[{"body":"ReviewKeep"}]'::jsonb
       or public.chat_get_player_card(current_setting('controls.target')::bigint) is not null then
        raise exception 'guest moderation failed'; end if;
end;
$$;
rollback;
