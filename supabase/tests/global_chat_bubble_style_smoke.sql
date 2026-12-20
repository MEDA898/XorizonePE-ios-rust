begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-4000-8000-000000000301','styleadmin@example.invalid',now()),
 ('00000000-0000-4000-8000-000000000302','styleplayer@example.invalid',now());
insert into horizon_chat_private.profiles(user_id,nickname) values
 ('00000000-0000-4000-8000-000000000301','StyleAdmin'),
 ('00000000-0000-4000-8000-000000000302','StylePlayer');
insert into horizon_chat_private.admins(user_id) values ('00000000-0000-4000-8000-000000000301');
insert into horizon_chat_private.messages(author_id,body,guest_visible) values
 ('00000000-0000-4000-8000-000000000301','style public',true),
 ('00000000-0000-4000-8000-000000000301','style private',false);

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000302',true);
do $$
begin
    begin
        perform public.chat_set_bubble_style('{"shape":"soft","fillRGB":0,"shimmerRGB":1}');
        raise exception 'ordinary user got shimmer';
    exception when sqlstate 'PT403' then null;
    end;
    begin
        perform public.chat_set_bubble_style('{"shape":"soft","fillRGB":"broken"}');
        raise exception 'invalid RGB accepted';
    exception when sqlstate 'PT400' then null;
    end;
    perform public.chat_set_bubble_style('{"shape":"soft","fillRGB":1234}');
end;
$$;

select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000301',true);
do $$
declare
    old_pixels text := replace(encode(decode(repeat('ffffffff',1024),'hex'),'base64'),E'\n','');
    hd_pixels text := replace(encode(decode(repeat('ffffffff',4096),'hex'),'base64'),E'\n','');
    photo jsonb;
begin
    if public.chat_set_bubble_style('{"shape":"orbit","fillRGB":16777215,"shimmerRGB":16777215}')
       #>> '{bubble_style,shape}' is distinct from 'orbit' then raise exception 'style not saved'; end if;
    photo:=public.chat_set_photo_hd(old_pixels,hd_pixels);
    if photo->>'custom_avatar' is distinct from old_pixels or photo->>'custom_avatar_hd' is distinct from hd_pixels then
        raise exception 'legacy and HD avatars did not coexist';
    end if;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000302',true);
do $$
begin
    if not exists (select 1 from jsonb_array_elements(public.chat_list_messages()) j
        where j->>'body'='style public' and j#>>'{bubble_style,shape}'='orbit') then
        raise exception 'member style missing';
    end if;
end;
$$;
reset role;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$
begin
    if not exists (select 1 from jsonb_array_elements(public.chat_list_public_messages()) j
        where j->>'body'='style public' and j#>>'{bubble_style,shimmerRGB}'='16777215'
          and jsonb_typeof(j->'custom_avatar_hd')='string')
       or exists (select 1 from jsonb_array_elements(public.chat_list_public_messages()) j
        where j->>'body'='style private') then raise exception 'guest style or privacy incorrect'; end if;
    if has_function_privilege(current_user,'public.chat_set_bubble_style(jsonb)','execute')
       or has_function_privilege(current_user,'public.chat_set_photo_hd(text,text)','execute') then
       raise exception 'guest can write appearance';
    end if;
end;
$$;
reset role;
delete from horizon_chat_private.admins where user_id='00000000-0000-4000-8000-000000000301';
set local role anon;
do $$
begin
    if not exists (select 1 from jsonb_array_elements(public.chat_list_public_messages()) j
        where j->>'body'='style public' and j#>>'{bubble_style,shape}'='orbit'
          and not (j->'bubble_style' ? 'shimmerRGB')) then
        raise exception 'revoked admin still has shimmer or lost regular style'; end if;
end;
$$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000301',true);
do $$
declare p jsonb := public.chat_set_avatar('off',null,false);
begin
    if p ? 'custom_avatar' or p ? 'custom_avatar_hd' then raise exception 'legacy opt-out left a photo'; end if;
end;
$$;
rollback;
