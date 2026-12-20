begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-4000-8000-000000000501','social-a@example.invalid',now()),
 ('00000000-0000-4000-8000-000000000502','social-b@example.invalid',now()),
 ('00000000-0000-4000-8000-000000000503','social-c@example.invalid',now());
insert into horizon_chat_private.profiles(user_id,nickname) values
 ('00000000-0000-4000-8000-000000000501','SocialAlpha'),
 ('00000000-0000-4000-8000-000000000502','SocialBravo'),
 ('00000000-0000-4000-8000-000000000503','SocialCharlie');
insert into horizon_chat_private.owners values ('00000000-0000-4000-8000-000000000503');

set local role anon;
do $$
begin
    if has_function_privilege(current_user,'public.chat_social(text,uuid,text,bigint,text)','execute') then
       raise exception 'guest social authorization'; end if;
end;
$$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000501',true);
do $$
declare b uuid:='00000000-0000-4000-8000-000000000502'; p jsonb;
begin
    p:=public.chat_social('send',b,'private-only-social-marker');
    if p->>'body' is distinct from 'private-only-social-marker' then raise exception 'default no-friend DM failed'; end if;
    perform public.chat_social('friend',b);
    begin
        perform public.chat_social('invite_send',b,'opaqueRefABCDEFGHIJKLMNOP',null,'world');
        raise exception 'pending friend sent invite';
    exception when sqlstate 'PT403' then null; end;
end;
$$;

select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000502',true);
do $$
declare a uuid:='00000000-0000-4000-8000-000000000501';
begin
    if public.chat_social('history',a)->0->>'body' is distinct from 'private-only-social-marker' then
        raise exception 'recipient cannot read private message'; end if;
    perform public.chat_social('policy',null,'nobody');
    perform public.chat_social('send',a,'existing thread after privacy change');
    if not (public.chat_social('friend_answer',a,null,null,'accepted'))::boolean then
        raise exception 'friend acceptance failed'; end if;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000501',true);
do $$
declare b uuid:='00000000-0000-4000-8000-000000000502'; outgoing jsonb;
begin
    perform public.chat_social('send',b,'existing incoming still open');
    outgoing:=public.chat_social('invite_send',b,'opaqueRefABCDEFGHIJKLMNOP',null,'world');
    if outgoing->>'state' is distinct from 'pending' then raise exception 'accepted friend cannot invite'; end if;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000503',true);
do $$
declare a uuid:='00000000-0000-4000-8000-000000000501';
        b uuid:='00000000-0000-4000-8000-000000000502';
begin
    if public.chat_social('history',a)::text like '%private-only-social-marker%'
       or public.chat_list_messages()::text like '%private-only-social-marker%'
       or public.chat_member_feed()::text like '%private-only-social-marker%'
       or public.chat_list_public_messages()::text like '%private-only-social-marker%'
       or public.chat_admin_page('reports',null)::text like '%private-only-social-marker%'
       or public.chat_social('snapshot')::text like '%opaqueRef%' then
       raise exception 'third party or admin got social data'; end if;
    begin
       perform public.chat_social('send',b,'new thread blocked by privacy');
       raise exception 'nobody preference bypass';
    exception when sqlstate 'PT403' then null; end;
    begin
       perform public.chat_social('invite_answer',null,null,1,'accepted');
       raise exception 'non-recipient answered invite';
    exception when sqlstate 'PT409' then null; end;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000502',true);
do $$
declare s jsonb:=public.chat_social('snapshot'); invitation bigint; answer jsonb;
begin
    invitation:=(s->'invites'->0->>'id')::bigint;
    if s::text like '%opaqueRef%' or (s->'invites'->0->>'remaining')::integer not between 1 and 60 then
        raise exception 'invite leaked target or TTL invalid'; end if;
    answer:=public.chat_social('invite_answer',null,null,invitation,'accepted');
    if answer->>'reference' is distinct from 'opaqueRefABCDEFGHIJKLMNOP'
        or answer->>'state' is distinct from 'accepted' then raise exception 'valid invite failed'; end if;
    perform public.chat_social('policy',null,'friends');
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000501',true);
do $$
declare b uuid:='00000000-0000-4000-8000-000000000502';
begin
    if public.chat_social('snapshot')#>>'{invites,0,state}' is distinct from 'accepted' then
        raise exception 'sender did not receive response'; end if;
    perform public.chat_social('invite_send',b,'differentRefABCDEFGHIJKLMNOP',null,'server');
end;
$$;
reset role;
do $$
begin
    if exists (select 1 from horizon_chat_private.social_invites where expires_at-created_at<>interval '60 seconds') then
        raise exception 'invite TTL not exact'; end if;
end;
$$;
update horizon_chat_private.social_invites set expires_at=now()-interval '1 second' where state='pending';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000502',true);
do $$
declare a uuid:='00000000-0000-4000-8000-000000000501';
begin
    if jsonb_array_length(public.chat_social('snapshot')->'invites')<>0 then
        raise exception 'expired invite shown'; end if;
    begin
        perform public.chat_social('invite_answer',null,null,2,'accepted');
        raise exception 'expired invite accepted';
    exception when sqlstate 'PT409' then null; end;
    perform public.chat_set_block(a,true);
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000501',true);
do $$
declare b uuid:='00000000-0000-4000-8000-000000000502';
begin
    begin
        perform public.chat_social('send',b,'blocked sender unexpectedly sent');
        raise exception 'recipient block bypassed';
    exception when sqlstate 'PT403' then null; end;
    begin
        perform public.chat_social('history',b);
        raise exception 'blocked history exposed';
    exception when sqlstate 'PT403' then null; end;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000503',true);
do $$
declare b uuid:='00000000-0000-4000-8000-000000000502';
begin
    begin
        perform public.chat_social('send',b,'new thread, non-friend');
        raise exception 'friends preference bypass';
    exception when sqlstate 'PT403' then null; end;
end;
$$;
rollback;
