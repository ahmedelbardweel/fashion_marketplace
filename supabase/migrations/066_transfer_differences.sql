-- Apply after 065_dispatch_and_transfers.sql. Amounts in ILS, rounded to agorot.
begin;

-- A batch may now have many deposits, but each incoming reference remains unique.
alter table public.payment_references drop constraint payment_references_batch_key;
create index payment_references_batch_idx on public.payment_references(batch,created_at);
create index payment_references_proof_idx on public.payment_references(proof);
create index orders_payment_batch_idx on public.orders ((coalesce(checkout_group_id,id)));

alter table public.market_payments
  drop constraint market_payments_kind_check,
  add column difference_batch uuid unique,
  add constraint market_payments_kind_check
    check(kind in ('shop','carrier','refund','excess','partial_cancel')),
  add constraint payment_difference_kind
    check((difference_batch is not null) = (kind in ('excess','partial_cancel')));

-- Totals are always computed from the server-side order rows, never copied from
-- group_total or counted once per shop. Product refunds are independent.
create view public.transfer_balances with (security_invoker=true) as
with batches as (
  select coalesce(checkout_group_id,id) as batch, customer_id,
    array_agg(id order by id) as ids, sum(total) as required_amount,
    max(phone) as phone, bool_and(status='pending') as open_batch,
    bool_and(payment_status='issue_reported') as awaiting_customer,
    bool_and(payment_status='verified') as released
  from public.orders group by coalesce(checkout_group_id,id),customer_id
), deposits as (
  select batch,sum(amount) as received, max(created_at) as last_payment
  from public.payment_references group by batch
)
select b.*, coalesce(d.received,0) as received,d.last_payment,
  case when b.open_batch then greatest(b.required_amount-coalesce(d.received,0),0) else 0 end as missing,
  greatest(coalesce(d.received,0)-b.required_amount,0) as excess,
  p.kind as return_kind,p.amount as returned,p.reference as return_reference,
  p.proof as return_proof,p.created_at as returned_at
from batches b left join deposits d on d.batch=b.batch
left join public.market_payments p on p.difference_batch=b.batch;
revoke all on public.transfer_balances from public,anon,authenticated;

