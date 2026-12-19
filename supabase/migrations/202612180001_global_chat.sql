-- Horizon PE launcher: one authenticated global room. Deploy separately from the launcher.
begin;

create schema horizon_chat_private;
revoke all on schema horizon_chat_private from public, anon, authenticated, service_role;
grant usage on schema horizon_chat_private to authenticated;

create table horizon_chat_private.profiles (
    user_id uuid primary key references auth.users(id) on delete cascade,
    nickname text not null check (char_length(nickname) between 3 and 24),
    last_sent_at timestamptz,
    nickname_changed_at timestamptz not null default now()
);
-- Explicit case folding for the allowed ASCII/Cyrillic alphabet, independent of DB locale.
create unique index chat_nickname_unique on horizon_chat_private.profiles ((
    pg_catalog.translate(nickname,
        'ABCDEFGHIJKLMNOPQRSTUVWXYZАБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ',
        'abcdefghijklmnopqrstuvwxyzабвгдеёжзийклмнопрстуфхцчшщъыьэюя')
));

create table horizon_chat_private.messages (
    id bigint generated always as identity primary key,
    author_id uuid not null references horizon_chat_private.profiles(user_id) on delete cascade,
    body text not null check (char_length(body) between 1 and 500),
    created_at timestamptz not null default now(),
    moderated_at timestamptz
);
create index chat_author_history on horizon_chat_private.messages (author_id, created_at desc);

create table horizon_chat_private.blocks (
    owner_id uuid not null references horizon_chat_private.profiles(user_id) on delete cascade,
    blocked_id uuid not null references horizon_chat_private.profiles(user_id) on delete cascade,
    primary key (owner_id, blocked_id),
    check (owner_id <> blocked_id)
);
create index chat_blocked_user on horizon_chat_private.blocks (blocked_id);

create table horizon_chat_private.hidden_messages (
    viewer_id uuid not null references horizon_chat_private.profiles(user_id) on delete cascade,
    message_id bigint not null references horizon_chat_private.messages(id) on delete cascade,
    primary key (viewer_id, message_id)
);
create index chat_hidden_by_message on horizon_chat_private.hidden_messages (message_id);

create table horizon_chat_private.reports (
    reporter_id uuid not null references horizon_chat_private.profiles(user_id) on delete cascade,
    message_id bigint not null references horizon_chat_private.messages(id) on delete cascade,
    reason text not null check (char_length(reason) between 1 and 240),
    created_at timestamptz not null default now(),
    reviewed_at timestamptz,
    primary key (reporter_id, message_id)
);
create index chat_reports_rate on horizon_chat_private.reports (reporter_id, created_at desc);
create index chat_reported_message on horizon_chat_private.reports (message_id);

alter table horizon_chat_private.profiles enable row level security;
alter table horizon_chat_private.messages enable row level security;
alter table horizon_chat_private.blocks enable row level security;
alter table horizon_chat_private.hidden_messages enable row level security;
alter table horizon_chat_private.reports enable row level security;
-- No direct user table policies or grants. Private owner functions implement row access.
revoke all on all tables in schema horizon_chat_private from public, anon, authenticated, service_role;
revoke all on all sequences in schema horizon_chat_private from public, anon, authenticated, service_role;

-- Called only from the narrowly granted functions below, never directly by API roles.
create function horizon_chat_private.require_actor() returns uuid
language plpgsql stable security invoker set search_path = '' as $$
declare
    v_uid uuid := auth.uid();
begin
    if v_uid is null or (auth.jwt()->>'is_anonymous') = 'true'
       or not exists (select 1 from auth.users u where u.id = v_uid and u.email_confirmed_at is not null) then
        raise sqlstate 'PT403' using message = 'chat_auth_required';
    end if;
    return v_uid;
end;
$$;

create function horizon_chat_private.require_profile(p_uid uuid) returns void
language plpgsql stable security invoker set search_path = '' as $$
begin
    if not exists (select 1 from horizon_chat_private.profiles p where p.user_id = p_uid) then
        raise sqlstate 'PT409' using message = 'chat_nickname_required';
    end if;
end;
$$;

