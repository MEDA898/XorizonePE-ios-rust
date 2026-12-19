-- Run after 000004 in an isolated database, as owner. Fixtures are rolled back.
begin;
insert into auth.users (id,email,email_confirmed_at) values
 ('d1030981-6ba0-4b13-9103-000000000044','horizon-facet-a@example.invalid',now()),
 ('d1030981-6ba0-4b13-9103-000000000045','horizon-facet-b@example.invalid',now()),
 ('d1030981-6ba0-4b13-9103-000000000046','horizon-facet-c@example.invalid',null);
set local role authenticated;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000046',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000046","role":"authenticated"}',true);
do $$
begin
    begin
        perform public.chat_set_bio('not allowed');
        raise exception 'unconfirmed account edited bio';
    exception when sqlstate 'PT403' then null;
    end;
end;
$$;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000044',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000044","role":"authenticated"}',true);
do $$
declare v_skin text := repeat('A',342) || '==';
        m jsonb;
begin
    perform public.chat_set_nickname('FacetFirst');
    m := public.chat_get_profile();
    if m->>'bio' is not null or m->>'skin_face' is not null then
        raise exception 'facets not opt-in';
    end if;
    begin
        perform public.chat_set_skin_face(repeat('A',341)||'B==');
        raise exception 'noncanonical base64 accepted';
    exception when sqlstate 'PT400' then null;
    end;
    begin
        perform public.chat_set_skin_face(repeat('A',340)||E'\nA==');
        raise exception 'newline accepted';
    exception when sqlstate 'PT400' then null;
    end;
    begin
        perform public.chat_set_bio(repeat('я',161));
        raise exception 'oversize bio accepted';
    exception when sqlstate 'PT400' then null;
    end;
    begin
        perform public.chat_set_bio(U&'text\202E');
        raise exception 'bidi control accepted';
    exception when sqlstate 'PT400' then null;
    end;
    begin
        perform public.chat_set_bio(E'hey\nline');
        raise exception 'control accepted';
    exception when sqlstate 'PT400' then null;
    end;
    m := public.chat_set_skin_face(v_skin);
    if m->>'skin_face' is distinct from v_skin then raise exception 'valid skin not written'; end if;
    m := public.chat_set_bio('  Тест <plain>  ');
    if m->>'bio' is distinct from 'Тест <plain>' then raise exception 'bio not kept verbatim'; end if;
    begin
        perform public.chat_set_bio('another bio');
        raise exception 'bio cooldown bypassed';
    exception when sqlstate 'PT429' then null;
    end;
    m := public.chat_send_message('facets-smoke visible');
    if m->>'skin_face' is distinct from v_skin or m ? 'bio' then
        raise exception 'invalid send response facet shape';
    end if;
    perform set_config('chat_test.facets_id',m->>'id',true);
end;
$$;
reset role;

-- Put a visible old message outside the guest window, plus a moderator-hidden message.
insert into horizon_chat_private.messages(author_id,body)
values ('d1030981-6ba0-4b13-9103-000000000044','facets-smoke old');
select set_config('chat_test.facets_old_id',max(id)::text,true) from horizon_chat_private.messages;
insert into horizon_chat_private.messages(author_id,body)
select 'd1030981-6ba0-4b13-9103-000000000044','facets-smoke fill-'||n
from generate_series(1,40) n;
insert into horizon_chat_private.messages(author_id,body,moderated_at)
values ('d1030981-6ba0-4b13-9103-000000000044','facets-smoke hidden',now());
select set_config('chat_test.facets_hidden_id',max(id)::text,true) from horizon_chat_private.messages;
select set_config('request.jwt.claim.sub','',true);
select set_config('request.jwt.claims','{}',true);
set local role anon;
do $$
declare m jsonb := public.chat_list_public_messages(1)->0;
begin
    if m->>'skin_face' is distinct from (repeat('A',342)||'==') or m ? 'bio' or m ? 'user_id' then
        raise exception 'guest feed shape wrong';
    end if;
    m := public.chat_get_player_card((m->>'id')::bigint);
    if m->>'bio' is distinct from 'Тест <plain>' or m->>'nickname' is distinct from 'FacetFirst'
       or m ? 'user_id' or m ? 'email' or (select count(*) from jsonb_object_keys(m)) <> 4 then
        raise exception 'guest player card shape wrong';
    end if;
    if public.chat_get_player_card(current_setting('chat_test.facets_old_id')::bigint) is not null
       or public.chat_get_player_card(current_setting('chat_test.facets_hidden_id')::bigint) is not null then
        raise exception 'guest viewing old/hidden card';
    end if;
    if has_function_privilege(current_user,'public.chat_set_bio(text)','execute')
       or has_function_privilege(current_user,'public.chat_set_skin_face(text)','execute') then
        raise exception 'guest has facet mutation permission';
    end if;
end;
$$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000045',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000045","role":"authenticated"}',true);
do $$
declare v_id bigint := current_setting('chat_test.facets_old_id')::bigint;
        m jsonb;
begin
    perform public.chat_set_nickname('FacetSecond');
    m := public.chat_get_player_card(v_id);
    if m->>'bio' is distinct from 'Тест <plain>' then raise exception 'signed visible history inaccessible'; end if;
    m := public.chat_set_bio('Second account');
    if m->>'user_id' is distinct from 'd1030981-6ba0-4b13-9103-000000000045' then raise exception 'wrong actor edited'; end if;
    if public.chat_get_player_card(v_id)->>'bio' is distinct from 'Тест <plain>' then raise exception 'cross-account bio change'; end if;
    perform public.chat_set_block('d1030981-6ba0-4b13-9103-000000000044',true);
    if public.chat_get_player_card(v_id) is not null then raise exception 'blocked card visible'; end if;
    perform public.chat_set_block('d1030981-6ba0-4b13-9103-000000000044',false);
    perform public.chat_hide_message(v_id);
    if public.chat_get_player_card(v_id) is not null then raise exception 'personally hidden card visible'; end if;
end;
$$;

select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000044',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000044","role":"authenticated"}',true);
do $$
declare m jsonb;
begin
    perform public.chat_set_bio(null);
    m := public.chat_set_skin_face(null);
    if m->>'bio' is not null or m->>'skin_face' is not null then raise exception 'privacy clear failed'; end if;
end;
$$;
rollback;
