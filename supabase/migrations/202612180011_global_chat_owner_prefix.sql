-- Decorative only. The owner role is independently checked on the server.
begin;

create function public.chat_owner_set_prefix(p_user_id uuid, p_prefix text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare v_actor uuid;
begin
    perform pg_catalog.pg_advisory_xact_lock(737310,9);
    v_actor := horizon_chat_private.require_actor();
    if not horizon_chat_private.is_owner(v_actor) then
        raise sqlstate 'PT403' using message = 'chat_owner_required';
    end if;
    if p_user_id is null or (
        p_prefix is not null and
        (p_prefix collate pg_catalog."C") not in ('Создатель','Сооснователь','Тестер')
    ) then
        raise sqlstate 'PT400' using message = 'chat_invalid_prefix';
    end if;
    update horizon_chat_private.profiles
    set chat_prefix=p_prefix,
        is_tester=is_tester or coalesce(pg_catalog.lower(chat_prefix) in ('тестер','tester'),false)
    where user_id=p_user_id
      and (chat_prefix collate pg_catalog."C") is distinct from (p_prefix collate pg_catalog."C");
    return found;
end;
$$;

revoke all on function public.chat_owner_set_prefix(uuid,text)
    from public, anon, authenticated, service_role;
grant execute on function public.chat_owner_set_prefix(uuid,text) to authenticated;

create or replace function horizon_chat_private.admin_people(p_query text, p_before_id uuid, p_staff_only boolean)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := horizon_chat_private.require_actor();
begin
    if not horizon_chat_private.is_owner(v_uid) then
        raise sqlstate 'PT403' using message = 'chat_owner_required';
    end if;
    if p_query is null or char_length(p_query)>24 or p_staff_only is null then
        raise sqlstate 'PT400' using message = 'chat_invalid_search';
    end if;
    return (select coalesce(pg_catalog.jsonb_agg(q order by q.id desc),'[]'::jsonb)
        from (select p.user_id as id,p.nickname,coalesce(a.capabilities,'{}'::text[]) as capabilities,
                     p.chat_prefix as prefix,p.is_tester
              from horizon_chat_private.profiles p
              join auth.users u on u.id=p.user_id
              left join horizon_chat_private.admins a on a.user_id=p.user_id
              where not horizon_chat_private.is_owner(p.user_id)
                and (u.email_confirmed_at is not null or a.user_id is not null)
                and (not p_staff_only or a.user_id is not null)
                and (p_before_id is null or p.user_id<p_before_id)
                and pg_catalog.strpos(pg_catalog.lower(p.nickname),pg_catalog.lower(p_query))>0
              order by p.user_id desc limit 40) q);
end;
$$;

notify pgrst, 'reload schema';
commit;
