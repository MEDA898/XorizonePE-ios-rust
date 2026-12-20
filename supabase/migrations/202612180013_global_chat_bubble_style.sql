begin;
alter table horizon_chat_private.profiles add column bubble_style jsonb,
    add column custom_avatar_hd text,
    add constraint chat_avatar_hd_shape check (
        custom_avatar_hd is null or (custom_avatar is not null and pg_catalog.octet_length(custom_avatar_hd)=21848)
    );

create or replace function horizon_chat_private.appearance(p_uid uuid, p_custom text) returns jsonb
language sql stable security invoker set search_path = '' as $$
    select pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
        'custom_avatar',p_custom,
        'custom_avatar_hd',(select p.custom_avatar_hd from horizon_chat_private.profiles p where p.user_id=p_uid),
        'is_admin',case when horizon_chat_private.is_owner(p_uid) or
            exists (select 1 from horizon_chat_private.admins a where a.user_id = p_uid) then true end,
        'chat_blocked',(select true from horizon_chat_private.chat_bans b where b.user_id = p_uid),
        'bubble_style',(select case when horizon_chat_private.is_owner(p_uid) or
            exists (select 1 from horizon_chat_private.admins a where a.user_id=p_uid)
            then p.bubble_style else p.bubble_style - 'shimmerRGB' end
            from horizon_chat_private.profiles p where p.user_id=p_uid),
        'is_tester',(select true from horizon_chat_private.profiles p where p.user_id=p_uid and p.is_tester)))
$$;

create function public.chat_set_bubble_style(p_style jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid;
    v_shimmer text := p_style->>'shimmerRGB';
begin
    perform pg_catalog.pg_advisory_xact_lock(737310,9);
    v_uid := horizon_chat_private.require_actor();
    if not exists (select 1 from horizon_chat_private.profiles p where p.user_id=v_uid) then
        raise sqlstate 'PT409' using message='chat_nickname_required';
    end if;
    if exists (select 1 from horizon_chat_private.chat_bans where user_id=v_uid) then
        raise sqlstate 'PT403' using message='chat_blocked';
    end if;
    if pg_catalog.jsonb_typeof(p_style) is distinct from 'object' then
        raise sqlstate 'PT400' using message='chat_invalid_bubble_style';
    end if;
    if p_style - array['shape','fillRGB','shimmerRGB'] <> '{}'::jsonb
        or not coalesce(p_style->>'shape' in ('round','soft','square','orbit'),false)
        or pg_catalog.jsonb_typeof(p_style->'fillRGB') is distinct from 'number'
        or not coalesce((p_style->>'fillRGB') ~ '^[0-9]{1,8}$',false)
        or (case when (p_style->>'fillRGB') ~ '^[0-9]{1,8}$' then (p_style->>'fillRGB')::bigint > 16777215 else true end)
        or (p_style ? 'shimmerRGB' and (
            pg_catalog.jsonb_typeof(p_style->'shimmerRGB') is distinct from 'number'
            or not coalesce(v_shimmer ~ '^[0-9]{1,8}$',false)
            or (case when v_shimmer ~ '^[0-9]{1,8}$' then v_shimmer::bigint > 16777215 else true end)
        )) then
        raise sqlstate 'PT400' using message='chat_invalid_bubble_style';
    end if;
    if v_shimmer is not null and not (
        horizon_chat_private.is_owner(v_uid) or exists (
            select 1 from horizon_chat_private.admins a where a.user_id=v_uid
        )) then
        raise sqlstate 'PT403' using message='chat_admin_required';
    end if;
    update horizon_chat_private.profiles set bubble_style=p_style
        where user_id=v_uid and bubble_style is distinct from p_style;
    if found and exists (
        select 1 from horizon_chat_private.messages m
        where m.author_id=v_uid and m.moderated_at is null and m.guest_visible
          and m.created_at >= (select enabled_at from horizon_chat_private.public_cutover where singleton)
    ) then
        update public.horizon_chat_feed_revision set revision=revision+1 where id=1;
    end if;
    return horizon_chat_private.get_profile();
end;
$$;

revoke all on function public.chat_set_bubble_style(jsonb) from public, anon, authenticated, service_role;
grant execute on function public.chat_set_bubble_style(jsonb) to authenticated;
-- Any legacy change of a photo or its mode clears the matching HD thumbnail.
create function horizon_chat_private.clear_stale_hd_avatar() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
    if new.custom_avatar is distinct from old.custom_avatar or new.avatar_mode is distinct from old.avatar_mode then
        new.custom_avatar_hd := null;
    end if;
    return new;
end;
$$;
revoke all on function horizon_chat_private.clear_stale_hd_avatar() from public, anon, authenticated, service_role;
create trigger chat_clear_stale_hd_avatar before update of custom_avatar, avatar_mode
on horizon_chat_private.profiles for each row execute function horizon_chat_private.clear_stale_hd_avatar();

create function public.chat_set_photo_hd(p_legacy text,p_hd text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_profile horizon_chat_private.profiles%rowtype;
    v_raw bytea;
begin
    select * into v_profile from horizon_chat_private.profiles where user_id=v_uid for update;
    if not found then raise sqlstate 'PT409' using message='chat_nickname_required'; end if;
    if p_hd is null or pg_catalog.octet_length(p_hd) <> 21848
           or (p_hd collate pg_catalog."C") !~ '^[A-Za-z0-9+/]+==$' then
        raise sqlstate 'PT400' using message='chat_invalid_avatar';
    end if;
    v_raw:=pg_catalog.decode(p_hd,'base64');
    if pg_catalog.octet_length(v_raw) <> 16384
           or pg_catalog.replace(pg_catalog.encode(v_raw,'base64'),E'\n','') <> p_hd then
        raise sqlstate 'PT400' using message='chat_invalid_avatar';
    end if;
    if v_profile.avatar_mode='custom' and v_profile.custom_avatar_hd is distinct from p_hd
           and v_profile.skin_face_changed_at > pg_catalog.clock_timestamp() - interval '30 seconds' then
        raise sqlstate 'PT429' using message='chat_avatar_cooldown';
    end if;
    perform horizon_chat_private.set_avatar('custom',p_legacy,false);
    update horizon_chat_private.profiles set custom_avatar_hd=p_hd, skin_face_changed_at=pg_catalog.clock_timestamp()
        where user_id=v_uid and custom_avatar_hd is distinct from p_hd;
    return horizon_chat_private.get_profile();
end;
$$;
revoke all on function public.chat_set_photo_hd(text,text) from public, anon, authenticated, service_role;
grant execute on function public.chat_set_photo_hd(text,text) to authenticated;
notify pgrst, 'reload schema';
commit;