create function public.transfer_summary(p_order_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public as $$
declare
  v_batch uuid;
  v_customer uuid;
  summary jsonb;
begin
  select coalesce(checkout_group_id,id),customer_id into v_batch,v_customer
    from orders where id=p_order_id;
  if not found or auth.uid() is null or
     (v_customer<>auth.uid() and current_user_role() is distinct from 'admin') then
    raise exception 'الطلب غير متاح';
  end if;
  select to_jsonb(b) || jsonb_build_object('receipts',coalesce((
      select jsonb_agg(jsonb_build_object('amount',amount,'reference',reference,
        'proof',proof,'created_at',created_at) order by created_at,reference)
      from payment_references where batch=v_batch
    ),'[]'::jsonb)) into summary
    from transfer_balances b where b.batch=v_batch and b.customer_id=v_customer;
  return summary;
end;
$$;

-- A receipt is reviewed by the platform once per checkout, not per shop.
create or replace function public.trg_notify_on_order_payment_update()
returns trigger language plpgsql security definer set search_path=public as $$
declare
  v_title text;
  v_body text;
  v_event text;
begin
  if new.payment_status is not distinct from old.payment_status
     or new.payment_status not in ('verified','issue_reported') then
    return new;
  end if;
  if new.checkout_group_id is not null and exists(
    select from orders where checkout_group_id=new.checkout_group_id and id<new.id
  ) then return new; end if;
  if new.payment_status='verified' then
    v_title:='اكتمل الدفع';
    v_body:='أكدت الإدارة استلام كامل المبلغ وأرسلت الطلب للتجهيز.';
    v_event:='payment_verified';
  else
    v_title:='متابعة الدفع مع الإدارة';
    v_body:=coalesce(new.payment_issue_note,'راجع إثبات التحويل في تفاصيل الطلب.');
    v_event:='payment_issue';
  end if;
  insert into notifications(title,body,audience,target_user_id,sender_role,target_scope,metadata)
    values(v_title,v_body,'customer',new.customer_id,'system','user',
      jsonb_build_object('route','/customer/orders/'||new.id,'order_id',new.id,'event_type',v_event));
  return new;
end;
$$;

-- The old call took the order total as the amount paid. Only allow explicit
-- amounts now. Lock every sibling in a consistent order before making decisions.
revoke execute on function public.review_transfer(uuid,boolean,text,boolean)
  from public,anon,authenticated;

create function public.record_order_deposit(
  p_order_id uuid, p_proof text, p_received numeric, p_reference text, p_issue text
) returns jsonb language plpgsql security definer set search_path=public as $$
declare
  v_batch uuid;
  v_order orders;
  v_required numeric;
  v_total numeric;
  v_ids uuid[];
  v_ref text:=lower(btrim(p_reference));
  v_note text:=nullif(btrim(p_issue),'');
  v_result jsonb;
begin
  perform require_admin();
  select coalesce(checkout_group_id,id) into strict v_batch from orders where id=p_order_id;
  perform 1 from orders where coalesce(checkout_group_id,id)=v_batch order by id for update;
  select * into strict v_order from orders where id=p_order_id;
  if p_proof is null or exists(
    select from orders where coalesce(checkout_group_id,id)=v_batch
    and (customer_id<>v_order.customer_id or status<>'pending'
      or payment_status<>'pending_verification' or payment_receipt_url is distinct from p_proof)
  ) then raise exception 'تغيّرت حالة الطلب أو الإثبات. حدّث الصفحة قبل المراجعة'; end if;

  if p_received is null then
    if v_note is null then raise exception 'اكتب سبب طلب تصحيح الإثبات'; end if;
    return admin_verify_order_payment(p_order_id,false,v_note,true);
  end if;
  if p_received<=0 or p_received>9999999999.99 or p_received<>round(p_received,2)
     or coalesce(length(v_ref),0) not between 1 and 120 then
    raise exception 'تحقق من المبلغ الفعلي ورقم العملية';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_proof,0));
  if exists(select from payment_references where proof=p_proof) then
    raise exception 'هذا الإثبات محسوب ضمن دفعة سابقة';
  end if;
  select sum(total),array_agg(id order by id) into v_required,v_ids
    from orders where coalesce(checkout_group_id,id)=v_batch;
  insert into payment_references(reference,batch,amount,proof,order_ids)
    values(v_ref,v_batch,p_received,p_proof,v_ids)
    on conflict(reference) do nothing;
  if not found then raise exception 'رقم العملية مسجل سابقاً. لم تُضف دفعة أخرى'; end if;
  select sum(amount) into v_total from payment_references where batch=v_batch;
  if v_total<v_required then
    v_note:=format('استلمنا %s ₪ من أصل %s ₪. حوّل المتبقي فقط (%s ₪) وأرفق إثبات الدفعة الجديدة.',
                   v_total,v_required,v_required-v_total);
    v_result:=admin_verify_order_payment(p_order_id,false,v_note,true);
  else
    v_result:=admin_verify_order_payment(p_order_id,true,null,true);
    if v_total>v_required then
      insert into notifications(title,body,audience,target_user_id,sender_role,target_scope,metadata)
      values('حوالة زائدة',format('تم اعتماد الطلب. ستعيد الإدارة لك فرق الحوالة بقيمة %s ₪.',v_total-v_required),
        'customer',v_order.customer_id,'system','user',
        jsonb_build_object('route','/customer/orders/'||p_order_id,'order_id',p_order_id,'event_type','excess_pending'));
    end if;
  end if;
  return v_result || jsonb_build_object('received',v_total,'missing',greatest(v_required-v_total,0),
                                        'excess',greatest(v_total-v_required,0));
end;
$$;

-- A new receipt can only follow a request for correction or a short payment.
-- Keep all shops on the original receiving account and preserve earlier proofs.
create or replace function public.customer_resubmit_payment_receipt(
  p_order_id uuid,p_receipt_url text,p_payment_method_id uuid default null
) returns public.orders language plpgsql security definer set search_path=public as $$
declare
  v_batch uuid;
  v_order orders;
  v_path text:=trim(p_receipt_url);
begin
  select coalesce(checkout_group_id,id) into v_batch from orders
    where id=p_order_id and customer_id=auth.uid();
  if not found then raise exception 'الطلب غير متاح'; end if;
  perform 1 from orders where coalesce(checkout_group_id,id)=v_batch order by id for update;
  if v_path is null or exists(select from orders where coalesce(checkout_group_id,id)=v_batch
     and (status<>'pending' or payment_status<>'issue_reported' or customer_id<>auth.uid()
       or (p_payment_method_id is not null and payment_method_id is distinct from p_payment_method_id))) then
    raise exception 'لا يمكن إضافة إثبات الآن. حدّث حالة الطلب';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(v_path,0));
  if exists(select from payment_references where proof=v_path)
     or exists(select from orders where payment_receipt_url=v_path) then
    raise exception 'ارفع صورة جديدة للدفعة';
  end if;
  -- guard_dispatch verifies ownership in the private bucket and archives the old receipt.
  update orders set payment_receipt_url=v_path,payment_status='pending_verification',
    payment_issue_note=null,updated_at=now() where coalesce(checkout_group_id,id)=v_batch;
  select * into strict v_order from orders where id=p_order_id;
  return v_order;
end;
$$;

