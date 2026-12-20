begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-4000-8000-000000000161','decor-owner@example.invalid',now()),
 ('00000000-0000-4000-8000-000000000162','decor-staff@example.invalid',now());
insert into horizon_chat_private.profiles(user_id,nickname,chat_prefix,is_tester) values
 ('00000000-0000-4000-8000-000000000161','DecorOwner','Создатель',false),
 ('00000000-0000-4000-8000-000000000162','DecorStaff','Создатель',true);
insert into horizon_chat_private.owners values ('00000000-0000-4000-8000-000000000161');
insert into horizon_chat_private.admins(user_id,capabilities) values
 ('00000000-0000-4000-8000-000000000162',array['stats']);

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000162',true);
do $$
begin
    begin
        perform public.chat_owner_set_decorations('00000000-0000-4000-8000-000000000162',null,false,false);
        raise exception 'staff changed decorations';
    exception when sqlstate 'PT403' then null;
    end;
end;
$$;

select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000161',true);
do $$
declare
    target uuid := '00000000-0000-4000-8000-000000000162';
    person jsonb;
begin
    if not public.chat_owner_set_decorations(target,null,false,true) then raise exception 'tester removal failed'; end if;
    person := public.chat_admin_people('DecorStaff',null,false)->0;
    if person->>'prefix' is distinct from 'Создатель' or person->>'is_tester' is distinct from 'false' then
        raise exception 'independent tester removal changed crown';
    end if;

    if not public.chat_owner_set_decorations(target,'Сооснователь',true,false) then raise exception 'pair save failed'; end if;
    person := public.chat_admin_people('DecorStaff',null,false)->0;
    if person->>'prefix' is distinct from 'Сооснователь' or person->>'is_tester' is distinct from 'true'
       or person->'capabilities' is distinct from '["stats"]'::jsonb then
        raise exception 'pair save failed or changed permissions';
    end if;
    begin
        perform public.chat_owner_set_decorations(target,'Админ',true,false);
        raise exception 'accepted decorative administrator';
    exception when sqlstate 'PT400' then null;
    end;
    if public.chat_owner_set_decorations(target,'Сооснователь',true,false) then raise exception 'no-op changed row'; end if;
end;
$$;
rollback;
