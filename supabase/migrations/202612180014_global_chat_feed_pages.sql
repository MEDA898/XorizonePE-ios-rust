begin;
create function horizon_chat_private.package_feed_page(p_rows jsonb) returns jsonb
language sql immutable security invoker set search_path = '' as $$
    with visible as (
        select j, (j->>'id')::bigint id, j->>'custom_avatar_hd' pixels
        from pg_catalog.jsonb_array_elements(p_rows) with ordinality as x(j,n) where n<=12
    ), marked as (
        select *, min(id) over (partition by pixels) avatar_ref from visible
    )
    select pg_catalog.jsonb_build_object(
        'messages',coalesce(pg_catalog.jsonb_agg(j-'custom_avatar_hd' order by id desc),'[]'::jsonb),
        'avatars',coalesce(pg_catalog.jsonb_object_agg(avatar_ref,pixels)
            filter (where id=avatar_ref and pixels is not null),'{}'::jsonb),
        'avatar_refs',coalesce(pg_catalog.jsonb_object_agg(id,avatar_ref::text)
            filter (where pixels is not null),'{}'::jsonb),
        'has_older',pg_catalog.jsonb_array_length(p_rows)>12)
    from marked
$$;
revoke all on function horizon_chat_private.package_feed_page(jsonb) from public,anon,authenticated,service_role;

create function public.chat_member_page(p_before_id bigint default null) returns jsonb
language sql stable security definer set search_path = '' as $$
    select horizon_chat_private.package_feed_page(horizon_chat_private.list_messages(p_before_id,13))
        || pg_catalog.jsonb_build_object('profile',horizon_chat_private.get_profile())
$$;
revoke all on function public.chat_member_page(bigint) from public,anon,authenticated,service_role;
grant execute on function public.chat_member_page(bigint) to authenticated;

create function public.chat_guest_page(p_before_id bigint default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
    if p_before_id is not null and p_before_id<1 then
        raise sqlstate 'PT400' using message='chat_invalid_pagination';
    end if;
    return horizon_chat_private.package_feed_page((
        select coalesce(pg_catalog.jsonb_agg(
            pg_catalog.jsonb_build_object('id',q.id,'nickname',q.nickname,'prefix',q.chat_prefix,
                'skin_face',q.skin_face,'body',q.body,
                'created_at',pg_catalog.to_char(q.created_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"'))
            || horizon_chat_private.appearance(q.author_id,q.custom_avatar)
            order by q.id desc),'[]'::jsonb)
        from (
            select m.id,m.author_id,p.nickname,p.chat_prefix,p.skin_face,p.custom_avatar,m.body,m.created_at
            from horizon_chat_private.messages m
            join horizon_chat_private.profiles p on p.user_id=m.author_id
            where (p_before_id is null or m.id<p_before_id)
              and m.moderated_at is null and m.guest_visible
              and m.created_at >= (select c.enabled_at from horizon_chat_private.public_cutover c where c.singleton)
            order by m.id desc limit 13
        ) q));
end;
$$;
revoke all on function public.chat_guest_page(bigint) from public,anon,authenticated,service_role;
grant execute on function public.chat_guest_page(bigint) to anon,authenticated;
notify pgrst,'reload schema';
commit;
