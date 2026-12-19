-- Own account only: forward the cosmetic badge in the existing authenticated profile responses.
-- No schema, identity, authorization, guest or ACL changes.
begin;

create or replace function horizon_chat_private.get_profile() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
begin
    return (select pg_catalog.jsonb_build_object('user_id', p.user_id, 'nickname', p.nickname,
                'skin_face', p.skin_face, 'bio', p.bio, 'prefix', p.chat_prefix)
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
            'skin_face', v_profile.skin_face, 'bio', v_profile.bio, 'prefix', v_profile.chat_prefix);
exception when unique_violation then
    raise sqlstate 'PT409' using message = 'chat_nickname_taken';
end;
$$;

create or replace function horizon_chat_private.set_skin_face(p_skin_face text) returns jsonb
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
        'skin_face', v_profile.skin_face, 'bio', v_profile.bio, 'prefix', v_profile.chat_prefix);
end;
$$;

create or replace function horizon_chat_private.set_bio(p_bio text) returns jsonb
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
        'skin_face', v_profile.skin_face, 'bio', v_profile.bio, 'prefix', v_profile.chat_prefix);
end;
$$;

commit;
