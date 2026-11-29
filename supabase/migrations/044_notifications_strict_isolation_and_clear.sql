-- =============================================================================
-- Migration 044: Strict Notification Role & User Isolation + Clear All Support
-- =============================================================================
-- Fixes 4 critical notification isolation bugs:
-- 1) `notify_all_admins` previously inserted `audience = 'all'`, causing admin
--    alerts (e.g. new shop applications, settlements, credit alerts) to leak
--    into Customer and Shop notification queries. Now tags `sender_role = 'admin'`
--    and `target_scope = 'user'` with `target_user_id = admin.id`.
-- 2) `notifications_read` RLS previously allowed shop owners to read ALL
--    notifications where `shop_id` matched their shop — including personal
--    notifications sent TO customers (`target_user_id = customer_id`)!
--    Now a shop owner only reads notifications targeted to them, general shop
--    broadcasts, or broadcast offers they sent (`target_user_id is null`).
-- 3) Admins previously saw every single customer-to-shop order notification
--    and shop-to-customer order status update in their inbox. Now RLS isolates
--    personal notifications to their exact `target_user_id`.
-- 4) Adds `clear_my_notifications(p_ids uuid[])` so users can delete/clear
--    their notifications cleanly.
-- =============================================================================
begin;

-- 1) Fix existing admin notifications that were mistakenly tagged audience='all'
update public.notifications
set audience = 'shop'
where target_user_id is not null
  and target_scope = 'user'
  and audience = 'all'
  and (
    coalesce(metadata->>'route', '') like '/admin%'
    or target_user_id in (select id from public.profiles where role = 'admin')
  );

-- 2) Update `notify_all_admins` so admin alerts are strictly scoped to admin users
create or replace function public.notify_all_admins(
  p_title text,
  p_body text,
  p_metadata jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.notifications (
    title,
    body,
    audience,
    created_by,
    target_user_id,
    sender_role,
    target_scope,
    metadata
  )
  select
    p_title,
    p_body,
    'shop',
    auth.uid(),
    pr.id,
    'system',
    'user',
    coalesce(p_metadata, '{}'::jsonb)
  from public.profiles pr
  where pr.role = 'admin'
    and pr.is_active = true
    and pr.id is distinct from auth.uid();
end;
$$;

-- 3) Strict Row-Level Security (RLS) policy on `public.notifications`
drop policy if exists "notifications_read" on public.notifications;
create policy "notifications_read"
  on public.notifications for select
  using (
    -- A) Personal notifications (order confirmations, status updates, shop approvals, admin alerts):
    --    ONLY the exact targeted user can read them!
    (
      target_user_id is not null
      and target_user_id = auth.uid()
    )
    or
    -- B) Broadcast notifications (target_user_id IS NULL):
    (
      target_user_id is null
      and (
        -- Admin sees all admin/platform broadcasts
        (
          public.current_user_role() = 'admin'
          and (sender_role = 'admin' or audience = 'all')
        )
        or
        -- Shop owner sees broadcasts they sent to their customers + platform broadcasts to shops/all
        (
          public.current_user_role() = 'shop'
          and (
            (
              sender_role = 'shop'
              and shop_id is not null
              and shop_id in (select id from public.shops where owner_id = auth.uid())
            )
            or (
              target_scope in ('audience', 'region')
              and audience in ('all', 'shop')
            )
          )
        )
        or
        -- Customer sees general customer/all broadcasts + shop_customers broadcasts from shops they ordered from
        (
          public.current_user_role() = 'customer'
          and (
            (
              target_scope in ('audience', 'all_customers', 'region')
              and audience in ('all', 'customer')
            )
            or (
              target_scope = 'shop_customers'
              and shop_id is not null
              and exists (
                select 1 from public.orders o
                where o.shop_id = notifications.shop_id
                  and o.customer_id = auth.uid()
              )
            )
          )
        )
      )
    )
  );

-- 4) Allow users to delete their own personal notifications or notifications they sent
drop policy if exists "notifications_delete_own" on public.notifications;
create policy "notifications_delete_own"
  on public.notifications for delete
  to authenticated
  using (
    target_user_id = auth.uid()
    or created_by = auth.uid()
    or (
      public.current_user_role() = 'admin'
      and target_user_id is null
      and sender_role = 'admin'
    )
  );

-- 5) RPC to clear/dismiss notifications for the current user
create or replace function public.clear_my_notifications(p_ids uuid[])
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null or p_ids is null or array_length(p_ids, 1) is null then
    return;
  end if;

  -- Mark all as read so unread counts stay zero
  insert into public.notification_reads (user_id, notification_id, read_at)
  select v_uid, n.id, now()
  from public.notifications n
  where n.id = any(p_ids)
  on conflict (user_id, notification_id) do nothing;

  -- Delete personal notifications targeted solely to this user
  delete from public.notifications
  where id = any(p_ids)
    and target_user_id = v_uid;
end;
$$;

revoke all on function public.clear_my_notifications(uuid[]) from public, anon, authenticated;
grant execute on function public.clear_my_notifications(uuid[]) to authenticated;

notify pgrst, 'reload schema';
commit;
