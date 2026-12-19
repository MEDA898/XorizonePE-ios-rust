-- Optional chat profile facets. Previously existing profiles remain private/empty by default.
begin;

alter table horizon_chat_private.profiles
add column skin_face text,
add column skin_face_changed_at timestamptz,
add column bio text,
add column bio_changed_at timestamptz;
alter table horizon_chat_private.profiles
add constraint chat_skin_face_size check (skin_face is null or octet_length(skin_face) = 344),
add constraint chat_bio_size check (bio is null or char_length(bio) between 1 and 160);

comment on column horizon_chat_private.profiles.skin_face is
    'Opt-in public 8×8 straight RGBA pixels only; null means unpublished.';
comment on column horizon_chat_private.profiles.bio is
    'Opt-in public plain-text biography; null means unpublished.';

create or replace function horizon_chat_private.get_profile() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
begin
    return (select pg_catalog.jsonb_build_object('user_id', p.user_id, 'nickname', p.nickname,
                'skin_face', p.skin_face, 'bio', p.bio)
            from horizon_chat_private.profiles p where p.user_id = v_uid);
end;
$$;

create or replace function horizon_chat_private.set_nickname(p_nickname text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_nick text := pg_catalog.btrim(p_nickname);
    v_profile horizon_chat_private.profiles%rowtype;
begin
    if v_nick is null or char_length(v_nick) not between 3 and 24
       or (v_nick collate pg_catalog."C") !~ '^[A-Za-zА-Яа-яЁё0-9_][A-Za-zА-Яа-яЁё0-9_-]*$' then
        raise sqlstate 'PT400' using message = 'chat_invalid_nickname';
    end if;
    insert into horizon_chat_private.profiles (user_id, nickname)
    values (v_uid, v_nick)
    on conflict (user_id) do update set
        nickname = excluded.nickname,
        nickname_changed_at = pg_catalog.clock_timestamp()
    where profiles.nickname <> excluded.nickname
      and profiles.nickname_changed_at <= pg_catalog.clock_timestamp() - interval '24 hours';
    select p.* into strict v_profile from horizon_chat_private.profiles p where p.user_id = v_uid;
    if v_profile.nickname <> v_nick then
        raise sqlstate 'PT429' using message = 'chat_nickname_cooldown';
    end if;
    return pg_catalog.jsonb_build_object('user_id', v_uid, 'nickname', v_profile.nickname,
            'skin_face', v_profile.skin_face, 'bio', v_profile.bio);
exception when unique_violation then
    raise sqlstate 'PT409' using message = 'chat_nickname_taken';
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
            order by q.id desc
        ), '[]'::jsonb)
        from (
            select m.id, m.author_id, p.nickname, p.chat_prefix, p.skin_face, m.body, m.created_at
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

create or replace function horizon_chat_private.send_message(p_body text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_body text := pg_catalog.btrim(p_body);
    v_at timestamptz;
    v_profile horizon_chat_private.profiles%rowtype;
    v_id bigint;
begin
    if v_body is null or char_length(v_body) not between 1 and 500
       or octet_length(v_body) > 2000 or v_body ~ '[[:cntrl:]]'
       or v_body ~ U&'[\202A-\202E\2066-\2069]'
       or pg_catalog.translate(v_body, U&' \00A0\200B\200C\200D\2060\FEFF', '') = '' then
        raise sqlstate 'PT400' using message = 'chat_invalid_message';
    end if;
    -- Serialize concurrent sends for one user. Recheck server clock after taking the lock.
    select p.* into v_profile from horizon_chat_private.profiles p
    where p.user_id = v_uid for update;
    if not found then
        raise sqlstate 'PT409' using message = 'chat_nickname_required';
    end if;
    v_at := pg_catalog.clock_timestamp();
    if v_profile.last_sent_at > v_at - interval '2 seconds'
       or (select count(*) from horizon_chat_private.messages m
           where m.author_id = v_uid and m.created_at > v_at - interval '1 minute') >= 20 then
        raise sqlstate 'PT429' using message = 'chat_send_rate_limited';
    end if;
    insert into horizon_chat_private.messages (author_id, body, created_at)
    values (v_uid, v_body, v_at) returning id into v_id;
    update horizon_chat_private.profiles set last_sent_at = v_at where user_id = v_uid;
    return horizon_chat_private.message_json(v_id, v_uid, v_profile.nickname, v_body, v_at)
        || pg_catalog.jsonb_build_object('prefix', v_profile.chat_prefix, 'skin_face', v_profile.skin_face);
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
            ) order by q.id desc
        ), '[]'::jsonb)
        from (
            select m.id, p.nickname, p.chat_prefix, p.skin_face, m.body, m.created_at
            from horizon_chat_private.messages m
            join horizon_chat_private.profiles p on p.user_id = m.author_id
            where m.moderated_at is null
            order by m.id desc
            limit v_limit
        ) q
    );
end;
$$;

