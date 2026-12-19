-- Run after 000003 in an isolated database, as owner. No fixtures survive.
begin;
insert into auth.users (id, email, email_confirmed_at) values
 ('d1030981-6ba0-4b13-9103-000000000033', 'horizon-badge-a@example.invalid', now()),
 ('d1030981-6ba0-4b13-9103-000000000034', 'horizon-badge-b@example.invalid', now());

set local role authenticated;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000033',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000033","role":"authenticated"}',true);
do $$
declare m jsonb;
begin
    perform public.chat_set_nickname('PrefixSmoke');
    m := public.chat_send_message('prefix-smoke history');
    if not (m ? 'prefix') or m->>'prefix' is not null then raise exception 'unassigned badge must be null'; end if;
    perform set_config('chat_test.prefix_first_id', m->>'id', true);
    begin
        update horizon_chat_private.profiles set chat_prefix = 'АДМИН'
        where user_id = 'd1030981-6ba0-4b13-9103-000000000033';
        raise exception 'authenticated assigned own badge';
    exception when insufficient_privilege then null;
    end;
    if to_regprocedure('public.chat_send_message(text,text)') is not null or
       to_regprocedure('public.chat_set_nickname(text,text)') is not null then
        raise exception 'public badge spoof overload';
    end if;
end;
$$;
reset role;

update horizon_chat_private.profiles
set chat_prefix = 'АДМИН', nickname_changed_at = now() - interval '25 hours', last_sent_at = null
where user_id = 'd1030981-6ba0-4b13-9103-000000000033';
do $$
begin
    begin
        update horizon_chat_private.profiles set chat_prefix = '<fake badge>'
        where user_id = 'd1030981-6ba0-4b13-9103-000000000033';
        raise exception 'invalid badge accepted';
    exception when check_violation then null;
    end;
end;
$$;
set local role anon;
do $$
declare m jsonb;
begin
    m := public.chat_list_public_messages(1)->0;
    if (m->>'prefix') is distinct from 'АДМИН' or m ? 'user_id'
       or m ? 'email' or m ? 'author_id' or m ? 'chat_prefix' then
        raise exception 'bad guest badge payload: %', m;
    end if;
    begin
        update horizon_chat_private.profiles set chat_prefix = null;
        raise exception 'guest edited badge';
    exception when insufficient_privilege then null;
    end;
end;
$$;
reset role;

set local role authenticated;
do $$
declare m jsonb;
        first_id bigint := current_setting('chat_test.prefix_first_id')::bigint;
begin
    perform public.chat_set_nickname('PrefixRenamed');
    m := public.chat_send_message('prefix-smoke after assignment');
    if m->>'prefix' is distinct from 'АДМИН' or m->>'nickname' is distinct from 'PrefixRenamed' then
        raise exception 'manual nickname edit changed badge or send lost badge: %', m;
    end if;
    m := public.chat_list_messages((m->>'id')::bigint,1)->0;
    if (m->>'id')::bigint is distinct from first_id or m->>'prefix' is distinct from 'АДМИН' then
        raise exception 'authenticated history has wrong badge: %', m;
    end if;
end;
$$;
reset role;

update horizon_chat_private.profiles set chat_prefix = null
where user_id = 'd1030981-6ba0-4b13-9103-000000000033';
set local role anon;
do $$
declare m jsonb := public.chat_list_public_messages(1)->0;
begin
    if not (m ? 'prefix') or m->>'prefix' is not null then raise exception 'badge removal failed: %', m; end if;
end;
$$;
rollback;
