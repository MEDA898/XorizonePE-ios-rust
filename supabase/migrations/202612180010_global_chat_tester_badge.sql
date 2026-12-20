-- A cosmetic mark, completely independent of server moderation roles.
begin;
alter table horizon_chat_private.profiles
    add column is_tester boolean not null default false;

create or replace function horizon_chat_private.appearance(p_uid uuid, p_custom text) returns jsonb
language sql stable security invoker set search_path = '' as $$
    select pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
        'custom_avatar',p_custom,
        'is_admin',case when horizon_chat_private.is_owner(p_uid) or
            exists (select 1 from horizon_chat_private.admins a where a.user_id = p_uid) then true end,
        'chat_blocked',(select true from horizon_chat_private.chat_bans b where b.user_id = p_uid),
        'is_tester',(select true from horizon_chat_private.profiles p where p.user_id=p_uid and p.is_tester)))
$$;

create function public.chat_owner_set_tester(p_user_id uuid, p_enabled boolean)
returns boolean language plpgsql security definer set search_path = '' as $$
declare v_actor uuid;
begin
    perform pg_catalog.pg_advisory_xact_lock(737310,9);
    v_actor := horizon_chat_private.require_actor();
    if not horizon_chat_private.is_owner(v_actor) then
        raise sqlstate 'PT403' using message = 'chat_owner_required';
    end if;
    if p_user_id is null or p_enabled is null then
        raise sqlstate 'PT400' using message = 'chat_invalid_badge';
    end if;
    update horizon_chat_private.profiles
    set is_tester=p_enabled
    where user_id=p_user_id and is_tester is distinct from p_enabled;
    return found;
end;
$$;
revoke all on function public.chat_owner_set_tester(uuid,boolean) from public, anon, authenticated, service_role;
grant execute on function public.chat_owner_set_tester(uuid,boolean) to authenticated;
notify pgrst, 'reload schema';
commit;
