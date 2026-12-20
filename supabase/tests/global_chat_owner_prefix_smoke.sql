begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-4000-8000-000000000111','ownerprefix@example.invalid',now()),
 ('00000000-0000-4000-8000-000000000112','playerprefix@example.invalid',now());
insert into horizon_chat_private.profiles(user_id,nickname,chat_prefix,is_tester) values
 ('00000000-0000-4000-8000-000000000111','OwnerPrefix','Создатель',false),
 ('00000000-0000-4000-8000-000000000112','PlayerPrefix','Тестер',false);
insert into horizon_chat_private.owners values ('00000000-0000-4000-8000-000000000111');

do $$
begin
    if has_function_privilege('anon','public.chat_owner_set_prefix(uuid,text)','EXECUTE') then
        raise exception 'anon has EXECUTE';
    end if;
end;
$$;

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000112',true);
do $$
begin
    begin
        perform public.chat_owner_set_prefix('00000000-0000-4000-8000-000000000112','Создатель');
        raise exception 'non-owner assigned a crown';
    exception when sqlstate 'PT403' then null;
    end;
end;
$$;

select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000111',true);
do $$
declare
    v_target uuid := '00000000-0000-4000-8000-000000000112';
    v_prefix text;
    v_person jsonb;
begin
    foreach v_prefix in array array['Создатель','Сооснователь','Тестер'] loop
        if not public.chat_owner_set_prefix(v_target,v_prefix) then raise exception 'assignment failed'; end if;
        v_person := public.chat_admin_people('PlayerPrefix',null,false)->0;
        if v_person->>'prefix' is distinct from v_prefix
           or v_person->'is_tester' is distinct from 'true'::jsonb
           or v_person->'capabilities' is distinct from '[]'::jsonb then
            raise exception 'badge lost or privilege changed';
        end if;
    end loop;
    if public.chat_owner_set_prefix(v_target,'Тестер') then raise exception 'wrong no-op'; end if;
    begin
        perform public.chat_owner_set_prefix(v_target,'Админ');
        raise exception 'admin label accepted';
    exception when sqlstate 'PT400' then null;
    end;
    if not public.chat_owner_set_prefix(v_target,null) then raise exception 'clear failed'; end if;
end;
$$;

select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000112',true);
do $$
declare p jsonb := public.chat_get_profile();
begin
    if p->>'prefix' is not null or p->>'is_tester' is distinct from 'true' or p ? 'is_admin' then
        raise exception 'existing appearance or rights changed';
    end if;
end;
$$;
rollback;
