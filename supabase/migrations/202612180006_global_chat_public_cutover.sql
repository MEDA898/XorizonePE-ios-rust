-- Preserve pre-cutover and legacy-client posts as authenticated-only.
-- For an existing 000001 database, run the matching atomic 000002–000006 bundle,
-- not the five migrations independently. Only the explicit public send RPC
-- (invoked after displaying a guest-visibility notice) publishes a guest post.
begin;

create table horizon_chat_private.public_cutover (
    singleton boolean primary key default true check (singleton),
    enabled_at timestamptz not null default pg_catalog.clock_timestamp()
);
alter table horizon_chat_private.public_cutover enable row level security;
revoke all on horizon_chat_private.public_cutover from public, anon, authenticated, service_role;
insert into horizon_chat_private.public_cutover (singleton) values (true);

alter table horizon_chat_private.messages add column guest_visible boolean not null default false;
create index chat_guest_visible_recent on horizon_chat_private.messages (id desc)
where guest_visible and moderated_at is null;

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

create function horizon_chat_private.send_public_message(p_body text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    v_uid uuid := horizon_chat_private.require_actor();
    v_message jsonb;
begin
    -- Reuse the production author/validation/rate rules; publication is
    -- part of this same transaction. Old RPC callers never set this marker.
    v_message := horizon_chat_private.send_message(p_body);
    update horizon_chat_private.messages m
    set guest_visible = true
    where m.id = (v_message->>'id')::bigint
      and m.author_id = v_uid and m.moderated_at is null
      and m.created_at >= (select c.enabled_at from horizon_chat_private.public_cutover c where c.singleton);
    if not found then
        raise sqlstate 'PT503' using message = 'chat_public_unavailable';
    end if;
    return v_message;
end;
$$;

create function public.chat_send_public_message(p_body text) returns jsonb
language sql security invoker set search_path = '' as $$
    select horizon_chat_private.send_public_message(p_body)
$$;

revoke all on function horizon_chat_private.send_public_message(text),
    public.chat_send_public_message(text) from public, anon, authenticated, service_role;
grant execute on function horizon_chat_private.send_public_message(text),
    public.chat_send_public_message(text) to authenticated;

notify pgrst, 'reload schema';
commit;
