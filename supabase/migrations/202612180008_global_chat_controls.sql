-- Requires the public cutover and revision trigger (000006, 000007).
-- No role is assigned by this migration. Roles are maintained by the DB owner only.
begin;

create table horizon_chat_private.admins (
    user_id uuid primary key references horizon_chat_private.profiles(user_id) on delete cascade
);
alter table horizon_chat_private.admins enable row level security;
revoke all on horizon_chat_private.admins from public, anon, authenticated, service_role;
alter table horizon_chat_private.reports
    add column reviewed_by uuid references auth.users(id) on delete set null;
create index chat_reports_open on horizon_chat_private.reports (message_id, created_at)
    where reviewed_at is null;

alter table horizon_chat_private.profiles
    add column avatar_mode text not null default 'pending'
        check (avatar_mode in ('pending','off','skin','custom')),
    add column custom_avatar text,
    add constraint chat_avatar_kind check (
        (avatar_mode = 'custom') = (custom_avatar is not null)
        and (avatar_mode in ('pending','skin') or skin_face is null)
        and (custom_avatar is null or octet_length(custom_avatar) = 5464)
    );
-- Keep old snapshots, ask before syncing a changing skin and respect previous removals.
update horizon_chat_private.profiles set avatar_mode = 'off'
where skin_face_changed_at is not null and skin_face is null;
comment on column horizon_chat_private.profiles.custom_avatar is
    'Public 32x32 straight RGBA pixels. No original photo, EXIF, filename or URL.';

-- Keep the role flag a projection only. Never accept role or actor arguments from clients.
create function horizon_chat_private.appearance(p_uid uuid, p_custom text) returns jsonb
language sql stable security invoker set search_path = '' as $$
    select pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
        'custom_avatar',p_custom,
        'is_admin',(select true from horizon_chat_private.admins a where a.user_id = p_uid)))
$$;
revoke all on function horizon_chat_private.appearance(uuid,text) from public, anon, authenticated, service_role;

create or replace function horizon_chat_private.get_profile() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_actor();
begin
    return (select pg_catalog.jsonb_build_object('user_id', p.user_id, 'nickname', p.nickname,
                'skin_face', p.skin_face, 'bio', p.bio, 'prefix', p.chat_prefix, 'avatar_mode',p.avatar_mode)
                || horizon_chat_private.appearance(p.user_id,p.custom_avatar)
            from horizon_chat_private.profiles p where p.user_id = v_uid);
end;
$$;