create function horizon_chat_private.message_json(p_id bigint, p_author uuid, p_nickname text, p_body text, p_at timestamptz)
returns jsonb language sql stable security invoker set search_path = '' as $$
    select pg_catalog.jsonb_build_object(
        'id', p_id, 'user_id', p_author, 'nickname', p_nickname, 'body', p_body,
        'created_at', pg_catalog.to_char(p_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
    )
$$;

create function horizon_chat_private.get_profile() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
begin
    return (select pg_catalog.jsonb_build_object('user_id', p.user_id, 'nickname', p.nickname)
            from horizon_chat_private.profiles p where p.user_id = v_uid);
end;
$$;

create function horizon_chat_private.set_nickname(p_nickname text) returns jsonb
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
    return pg_catalog.jsonb_build_object('user_id', v_uid, 'nickname', v_profile.nickname);
exception when unique_violation then
    raise sqlstate 'PT409' using message = 'chat_nickname_taken';
end;
$$;

create function horizon_chat_private.list_messages(p_before_id bigint, p_limit integer) returns jsonb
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
            order by q.id desc
        ), '[]'::jsonb)
        from (
            select m.id, m.author_id, p.nickname, m.body, m.created_at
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

create function horizon_chat_private.send_message(p_body text) returns jsonb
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
    return horizon_chat_private.message_json(v_id, v_uid, v_profile.nickname, v_body, v_at);
end;
$$;

create function horizon_chat_private.report_message(p_message_id bigint, p_reason text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_reason text := pg_catalog.btrim(p_reason);
    v_at timestamptz;
begin
    if p_message_id is null or p_message_id < 1 or v_reason is null
       or char_length(v_reason) not between 1 and 240 or v_reason ~ '[[:cntrl:]]' then
        raise sqlstate 'PT400' using message = 'chat_invalid_report';
    end if;
    perform 1 from horizon_chat_private.profiles p where p.user_id = v_uid for update;
    if not found then
        raise sqlstate 'PT409' using message = 'chat_nickname_required';
    end if;
    if exists (select 1 from horizon_chat_private.reports r
               where r.reporter_id = v_uid and r.message_id = p_message_id) then
        return true;
    end if;
    v_at := pg_catalog.clock_timestamp();
    if (select count(*) from horizon_chat_private.reports r
        where r.reporter_id = v_uid and r.created_at > v_at - interval '1 hour') >= 10 then
        raise sqlstate 'PT429' using message = 'chat_report_rate_limited';
    end if;
    insert into horizon_chat_private.reports (reporter_id, message_id, reason, created_at)
    select v_uid, m.id, v_reason, v_at
    from horizon_chat_private.messages m
    where m.id = p_message_id and m.author_id <> v_uid and m.moderated_at is null
      and not exists (select 1 from horizon_chat_private.blocks b
                      where b.owner_id = v_uid and b.blocked_id = m.author_id)
      and not exists (select 1 from horizon_chat_private.hidden_messages h
                      where h.viewer_id = v_uid and h.message_id = m.id);
    return found;
end;
$$;

create function horizon_chat_private.set_block(p_user_id uuid, p_blocked boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
begin
    perform horizon_chat_private.require_profile(v_uid);
    if p_user_id is null or p_user_id = v_uid or p_blocked is null then
        raise sqlstate 'PT400' using message = 'chat_invalid_block';
    end if;
    if not p_blocked then
        delete from horizon_chat_private.blocks b where b.owner_id = v_uid and b.blocked_id = p_user_id;
        return true;
    end if;
    insert into horizon_chat_private.blocks (owner_id, blocked_id)
    select v_uid, p.user_id from horizon_chat_private.profiles p where p.user_id = p_user_id
    on conflict do nothing;
    return exists (select 1 from horizon_chat_private.blocks b
                   where b.owner_id = v_uid and b.blocked_id = p_user_id);
end;
$$;

create function horizon_chat_private.hide_message(p_message_id bigint) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
begin
    perform horizon_chat_private.require_profile(v_uid);
    if p_message_id is null or p_message_id < 1 then
        raise sqlstate 'PT400' using message = 'chat_invalid_message_id';
    end if;
    insert into horizon_chat_private.hidden_messages (viewer_id, message_id)
    select v_uid, m.id from horizon_chat_private.messages m
    where m.id = p_message_id and m.moderated_at is null
      and not exists (select 1 from horizon_chat_private.blocks b
                      where b.owner_id = v_uid and b.blocked_id = m.author_id)
    on conflict do nothing;
    return exists (select 1 from horizon_chat_private.hidden_messages h
                   where h.viewer_id = v_uid and h.message_id = p_message_id);
end;
$$;

-- Public wrappers are security INVOKER. Do not expose horizon_chat_private through the Data API.
create function public.chat_get_profile() returns jsonb
language sql stable security invoker set search_path = '' as $$
    select horizon_chat_private.get_profile()
$$;
create function public.chat_set_nickname(p_nickname text) returns jsonb
language sql security invoker set search_path = '' as $$
    select horizon_chat_private.set_nickname(p_nickname)
$$;
create function public.chat_list_messages(p_before_id bigint default null, p_limit integer default 40) returns jsonb
language sql stable security invoker set search_path = '' as $$
    select horizon_chat_private.list_messages(p_before_id, p_limit)
$$;
create function public.chat_send_message(p_body text) returns jsonb
language sql security invoker set search_path = '' as $$
    select horizon_chat_private.send_message(p_body)
$$;
create function public.chat_report_message(p_message_id bigint, p_reason text) returns boolean
language sql security invoker set search_path = '' as $$
    select horizon_chat_private.report_message(p_message_id, p_reason)
$$;
create function public.chat_set_block(p_user_id uuid, p_blocked boolean) returns boolean
language sql security invoker set search_path = '' as $$
    select horizon_chat_private.set_block(p_user_id, p_blocked)
$$;
create function public.chat_hide_message(p_message_id bigint) returns boolean
language sql security invoker set search_path = '' as $$
    select horizon_chat_private.hide_message(p_message_id)
$$;

revoke all on all functions in schema horizon_chat_private from public, anon, authenticated, service_role;
grant execute on function
    horizon_chat_private.get_profile(),
    horizon_chat_private.set_nickname(text),
    horizon_chat_private.list_messages(bigint, integer),
    horizon_chat_private.send_message(text),
    horizon_chat_private.report_message(bigint, text),
    horizon_chat_private.set_block(uuid, boolean),
    horizon_chat_private.hide_message(bigint)
to authenticated;

revoke all on function
    public.chat_get_profile(),
    public.chat_set_nickname(text),
    public.chat_list_messages(bigint, integer),
    public.chat_send_message(text),
    public.chat_report_message(bigint, text),
    public.chat_set_block(uuid, boolean),
    public.chat_hide_message(bigint)
from public, anon, authenticated, service_role;

grant execute on function
    public.chat_get_profile(),
    public.chat_set_nickname(text),
    public.chat_list_messages(bigint, integer),
    public.chat_send_message(text),
    public.chat_report_message(bigint, text),
    public.chat_set_block(uuid, boolean),
    public.chat_hide_message(bigint)
to authenticated;
commit;
