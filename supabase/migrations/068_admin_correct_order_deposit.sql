-- Allow an admin to correct the latest recorded deposit amount while a
-- transfer batch is still pending & awaiting customer action (issue_reported),
-- before the order has been released to the shop.
begin;

create or replace function public.admin_correct_order_deposit(
  p_order_id uuid,
  p_new_amount numeric
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_batch uuid;
  v_order public.orders;
  v_latest_ref text;
  v_required numeric;
  v_total numeric;
  v_note text;
  v_result jsonb;
begin
  perform public.require_admin();

  select coalesce(checkout_group_id, id)
    into strict v_batch
    from public.orders
   where id = p_order_id;

  perform 1
    from public.orders
   where coalesce(checkout_group_id, id) = v_batch
   order by id
   for update;

  select * into strict v_order
    from public.orders
   where id = p_order_id;

  if exists (
    select 1
      from public.orders
     where coalesce(checkout_group_id, id) = v_batch
       and (
         customer_id <> v_order.customer_id
         or status <> 'pending'
         or payment_status <> 'issue_reported'
       )
  ) then
    raise exception 'لا يمكن تصحيح المبلغ إلا للطلبات المعلّقة التي لم تُعتمد بعد';
  end if;

  if p_new_amount is null
     or p_new_amount <= 0
     or p_new_amount > 9999999999.99
     or p_new_amount <> round(p_new_amount, 2) then
    raise exception 'أدخل مبلغًا موجبًا حتى منزلتين عشريتين';
  end if;

  select reference
    into v_latest_ref
    from public.payment_references
   where batch = v_batch
   order by created_at desc, reference desc
   limit 1;

  if v_latest_ref is null then
    raise exception 'لا توجد دفعة مسجلة لتصحيحها';
  end if;

  update public.payment_references
     set amount = p_new_amount,
         actor = auth.uid()
   where reference = v_latest_ref;

  select sum(total)
    into v_required
    from public.orders
   where coalesce(checkout_group_id, id) = v_batch;

  select sum(amount)
    into v_total
    from public.payment_references
   where batch = v_batch;

  if v_total < v_required then
    v_note := format(
      'استلمنا %s ₪ من أصل %s ₪. حوّل المتبقي فقط (%s ₪) وأرفق إثبات الدفعة الجديدة.',
      v_total,
      v_required,
      v_required - v_total
    );
    v_result := public.admin_verify_order_payment(p_order_id, false, v_note, true);
  else
    v_result := public.admin_verify_order_payment(p_order_id, true, null, true);
    if v_total > v_required then
      insert into public.notifications (
        title, body, audience, target_user_id, sender_role, target_scope, metadata
      ) values (
        'حوالة زائدة',
        format('تم اعتماد الطلب. ستعيد الإدارة لك فرق الحوالة بقيمة %s ₪.', v_total - v_required),
        'customer',
        v_order.customer_id,
        'system',
        'user',
        jsonb_build_object(
          'route', '/customer/orders/' || p_order_id,
          'order_id', p_order_id,
          'event_type', 'excess_pending'
        )
      );
    end if;
  end if;

  return v_result || jsonb_build_object(
    'received', v_total,
    'missing', greatest(v_required - v_total, 0),
    'excess', greatest(v_total - v_required, 0)
  );
end;
$$;

revoke all on function public.admin_correct_order_deposit(uuid, numeric)
  from public, anon, authenticated;
grant execute on function public.admin_correct_order_deposit(uuid, numeric)
  to authenticated;

commit;
