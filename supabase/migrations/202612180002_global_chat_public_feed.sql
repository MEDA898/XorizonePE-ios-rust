-- Horizon PE: the global chat's limited read-only guest feed.
-- Applying this makes eligible existing global-room posts readable without sign-in.
-- Do not apply to a room containing posts users expected to stay behind authentication.
begin;

create function horizon_chat_private.list_public_messages(p_limit integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    v_limit integer := coalesce(p_limit, 40);
begin
    if v_limit not between 1 and 40 then
        raise sqlstate 'PT400' using message = 'chat_invalid_pagination';
    end if;
    return (
        select coalesce(pg_catalog.jsonb_agg(
            pg_catalog.jsonb_build_object(
                'id', q.id,
                'nickname', q.nickname,
                'body', q.body,
                'created_at', pg_catalog.to_char(q.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
            ) order by q.id desc
        ), '[]'::jsonb)
        from (
            select m.id, p.nickname, m.body, m.created_at
            from horizon_chat_private.messages m
            join horizon_chat_private.profiles p on p.user_id = m.author_id
            where m.moderated_at is null
            order by m.id desc
            limit v_limit
        ) q
    );
end;
$$;

create function public.chat_list_public_messages(p_limit integer default 40) returns jsonb
language sql stable security invoker set search_path = '' as $$
    select horizon_chat_private.list_public_messages(p_limit)
$$;

-- Invoker wrapper needs schema usage plus execute on this single private capability.
-- Do not add horizon_chat_private to the Data API exposed schema setting.
grant usage on schema horizon_chat_private to anon;

revoke all on function horizon_chat_private.list_public_messages(integer)
    from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.list_public_messages(integer) to anon, authenticated;

revoke all on function public.chat_list_public_messages(integer)
    from public, anon, authenticated, service_role;
grant execute on function public.chat_list_public_messages(integer) to anon, authenticated;

commit;
