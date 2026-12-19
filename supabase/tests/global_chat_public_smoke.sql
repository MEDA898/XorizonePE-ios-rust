-- Run after 202612180001 and 202612180002 in an isolated database, as owner.
begin;
insert into auth.users (id, email, email_confirmed_at)
values ('d1030981-6ba0-4b13-9103-000000000022', 'horizon-public-smoke@example.invalid', now());
insert into horizon_chat_private.profiles(user_id,nickname)
values ('d1030981-6ba0-4b13-9103-000000000022', 'PublicSmoke');
insert into horizon_chat_private.messages(author_id,body)
select 'd1030981-6ba0-4b13-9103-000000000022', 'public-message-' || n
from generate_series(1,43) n order by n;
update horizon_chat_private.messages set moderated_at = pg_catalog.clock_timestamp()
where author_id = 'd1030981-6ba0-4b13-9103-000000000022' and body = 'public-message-43';

set local role anon;
do $$
declare
    v_feed jsonb := public.chat_list_public_messages(40);
    v_row jsonb;
begin
    if jsonb_array_length(v_feed) <> 40
       or v_feed->0->>'body' <> 'public-message-42'
       or v_feed->39->>'body' <> 'public-message-3'
       or public.chat_list_public_messages() <> v_feed
       or jsonb_array_length(public.chat_list_public_messages(1)) <> 1 then
        raise exception 'incorrect newest-first guest window or moderation filter';
    end if;
    for v_row in select value from jsonb_array_elements(v_feed) loop
        if not (v_row ?& array['id','nickname','body','created_at'])
           or (select count(*) from jsonb_object_keys(v_row)) <> 4
           or v_row->>'nickname' <> 'PublicSmoke'
           or v_row->>'created_at' !~ 'Z$' then
            raise exception 'guest feed returned unexpected fields: %', v_row;
        end if;
    end loop;
    begin
        perform public.chat_list_public_messages(41);
        raise exception 'guest maximum bypassed';
    exception when sqlstate 'PT400' then null;
    end;
    begin
        perform 1 from horizon_chat_private.messages;
        raise exception 'private table directly readable';
    exception when insufficient_privilege then null;
    end;
    begin
        perform horizon_chat_private.list_messages(null,40);
        raise exception 'private signed-in feed directly accessible';
    exception when insufficient_privilege then null;
    end;
    if has_function_privilege(current_user, 'public.chat_get_profile()', 'execute')
       or has_function_privilege(current_user, 'public.chat_list_messages(bigint,integer)', 'execute')
       or has_function_privilege(current_user, 'public.chat_set_nickname(text)', 'execute')
       or has_function_privilege(current_user, 'public.chat_send_message(text)', 'execute')
       or has_function_privilege(current_user, 'public.chat_report_message(bigint,text)', 'execute')
       or has_function_privilege(current_user, 'public.chat_set_block(uuid,boolean)', 'execute')
       or has_function_privilege(current_user, 'public.chat_hide_message(bigint)', 'execute') then
        raise exception 'anon has an authenticated-only RPC grant';
    end if;
end;
$$;
rollback;
