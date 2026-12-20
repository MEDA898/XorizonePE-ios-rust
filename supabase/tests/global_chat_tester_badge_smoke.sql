begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-4000-8000-000000000101','ownerbadge@example.invalid',now()),
 ('00000000-0000-4000-8000-000000000102','playerbadge@example.invalid',now());
insert into horizon_chat_private.profiles(user_id,nickname,chat_prefix) values
 ('00000000-0000-4000-8000-000000000101','OwnerBadge','Создатель'),
 ('00000000-0000-4000-8000-000000000102','PlayerBadge','Сооснователь');
insert into horizon_chat_private.owners values ('00000000-0000-4000-8000-000000000101');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000102',true);
do $$
begin
    begin
        perform public.chat_owner_set_tester('00000000-0000-4000-8000-000000000102',true);
        raise exception 'non-owner assigned cosmetic mark';
    exception when sqlstate 'PT403' then null;
    end;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000101',true);
do $$
begin
    if not public.chat_owner_set_tester('00000000-0000-4000-8000-000000000102',true) then
        raise exception 'owner did not assign';
    end if;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000102',true);
do $$
declare p jsonb := public.chat_get_profile();
begin
    if p->>'is_tester' is distinct from 'true' or p->>'prefix' is distinct from 'Сооснователь'
       or p ? 'is_admin' then raise exception 'badge replaced crown or changed permissions'; end if;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000101',true);
do $$
begin
    if not public.chat_owner_set_tester('00000000-0000-4000-8000-000000000102',false) then
        raise exception 'owner did not remove mark';
    end if;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000102',true);
do $$
begin
    if public.chat_get_profile() ? 'is_tester'
       or public.chat_get_profile()->>'prefix' is distinct from 'Сооснователь' then
        raise exception 'removal leaked into prefix';
    end if;
end;
$$;
rollback;