-- Canonical padded raw base64, not a PNG or URL. Null always clears without cooldown.
create function horizon_chat_private.set_skin_face(p_skin_face text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_profile horizon_chat_private.profiles%rowtype;
    v_now timestamptz;
begin
    if p_skin_face is not null then
        if octet_length(p_skin_face) <> 344
           or (p_skin_face collate pg_catalog."C") !~ '^[A-Za-z0-9+/]+==$' then
            raise sqlstate 'PT400' using message = 'chat_invalid_skin_face';
        end if;
        if octet_length(pg_catalog.decode(p_skin_face, 'base64')) <> 256
           or pg_catalog.replace(pg_catalog.encode(pg_catalog.decode(p_skin_face, 'base64'), 'base64'), E'\n', '') <> p_skin_face then
            raise sqlstate 'PT400' using message = 'chat_invalid_skin_face';
        end if;
    end if;
    select p.* into v_profile from horizon_chat_private.profiles p where p.user_id = v_uid for update;
    if not found then
        raise sqlstate 'PT409' using message = 'chat_nickname_required';
    end if;
    v_now := pg_catalog.clock_timestamp();
    if p_skin_face is distinct from v_profile.skin_face then
        if p_skin_face is not null and v_profile.skin_face_changed_at > v_now - interval '30 seconds' then
            raise sqlstate 'PT429' using message = 'chat_skin_face_cooldown';
        end if;
        update horizon_chat_private.profiles
        set skin_face = p_skin_face, skin_face_changed_at = v_now where user_id = v_uid
        returning * into v_profile;
    end if;
    return pg_catalog.jsonb_build_object('user_id', v_uid, 'nickname', v_profile.nickname,
        'skin_face', v_profile.skin_face, 'bio', v_profile.bio);
end;
$$;

create function horizon_chat_private.set_bio(p_bio text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_bio text;
    v_profile horizon_chat_private.profiles%rowtype;
    v_now timestamptz;
begin
    if p_bio is not null then
        if octet_length(p_bio) > 1024 or p_bio ~ '[[:cntrl:]]'
           or p_bio ~ U&'[\061C\200E\200F\2028-\202E\2066-\2069]' then
            raise sqlstate 'PT400' using message = 'chat_invalid_bio';
        end if;
        v_bio := pg_catalog.btrim(p_bio, U&' \00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\202F\205F\3000');
        if char_length(v_bio) not between 1 and 160
           or pg_catalog.translate(v_bio, U&' \00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\200B\200C\200D\202F\205F\2060\3000\FEFF', '') = '' then
            raise sqlstate 'PT400' using message = 'chat_invalid_bio';
        end if;
    end if;
    select p.* into v_profile from horizon_chat_private.profiles p where p.user_id = v_uid for update;
    if not found then
        raise sqlstate 'PT409' using message = 'chat_nickname_required';
    end if;
    v_now := pg_catalog.clock_timestamp();
    if v_bio is distinct from v_profile.bio then
        if v_bio is not null and v_profile.bio_changed_at > v_now - interval '30 seconds' then
            raise sqlstate 'PT429' using message = 'chat_bio_cooldown';
        end if;
        update horizon_chat_private.profiles
        set bio = v_bio, bio_changed_at = v_now where user_id = v_uid
        returning * into v_profile;
    end if;
    return pg_catalog.jsonb_build_object('user_id', v_uid, 'nickname', v_profile.nickname,
        'skin_face', v_profile.skin_face, 'bio', v_profile.bio);
end;
$$;

create function horizon_chat_private.get_player_card(p_message_id bigint) returns jsonb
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
            from (
                select m.id, m.author_id from horizon_chat_private.messages m
                where m.moderated_at is null order by m.id desc limit 40
            ) m
            join horizon_chat_private.profiles p on p.user_id = m.author_id
            where m.id = p_message_id
        );
    end if;
    return (
        select pg_catalog.jsonb_build_object('nickname', p.nickname, 'prefix', p.chat_prefix,
            'skin_face', p.skin_face, 'bio', p.bio)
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

create function public.chat_set_skin_face(p_skin_face text) returns jsonb
language sql security invoker set search_path = '' as $$
    select horizon_chat_private.set_skin_face(p_skin_face)
$$;
create function public.chat_set_bio(p_bio text) returns jsonb
language sql security invoker set search_path = '' as $$
    select horizon_chat_private.set_bio(p_bio)
$$;
create function public.chat_get_player_card(p_message_id bigint) returns jsonb
language sql stable security invoker set search_path = '' as $$
    select horizon_chat_private.get_player_card(p_message_id)
$$;

revoke all on function horizon_chat_private.set_skin_face(text), horizon_chat_private.set_bio(text),
    horizon_chat_private.get_player_card(bigint), public.chat_set_skin_face(text),
    public.chat_set_bio(text), public.chat_get_player_card(bigint)
from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.set_skin_face(text), horizon_chat_private.set_bio(text),
    public.chat_set_skin_face(text), public.chat_set_bio(text) to authenticated;
grant execute on function horizon_chat_private.get_player_card(bigint),
    public.chat_get_player_card(bigint) to anon, authenticated;

commit;
