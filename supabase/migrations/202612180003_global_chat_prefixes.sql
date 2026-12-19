-- Cosmetic chat prefixes, managed only by the database owner. No change to grants.
begin;

alter table horizon_chat_private.profiles
add column chat_prefix text constraint chat_prefix_valid check (
    chat_prefix is null or (
        char_length(chat_prefix) between 1 and 16
        and (chat_prefix collate pg_catalog."C") ~ '^[A-Za-zА-Яа-яЁё0-9][A-Za-zА-Яа-яЁё0-9_-]*$'
    )
);

comment on column horizon_chat_private.profiles.chat_prefix is
    'Owner-assigned cosmetic badge only; never used for authorization. Historical messages show the current badge.';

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
            || pg_catalog.jsonb_build_object('prefix', q.chat_prefix)
            order by q.id desc
        ), '[]'::jsonb)
        from (
            select m.id, m.author_id, p.nickname, p.chat_prefix, m.body, m.created_at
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
        || pg_catalog.jsonb_build_object('prefix', v_profile.chat_prefix);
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
                'body', q.body,
                'created_at', pg_catalog.to_char(q.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
            ) order by q.id desc
        ), '[]'::jsonb)
        from (
            select m.id, p.nickname, p.chat_prefix, m.body, m.created_at
            from horizon_chat_private.messages m
            join horizon_chat_private.profiles p on p.user_id = m.author_id
            where m.moderated_at is null
            order by m.id desc
            limit v_limit
        ) q
    );
end;
$$;

commit;
