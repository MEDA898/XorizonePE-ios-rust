-- Run after the atomic bundle in the same isolated database as the fixture.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000062',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000062","role":"authenticated"}',true);
select public.chat_set_nickname('CutoverBeta');
do $$
declare m jsonb;
begin
    m := public.chat_send_message('Legacy client after cutoff');
    perform set_config('cut.legacy_id',m->>'id',true);
    if not (public.chat_list_messages(null,40) @> jsonb_build_array(jsonb_build_object('body','Precutover authenticated only'))) then
        raise exception 'old history inaccessible to authenticated accounts';
    end if;
    if public.chat_list_public_messages(40) <> '[]'::jsonb then
        raise exception 'legacy sends were published to guests';
    end if;
    begin
        perform public.chat_send_public_message('rate limit check');
        raise exception 'public send evades shared send rate limit';
    exception when sqlstate 'PT429' then null;
    end;
end;
$$;
reset role;

update horizon_chat_private.profiles set last_sent_at = null where nickname = 'CutoverBeta';
set local role authenticated;
do $$
declare m jsonb := public.chat_send_public_message('Explicit public post');
begin
    perform set_config('cut.public_id',m->>'id',true);
    if m->>'user_id' is distinct from 'd1030981-6ba0-4b13-9103-000000000062' then
        raise exception 'bad explicit public write author';
    end if;
end;
$$;
reset role;
select set_config('cut.old_id',id::text,true) from horizon_chat_private.messages where body = 'Precutover authenticated only';
select set_config('request.jwt.claim.sub','',true);
select set_config('request.jwt.claims','{}',true);
set local role anon;
do $$
declare
    v_feed jsonb := public.chat_list_public_messages(40);
    v_card jsonb := public.chat_get_player_card(current_setting('cut.public_id')::bigint);
begin
    if jsonb_array_length(v_feed) <> 1 or v_feed->0->>'body' is distinct from 'Explicit public post'
       or v_feed->0 ? 'user_id' or v_feed->0 ? 'guest_visible' then
        raise exception 'guest feed exposed a nonpublic message or metadata: %',v_feed;
    end if;
    if v_card->>'nickname' is distinct from 'CutoverBeta' or v_card ? 'user_id' or v_card ? 'email' then
        raise exception 'missing or overexposed public card';
    end if;
    if public.chat_get_player_card(current_setting('cut.old_id')::bigint) is not null
       or public.chat_get_player_card(current_setting('cut.legacy_id')::bigint) is not null then
        raise exception 'guest card lookup leaked private-history posts';
    end if;
    begin
        perform public.chat_send_public_message('guest spoof');
        raise exception 'guest published a message';
    exception when insufficient_privilege then null;
    end;
    begin
        select 1 from horizon_chat_private.public_cutover;
        raise exception 'guest can read private cutover table';
    exception when insufficient_privilege then null;
    end;
end;
$$;
reset role;

update horizon_chat_private.messages set moderated_at = pg_catalog.clock_timestamp()
where id = current_setting('cut.public_id')::bigint;
set local role anon;
do $$
begin
    if public.chat_list_public_messages(40) <> '[]'::jsonb
       or public.chat_get_player_card(current_setting('cut.public_id')::bigint) is not null then
        raise exception 'moderator hide not applied to guest list/card';
    end if;
end;
$$;
rollback;