-- Block ordinary cancellation when the customer already paid part of the batch.
create function public.protect_partial_deposit() returns trigger
language plpgsql security definer set search_path=public as $$
declare v_batch uuid:=coalesce(old.checkout_group_id,old.id);
begin
  if new.status='cancelled' and old.status='pending' and old.payment_status<>'verified'
     and exists(select from payment_references where batch=v_batch)
     and not exists(select from market_payments where difference_batch=v_batch and kind='partial_cancel') then
    raise exception 'يوجد مبلغ مدفوع. وثّق إرجاعه من المالية ← فروقات الحوالات قبل الإلغاء';
  end if;
  return new;
end;
$$;
create trigger protect_partial_deposit before update of status on public.orders
  for each row execute function public.protect_partial_deposit();

create function public.refund_transfer_difference(
  p_batch uuid,p_kind text,p_amount numeric,p_reference text,p_proof text
) returns void language plpgsql security definer set search_path=public as $$
declare
  b transfer_balances;
  v_amount numeric;
  v_ref text:=lower(trim(p_reference));
begin
  perform require_admin();
  perform 1 from orders where coalesce(checkout_group_id,id)=p_batch order by id for update;
  select * into strict b from transfer_balances where batch=p_batch;
  if b.returned is not null then raise exception 'تم تسجيل رد المبلغ من قبل'; end if;
  if p_kind='excess' and b.released and b.excess>0 then
    v_amount:=b.excess;
  elsif p_kind='partial_cancel' and b.open_batch and b.awaiting_customer and b.missing>0 and b.received>0 then
    v_amount:=b.received;
  else
    raise exception 'تغيّرت حالة الحوالة. راجع الدفعات قبل رد المبلغ';
  end if;
  if p_amount is distinct from v_amount or coalesce(length(v_ref),0) not between 1 and 120
     or not exists(select from storage.objects where bucket_id='settlement-proofs'
         and name=p_proof and split_part(name,'/',1)=auth.uid()::text) then
    raise exception 'تحقق من مبلغ الإرجاع ومرجع العملية والإثبات';
  end if;
  insert into market_payments(kind,amount,reference,proof,order_ids,difference_batch)
    values(p_kind,v_amount,v_ref,p_proof,b.ids,p_batch);
  if p_kind='partial_cancel' then
    update orders set status='cancelled',payment_issue_note=null,updated_at=now() where id=any(b.ids);
  end if;
  insert into notifications(title,body,audience,target_user_id,sender_role,target_scope,metadata)
    values(case when p_kind='excess' then 'تم رد فرق الحوالة' else 'تم إلغاء الطلب ورد الدفعات' end,
      format('أُعيد لك %s ₪. يمكنك عرض الإثبات من تفاصيل الطلب.',v_amount),
      'customer',b.customer_id,'system','user',
      jsonb_build_object('route','/customer/orders/'||b.ids[1],'order_id',b.ids[1],'event_type','difference_refunded'));
end;
$$;

-- Only the customer owning the batch may see its difference refund receipt.
create function public.owns_difference_proof(p_path text) returns boolean
language sql stable security definer set search_path=public as $$
  select exists(select from market_payments m join orders o on o.id=m.order_ids[1]
    where m.difference_batch is not null and m.proof=p_path and o.customer_id=auth.uid())
$$;
create policy difference_proof_owner on storage.objects for select to authenticated
using(bucket_id='settlement-proofs' and public.owns_difference_proof(name));

create function public.admin_transfer_differences() returns jsonb
language plpgsql stable security definer set search_path=public as $$
begin
  perform require_admin();
  return coalesce((
    select jsonb_agg(to_jsonb(b)||jsonb_build_object('customer',p.full_name)
                     order by b.returned_at nulls first,b.last_payment desc)
    from transfer_balances b join profiles p on p.id=b.customer_id
    where b.received>0 and (b.excess>0 or b.missing>0 or b.returned is not null)
  ),'[]'::jsonb);
end;
$$;

create function public.operation_counts_with_differences(is_admin boolean) returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  v_counts jsonb:=operation_counts(is_admin);
  v_due int;
begin
  if is_admin then
    perform require_admin();
    select count(*) into v_due from transfer_balances where released and excess>0 and returned is null;
    v_counts:=v_counts||jsonb_build_object('3',(v_counts->>'3')::int+v_due);
  end if;
  return v_counts;
end;
$$;

revoke execute on function public.transfer_summary(uuid),
  public.record_order_deposit(uuid,text,numeric,text,text),
  public.refund_transfer_difference(uuid,text,numeric,text,text),
  public.admin_transfer_differences(),public.operation_counts_with_differences(boolean),
  public.owns_difference_proof(text),public.customer_resubmit_payment_receipt(uuid,text,uuid)
  from public,anon;
grant execute on function public.transfer_summary(uuid),
  public.record_order_deposit(uuid,text,numeric,text,text),
  public.refund_transfer_difference(uuid,text,numeric,text,text),
  public.admin_transfer_differences(),public.operation_counts_with_differences(boolean),
  public.owns_difference_proof(text),public.customer_resubmit_payment_receipt(uuid,text,uuid)
  to authenticated;
notify pgrst,'reload schema';
commit;
