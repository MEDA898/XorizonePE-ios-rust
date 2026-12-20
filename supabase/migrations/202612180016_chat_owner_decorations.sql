-- Update one decorative prefix pair atomically. Permissions are separate.
begin;

create function public.chat_owner_set_decorations(
    p_user_id uuid, p_prefix text, p_is_tester boolean, p_keep_prefix boolean)
returns boolean language plpgsql security definer set search_path = '' as $$
declare v_actor uuid;
begin
    perform pg_catalog.pg_advisory_xact_lock(737310,9);
    v_actor := horizon_chat_private.require_actor();
    if not horizon_chat_private.is_owner(v_actor) then
        raise sqlstate 'PT403' using message = 'chat_owner_required';
    end if;
    if p_user_id is null or p_is_tester is null or p_keep_prefix is null or
       (not p_keep_prefix and p_prefix is not null and
        (p_prefix collate pg_catalog."C") not in ('Создатель','Сооснователь')) then
        raise sqlstate 'PT400' using message = 'chat_invalid_prefix';
    end if;
    update horizon_chat_private.profiles p
       set chat_prefix=case when p_keep_prefix then p.chat_prefix else p_prefix end,
           is_tester=p_is_tester
     where p.user_id=p_user_id
       and (p.is_tester is distinct from p_is_tester or
            (not p_keep_prefix and
             (p.chat_prefix collate pg_catalog."C") is distinct from (p_prefix collate pg_catalog."C")));
    return found;
end;
$$;
revoke all on function public.chat_owner_set_decorations(uuid,text,boolean,boolean)
    from public, anon, authenticated, service_role;
grant execute on function public.chat_owner_set_decorations(uuid,text,boolean,boolean) to authenticated;
notify pgrst, 'reload schema';
commit;
