-- Run after migration in an isolated Supabase database as postgres. All fixtures are rolled back.
begin;
insert into auth.users (id, email, email_confirmed_at) values
 ('d1030981-6ba0-4b13-9103-000000000001', 'horizon-chat-a@example.invalid', now()),
 ('d1030981-6ba0-4b13-9103-000000000002', 'horizon-chat-b@example.invalid', now()),
 ('d1030981-6ba0-4b13-9103-000000000003', 'horizon-chat-c@example.invalid', null);

set local role anon;
do $$
begin
    begin
        perform public.chat_get_profile();
        raise exception 'anonymous RPC unexpectedly accessible';
    exception when insufficient_privilege then null;
    end;
end;
$$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd1030981-6ba0-4b13-9103-000000000003', true);
select set_config('request.jwt.claims', '{"sub":"d1030981-6ba0-4b13-9103-000000000003","role":"authenticated"}', true);
do $$
begin
    begin
        perform public.chat_get_profile();
        raise exception 'unconfirmed account accepted';
    exception when sqlstate 'PT403' then null;
    end;
end;
$$;

select set_config('request.jwt.claim.sub', 'd1030981-6ba0-4b13-9103-000000000001', true);
select set_config('request.jwt.claims', '{"sub":"d1030981-6ba0-4b13-9103-000000000001","role":"authenticated","is_anonymous":true}', true);
do $$
begin
    begin
        perform public.chat_get_profile();
        raise exception 'anonymous Supabase account accepted';
    exception when sqlstate 'PT403' then null;
    end;
end;
$$;
select set_config('request.jwt.claims', '{"sub":"d1030981-6ba0-4b13-9103-000000000001","role":"authenticated"}', true);
do $$
declare v_msg jsonb;
begin
    if public.chat_get_profile() is not null then raise exception 'new account already had profile'; end if;
    begin
        perform public.chat_send_message('no nickname');
        raise exception 'profile requirement bypassed';
    exception when sqlstate 'PT409' then null;
    end;
    perform public.chat_set_nickname('ОрБиТа');
    begin
        perform public.chat_set_nickname('change_now');
        raise exception 'nickname cooldown bypassed';
    exception when sqlstate 'PT429' then null;
    end;
    begin
        perform public.chat_send_message(repeat('x', 501));
        raise exception '500 character limit bypassed';
    exception when sqlstate 'PT400' then null;
    end;
    v_msg := public.chat_send_message('Привет, Horizon PE!');
    if v_msg->>'nickname' <> 'ОрБиТа'
       or v_msg->>'user_id' <> 'd1030981-6ba0-4b13-9103-000000000001'
       or v_msg ? 'email' or v_msg->>'created_at' !~ 'Z$' then
        raise exception 'unexpected public fields: %', v_msg;
    end if;
    perform set_config('chat_test.a_message_id', v_msg->>'id', true);
    begin
        perform public.chat_send_message('too soon');
        raise exception 'send cooldown bypassed';
    exception when sqlstate 'PT429' then null;
    end;
    begin
        perform 1 from horizon_chat_private.messages;
        raise exception 'private table access bypassed';
    exception when insufficient_privilege then null;
    end;
    begin
        perform horizon_chat_private.require_actor();
        raise exception 'private helper execute bypassed';
    exception when insufficient_privilege then null;
    end;
end;
$$;

select set_config('request.jwt.claim.sub', 'd1030981-6ba0-4b13-9103-000000000002', true);
select set_config('request.jwt.claims', '{"sub":"d1030981-6ba0-4b13-9103-000000000002","role":"authenticated"}', true);
do $$
declare v_id bigint := current_setting('chat_test.a_message_id')::bigint;
        v_author uuid := 'd1030981-6ba0-4b13-9103-000000000001';
        v_key jsonb := jsonb_build_array(jsonb_build_object('id', v_id));
begin
    begin
        perform public.chat_set_nickname('орбита');
        raise exception 'case insensitive nickname conflict bypassed';
    exception when sqlstate 'PT409' then null;
    end;
    perform public.chat_set_nickname('Beta_12');
    if not (public.chat_list_messages(null, 100) @> v_key) then raise exception 'message not shared'; end if;
    if public.chat_list_messages(v_id, 100) @> v_key then raise exception 'cursor is not exclusive'; end if;
    if not public.chat_report_message(v_id, 'Test report') then raise exception 'report rejected'; end if;
    if not public.chat_report_message(v_id, 'Duplicate') then raise exception 'report not idempotent'; end if;
    if not public.chat_set_block(v_author, true) then raise exception 'block write failed'; end if;
    if public.chat_list_messages(null, 100) @> v_key then raise exception 'blocked message remained visible'; end if;
    if not public.chat_set_block(v_author, false) then raise exception 'unblock write failed'; end if;
    if not (public.chat_list_messages(null, 100) @> v_key) then raise exception 'unblocked message still hidden'; end if;
    if not public.chat_hide_message(v_id) then raise exception 'hide write failed'; end if;
    if public.chat_list_messages(null, 100) @> v_key then raise exception 'personal hide not applied'; end if;
end;
$$;
reset role;

do $$
begin
    if (select count(*) from horizon_chat_private.reports where message_id = current_setting('chat_test.a_message_id')::bigint) <> 1 then
        raise exception 'duplicate/missing reports';
    end if;
end;
$$;
update horizon_chat_private.messages set moderated_at = pg_catalog.clock_timestamp()
where id = current_setting('chat_test.a_message_id')::bigint;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd1030981-6ba0-4b13-9103-000000000001', true);
select set_config('request.jwt.claims', '{"sub":"d1030981-6ba0-4b13-9103-000000000001","role":"authenticated"}', true);
do $$
begin
    if public.chat_list_messages(null, 100) @>
       jsonb_build_array(jsonb_build_object('id', current_setting('chat_test.a_message_id')::bigint)) then
        raise exception 'moderator hide not applied globally';
    end if;
end;
$$;
rollback;