create function horizon_chat_private.set_avatar(p_mode text, p_pixels text, p_sync boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_profile horizon_chat_private.profiles%rowtype;
    v_now timestamptz;
    v_length integer;
    v_raw bytea;
begin
    if p_mode is null or p_mode not in ('off','skin','custom') or p_sync is null
       or (p_sync and p_mode <> 'skin') or (p_mode = 'off') <> (p_pixels is null) then
        raise sqlstate 'PT400' using message = 'chat_invalid_avatar';
    end if;
    if p_pixels is not null then
        v_length := case when p_mode = 'skin' then 256 else 4096 end;
        if octet_length(p_pixels) <> (case when p_mode = 'skin' then 344 else 5464 end)
           or (p_pixels collate pg_catalog."C") !~ '^[A-Za-z0-9+/]+==$' then
            raise sqlstate 'PT400' using message = 'chat_invalid_avatar';
        end if;
        v_raw := pg_catalog.decode(p_pixels,'base64');
        if octet_length(v_raw) <> v_length
           or pg_catalog.replace(pg_catalog.encode(v_raw,'base64'),E'\n','') <> p_pixels then
            raise sqlstate 'PT400' using message = 'chat_invalid_avatar';
        end if;
    end if;
    select p.* into v_profile from horizon_chat_private.profiles p where p.user_id = v_uid for update;
    if not found then raise sqlstate 'PT409' using message = 'chat_nickname_required'; end if;
    -- A stale automatic sync must never undo an opt-out or replace a photo.
    if p_sync and v_profile.avatar_mode <> 'skin' then return horizon_chat_private.get_profile(); end if;
    v_now := pg_catalog.clock_timestamp();
    if p_mode <> v_profile.avatar_mode
       or p_pixels is distinct from coalesce(v_profile.custom_avatar,v_profile.skin_face) then
        if p_mode = v_profile.avatar_mode and p_mode <> 'off'
           and v_profile.skin_face_changed_at > v_now - interval '30 seconds' then
            raise sqlstate 'PT429' using message = 'chat_avatar_cooldown';
        end if;
        update horizon_chat_private.profiles set avatar_mode = p_mode,
            skin_face = case when p_mode = 'skin' then p_pixels end,
            custom_avatar = case when p_mode = 'custom' then p_pixels end,
            skin_face_changed_at = v_now where user_id = v_uid;
    end if;
    return horizon_chat_private.get_profile();
end;
$$;

-- Older clients can still publish a single snapshot or remove it.
create or replace function horizon_chat_private.set_skin_face(p_skin_face text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_actor();
begin
    perform horizon_chat_private.set_avatar(case when p_skin_face is null then 'off' else 'skin' end,
                                           p_skin_face,false);
    if p_skin_face is not null then
        update horizon_chat_private.profiles set avatar_mode = 'pending' where user_id = v_uid;
    end if;
    return horizon_chat_private.get_profile();
end;
$$;

create or replace function horizon_chat_private.list_messages(p_before_id bigint, p_limit integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_limit integer := coalesce(p_limit, 40);
begin
    perform horizon_chat_private.require_profile(v_uid);
    if v_limit not between 1 and 100 or (p_before_id is not null and p_before_id < 1) then
        raise sqlstate 'PT400' using message = 'chat_invalid_pagination';
    end if;
    return (
        select coalesce(pg_catalog.jsonb_agg(
            horizon_chat_private.message_json(q.id, q.author_id, q.nickname, q.body, q.created_at)
            || pg_catalog.jsonb_build_object('prefix', q.chat_prefix, 'skin_face', q.skin_face)
            || horizon_chat_private.appearance(q.author_id,q.custom_avatar)
            order by q.id desc
        ), '[]'::jsonb)
        from (
            select m.id, m.author_id, p.nickname, p.chat_prefix, p.skin_face, p.custom_avatar, m.body, m.created_at
            from horizon_chat_private.messages m
            join horizon_chat_private.profiles p on p.user_id = m.author_id
            where m.moderated_at is null
              and (p_before_id is null or m.id < p_before_id)
              and not exists (select 1 from horizon_chat_private.blocks b
                              where b.owner_id = v_uid and b.blocked_id = m.author_id)
              and not exists (select 1 from horizon_chat_private.hidden_messages h
                              where h.viewer_id = v_uid and h.message_id = m.id)
            order by m.id desc
            limit v_limit
        ) q
    );
end;
$$;

create or replace function horizon_chat_private.list_public_messages(p_limit integer) returns jsonb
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
                'prefix', q.chat_prefix,
                'skin_face', q.skin_face,
                'body', q.body,
                'created_at', pg_catalog.to_char(q.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
            ) || horizon_chat_private.appearance(q.author_id,q.custom_avatar)
            order by q.id desc
        ), '[]'::jsonb)
        from (
            select m.id, m.author_id, p.nickname, p.chat_prefix, p.skin_face, p.custom_avatar, m.body, m.created_at
            from horizon_chat_private.messages m
            join horizon_chat_private.profiles p on p.user_id = m.author_id
            where m.moderated_at is null
              and m.guest_visible
              and m.created_at >= (select c.enabled_at from horizon_chat_private.public_cutover c where c.singleton)
            order by m.id desc
            limit v_limit
        ) q
    );
end;
$$;

