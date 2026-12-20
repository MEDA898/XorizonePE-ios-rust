-- Additive to 013 and 015. No changes to private message authorization or existing routes.
begin;
create function horizon_chat_private.dm_appearance(p_uid uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$
    with author as materialized (
        select p.nickname,p.chat_prefix,horizon_chat_private.appearance(p.user_id,null) as style
        from horizon_chat_private.profiles p where p.user_id=p_uid
    )
    select pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
        'nickname',nickname,'prefix',chat_prefix,'is_admin',style->'is_admin',
        'is_tester',style->'is_tester','bubble_style',style->'bubble_style')) from author
$$;
revoke all on function horizon_chat_private.dm_appearance(uuid) from public,anon,authenticated,service_role;

create function public.chat_social_history_styled(p_peer uuid,p_before_id bigint default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_rows jsonb;
begin
    -- Authorize and read with the original authenticated caller before looking up decorations.
    v_rows:=public.chat_social('history',p_peer,null,p_before_id,null);
    if pg_catalog.jsonb_array_length(v_rows)=0 then
        return pg_catalog.jsonb_build_object('messages',v_rows);
    end if;
    return pg_catalog.jsonb_build_object('messages',v_rows,
        'mine',horizon_chat_private.dm_appearance(v_uid),
        'peer',horizon_chat_private.dm_appearance(p_peer));
end;
$$;
revoke all on function public.chat_social_history_styled(uuid,bigint) from public,anon,authenticated,service_role;
grant execute on function public.chat_social_history_styled(uuid,bigint) to authenticated;
notify pgrst,'reload schema';
commit;
