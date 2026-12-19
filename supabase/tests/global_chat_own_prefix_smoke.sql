-- Run after 000005 in an isolated database, as owner. All fixtures roll back.
begin;
insert into auth.users (id, email, email_confirmed_at) values
 ('d1030981-6ba0-4b13-9103-000000000051', 'horizon-chat-profile-a@example.invalid', now()),
 ('d1030981-6ba0-4b13-9103-000000000052', 'horizon-chat-profile-b@example.invalid', now()),
 ('d1030981-6ba0-4b13-9103-000000000053', 'horizon-chat-profile-c@example.invalid', null);
insert into horizon_chat_private.profiles (user_id,nickname,chat_prefix,nickname_changed_at) values
 ('d1030981-6ba0-4b13-9103-000000000051','ProfileSmokeA','АДМИН', now()-interval '25 hours'),
 ('d1030981-6ba0-4b13-9103-000000000052','ProfileSmokeB','HELPER', now()-interval '25 hours');

set local role anon;
do $$
begin
    begin
        perform public.chat_get_profile();
        raise exception 'anonymous own profile read succeeded';
    exception when insufficient_privilege then null;
    end;
    begin
        perform horizon_chat_private.get_profile();
        raise exception 'anonymous private profile read succeeded';
    exception when insufficient_privilege then null;
    end;
end;
$$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000053',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000053","role":"authenticated"}',true);
do $$
begin
    begin
        perform public.chat_get_profile();
        raise exception 'unconfirmed own profile read succeeded';
    exception when sqlstate 'PT403' then null;
    end;
end;
$$;

select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000051',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000051","role":"authenticated"}',true);
do $$
declare
    v_uid text := 'd1030981-6ba0-4b13-9103-000000000051';
    p jsonb := public.chat_get_profile();
    m jsonb;
begin
    if p->>'prefix' is distinct from 'АДМИН' or p->>'user_id' is distinct from v_uid
       or p->>'nickname' is distinct from 'ProfileSmokeA' or p ? 'email'
       or not (p ?& array['skin_face','bio']) then raise exception 'incorrect own projection: %', p; end if;
    p := public.chat_set_nickname('ProfileRenameA');
    if p->>'prefix' is distinct from 'АДМИН' or p->>'nickname' is distinct from 'ProfileRenameA'
       then raise exception 'rename lost badge'; end if;
    p := public.chat_set_skin_face(repeat('A',342)||'==');
    if p->>'prefix' is distinct from 'АДМИН' then raise exception 'skin edit lost badge'; end if;
    p := public.chat_set_bio('Smoke test text');
    if p->>'prefix' is distinct from 'АДМИН' then raise exception 'bio edit lost badge'; end if;
    m := public.chat_send_message('profile badge smoke');
    if m->>'prefix' is distinct from 'АДМИН' or m->>'user_id' is distinct from v_uid
       then raise exception 'old chat send projection regressed'; end if;
    begin
        update horizon_chat_private.profiles set chat_prefix = 'ADMIN';
        raise exception 'ordinary account successfully changed protected badges';
    exception when insufficient_privilege then null;
    end;
    if to_regprocedure('public.chat_get_profile(uuid)') is not null then
        raise exception 'profile can be queried by other UUID';
    end if;
end;
$$;

select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000052',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000052","role":"authenticated"}',true);
do $$
declare p jsonb := public.chat_get_profile();
begin
    if p->>'prefix' is distinct from 'HELPER'
       or p->>'user_id' is distinct from 'd1030981-6ba0-4b13-9103-000000000052'
       then raise exception 'wrong account profile projection: %', p; end if;
end;
$$;
reset role;

update horizon_chat_private.profiles set chat_prefix = null
where user_id = 'd1030981-6ba0-4b13-9103-000000000051';
set local role authenticated;
select set_config('request.jwt.claim.sub','d1030981-6ba0-4b13-9103-000000000051',true);
select set_config('request.jwt.claims','{"sub":"d1030981-6ba0-4b13-9103-000000000051","role":"authenticated"}',true);
do $$
declare p jsonb := public.chat_get_profile();
begin
    if not (p ? 'prefix') or p->>'prefix' is not null then raise exception 'owner removal not reflected: %', p; end if;
end;
$$;
rollback;