create or replace function horizon_chat_private.get_player_card(p_message_id bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    v_uid uuid := auth.uid();
begin
    if p_message_id is null or p_message_id < 1 then
        raise sqlstate 'PT400' using message = 'chat_invalid_message_id';
    end if;
    if v_uid is null or (auth.jwt()->>'is_anonymous') = 'true'
       or not exists (
           select 1 from auth.users u join horizon_chat_private.profiles p on p.user_id = u.id
           where u.id = v_uid and u.email_confirmed_at is not null
       ) then
        -- A guest cannot use the profile card as an archive lookup beyond the public feed.
        return (
            select pg_catalog.jsonb_build_object('nickname', p.nickname, 'prefix', p.chat_prefix,
                'skin_face', p.skin_face, 'bio', p.bio)
                || horizon_chat_private.appearance(p.user_id,p.custom_avatar)
            from (
                select m.id, m.author_id from horizon_chat_private.messages m
                where m.moderated_at is null
              and m.guest_visible
              and m.created_at >= (select c.enabled_at from horizon_chat_private.public_cutover c where c.singleton)
                order by m.id desc limit 40
            ) m
            join horizon_chat_private.profiles p on p.user_id = m.author_id
            where m.id = p_message_id
        );
    end if;
    return (
        select pg_catalog.jsonb_build_object('nickname', p.nickname, 'prefix', p.chat_prefix,
            'skin_face', p.skin_face, 'bio', p.bio)
                || horizon_chat_private.appearance(p.user_id,p.custom_avatar)
        from horizon_chat_private.messages m
        join horizon_chat_private.profiles p on p.user_id = m.author_id
        where m.id = p_message_id and m.moderated_at is null
          and not exists (select 1 from horizon_chat_private.blocks b
                          where b.owner_id = v_uid and b.blocked_id = m.author_id)
          and not exists (select 1 from horizon_chat_private.hidden_messages h
                          where h.viewer_id = v_uid and h.message_id = m.id)
    );
end;
$$;

create function horizon_chat_private.list_hidden(p_before_id bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_actor();
begin
    perform horizon_chat_private.require_profile(v_uid);
    return (select coalesce(pg_catalog.jsonb_agg(q order by q.id desc),'[]'::jsonb)
        from (select m.id,p.nickname,m.body,m.created_at
              from horizon_chat_private.hidden_messages h
              join horizon_chat_private.messages m on m.id = h.message_id
              join horizon_chat_private.profiles p on p.user_id = m.author_id
              where h.viewer_id = v_uid and m.moderated_at is null
                and (p_before_id is null or m.id < p_before_id)
                and not exists (select 1 from horizon_chat_private.blocks b
                                where b.owner_id = v_uid and b.blocked_id = m.author_id)
              order by m.id desc limit 40) q);
end;
$$;

create function horizon_chat_private.restore_message(p_message_id bigint) returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_actor();
begin
    perform horizon_chat_private.require_profile(v_uid);
    delete from horizon_chat_private.hidden_messages h
    where h.viewer_id = v_uid and h.message_id = p_message_id;
    return found;
end;
$$;

create function horizon_chat_private.list_blocked(p_before_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_actor();
begin
    perform horizon_chat_private.require_profile(v_uid);
    return (select coalesce(pg_catalog.jsonb_agg(q order by q.id desc),'[]'::jsonb)
        from (select b.blocked_id as id,p.nickname
              from horizon_chat_private.blocks b
              join horizon_chat_private.profiles p on p.user_id = b.blocked_id
              where b.owner_id = v_uid and (p_before_id is null or b.blocked_id < p_before_id)
              order by b.blocked_id desc limit 40) q);
end;
$$;

create function horizon_chat_private.require_admin() returns uuid
language plpgsql stable security invoker set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_actor();
begin
    if not exists (select 1 from horizon_chat_private.admins a where a.user_id = v_uid) then
        raise sqlstate 'PT403' using message = 'chat_admin_required';
    end if;
    return v_uid;
end;
$$;
revoke all on function horizon_chat_private.require_admin() from public, anon, authenticated, service_role;

create function horizon_chat_private.admin_queue(p_before_id bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
    perform horizon_chat_private.require_admin();
    return pg_catalog.jsonb_build_object(
        'players',(select count(*) from horizon_chat_private.profiles),
        'visible',(select count(*) from horizon_chat_private.messages where moderated_at is null),
        'hidden',(select count(*) from horizon_chat_private.messages where moderated_at is not null),
        'open_reports',(select count(*) from horizon_chat_private.reports r
            join horizon_chat_private.messages m on m.id = r.message_id
            where r.reviewed_at is null and m.moderated_at is null),
        'reports',(select coalesce(pg_catalog.jsonb_agg(q order by q.id desc),'[]'::jsonb)
            from (select m.id,p.nickname,m.body,m.created_at,count(*) as total,
                        min(r.reason) as reason
                  from horizon_chat_private.reports r
                  join horizon_chat_private.messages m on m.id = r.message_id
                  join horizon_chat_private.profiles p on p.user_id = m.author_id
                  where r.reviewed_at is null and m.moderated_at is null
                    and (p_before_id is null or m.id < p_before_id)
                  group by m.id,p.nickname order by m.id desc limit 40) q));
end;
$$;

create function horizon_chat_private.admin_review(p_message_id bigint, p_hide boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_admin();
begin
    if p_hide is null then raise sqlstate 'PT400' using message = 'chat_invalid_review'; end if;
    perform 1 from horizon_chat_private.messages m
    where m.id = p_message_id and m.moderated_at is null for update;
    if not found then return false; end if;
    update horizon_chat_private.reports set reviewed_at = pg_catalog.clock_timestamp(), reviewed_by = v_uid
        where message_id = p_message_id and reviewed_at is null;
    if not found then return false; end if;
    if p_hide then
        update horizon_chat_private.messages set moderated_at = pg_catalog.clock_timestamp()
        where id = p_message_id;
    end if;
    return true;
end;
$$;

create function public.chat_set_avatar(p_mode text, p_pixels text, p_sync boolean) returns jsonb
language sql security invoker set search_path = '' as $$
    select horizon_chat_private.set_avatar(p_mode,p_pixels,p_sync)
$$;
revoke all on function horizon_chat_private.set_avatar(text,text,boolean), public.chat_set_avatar(text,text,boolean)
    from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.set_avatar(text,text,boolean), public.chat_set_avatar(text,text,boolean)
    to authenticated;

create function public.chat_list_hidden(p_before_id bigint default null) returns jsonb
language sql stable security invoker set search_path = '' as $$
    select horizon_chat_private.list_hidden(p_before_id)
$$;
revoke all on function horizon_chat_private.list_hidden(bigint), public.chat_list_hidden(bigint)
    from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.list_hidden(bigint), public.chat_list_hidden(bigint)
    to authenticated;

create function public.chat_restore_message(p_message_id bigint) returns boolean
language sql security invoker set search_path = '' as $$
    select horizon_chat_private.restore_message(p_message_id)
$$;
revoke all on function horizon_chat_private.restore_message(bigint), public.chat_restore_message(bigint)
    from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.restore_message(bigint), public.chat_restore_message(bigint)
    to authenticated;

create function public.chat_list_blocked(p_before_id uuid default null) returns jsonb
language sql stable security invoker set search_path = '' as $$
    select horizon_chat_private.list_blocked(p_before_id)
$$;
revoke all on function horizon_chat_private.list_blocked(uuid), public.chat_list_blocked(uuid)
    from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.list_blocked(uuid), public.chat_list_blocked(uuid)
    to authenticated;

create function public.chat_admin_queue(p_before_id bigint default null) returns jsonb
language sql stable security invoker set search_path = '' as $$
    select horizon_chat_private.admin_queue(p_before_id)
$$;
revoke all on function horizon_chat_private.admin_queue(bigint), public.chat_admin_queue(bigint)
    from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.admin_queue(bigint), public.chat_admin_queue(bigint)
    to authenticated;

create function public.chat_admin_review(p_message_id bigint, p_hide boolean) returns boolean
language sql security invoker set search_path = '' as $$
    select horizon_chat_private.admin_review(p_message_id,p_hide)
$$;
revoke all on function horizon_chat_private.admin_review(bigint,boolean), public.chat_admin_review(bigint,boolean)
    from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.admin_review(bigint,boolean), public.chat_admin_review(bigint,boolean)
    to authenticated;

notify pgrst, 'reload schema';
commit;
