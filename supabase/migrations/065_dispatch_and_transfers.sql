begin;
-- All writes go through authenticated, role-checked functions.
create table public.dispatch_settings(singleton boolean primary key default true check(singleton), fee numeric(10,2) not null check(fee>=0), carrier text not null);
insert into public.dispatch_settings values(true,10,'');
create table public.transfer_accounts(shop_id uuid primary key references public.shops, recipient text not null, approved boolean default false);
create table public.weekly_transfers(id uuid primary key default gen_random_uuid(), shop_id uuid references public.shops not null, recipient text not null, amount numeric(14,2) not null check(amount>0), reference text unique not null, proof text unique not null, created_at timestamptz default now(), state text default 'sent', actor uuid default auth.uid());
create table public.order_events(id bigint generated always as identity primary key, order_id uuid references public.orders, shop_id uuid references public.shops, action text not null, detail text, actor uuid default auth.uid(), created_at timestamptz default now());
alter table public.dispatch_settings enable row level security;
alter table public.transfer_accounts enable row level security;
alter table public.weekly_transfers enable row level security;
alter table public.order_events enable row level security;
alter table public.orders add column dispatch text, add column pickup text, add column received_at timestamptz, add column disputed boolean not null default false, add column refund_ref text unique, add column carrier_cost numeric(10,2) check(carrier_cost>=0), add column transfer_id uuid references public.weekly_transfers;
-- New orders use net payouts. Legacy completed orders stay outside the new cycle.
alter table public.dispatch_settings add column rate numeric(5,2) not null default 0 check(rate between 0 and 100);
alter table public.orders
  add column returned_fee numeric(10,2) not null default 0 check(returned_fee>=0),
  add column refund_amount numeric(12,2),
  add column changed_mind boolean not null default false,
  add column market_order boolean not null default false;
alter table public.orders alter column market_order set default true;
create table public.carrier_charges(
  id uuid primary key default gen_random_uuid(),
  order_id uuid references public.orders not null,
  leg text not null check(leg in ('outbound','return')),
  amount numeric(12,2) not null check(amount>0),
  payment_id uuid,
  created_at timestamptz not null default now(),
  unique(order_id,leg)
);
create table public.market_payments(
 id uuid primary key default gen_random_uuid(),
 kind text not null check(kind in ('shop','carrier','refund')),
 amount numeric(14,2) not null check(amount>=0),
 reference text unique not null,
 proof text unique not null,
 order_ids uuid[] not null,
 actor uuid not null default auth.uid(),
 created_at timestamptz default now()
);
alter table public.carrier_charges add foreign key(payment_id) references public.market_payments;
alter table public.carrier_charges enable row level security;
alter table public.market_payments enable row level security;
create table public.payout_reversals(
  order_id uuid primary key references public.orders,
  shop_id uuid not null references public.shops,
  amount numeric(12,2) not null check(amount>=0),
  deducted_from uuid references public.weekly_transfers,
  created_at timestamptz default now()
);
alter table public.payout_reversals enable row level security;
-- Commission is deducted once at settlement, never billed back to the shop.
drop trigger if exists orders_commission_after_trg on public.orders;
create or replace function public.orders_commission_before_fn()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if tg_op='INSERT' then
   select rate into new.commission_rate from dispatch_settings;
   new.commission_type:='percentage';
   new.commission_fixed_fee:=0;
   new.platform_commission:=round(new.subtotal*new.commission_rate/100,2);
   new.shop_net_amount:=new.subtotal-new.platform_commission;
 end if;
 new.commission_status:=case when new.refund_ref is not null or new.status='cancelled' then 'void'
 when new.status='delivered' then 'due' else 'pending' end;
 return new;
end $$;
revoke execute on function public.admin_record_shop_payout(uuid,numeric,text,text,text,text) from public,anon,authenticated;
-- Existing delivery runs can still be completed without re-paying delivered orders.
update public.orders set dispatch='transit' where status='shipped' and payment_status='verified';

create index orders_unsettled on public.orders(shop_id,received_at) where transfer_id is null;
alter policy orders_shop_own on public.orders using(payment_status in ('verified','not_required') and shop_id in(select id from public.shops where owner_id=auth.uid()));
revoke execute on function public.shop_verify_order_payment(uuid,boolean,text),public.shop_update_delivery_fee(numeric),public.shop_set_order_delivery_schedule(uuid,timestamptz,text,text) from public,anon,authenticated;
create function public.enforce_platform_fee() returns trigger language plpgsql security definer set search_path=public as $$
begin
 select fee into new.delivery_fee from dispatch_settings;
 return new;
end $$;
create trigger platform_fee before insert or update of delivery_fee on public.shops for each row execute function public.enforce_platform_fee();
update public.shops set delivery_fee=10;

create function public.checkout_shipments(shipments jsonb, address_text text, contact text, note text, method uuid, receipt text, expected numeric)
returns void language plpgsql security definer set search_path=public as $$
declare
 batch uuid:=gen_random_uuid(); n int:=jsonb_array_length(shipments); shipment jsonb; item jsonb; result orders; amount numeric:=0;
begin
 if auth.uid() is null or coalesce(n,0)<1 or nullif(trim(address_text),'') is null or nullif(trim(contact),'') is null then raise exception 'بيانات الطلب ناقصة'; end if;
 perform pg_advisory_xact_lock(hashtextextended(receipt,0));
 if exists(select from orders where payment_receipt_url=receipt) then raise exception 'تم استخدام الإثبات مسبقاً'; end if;
 for shipment in select value from jsonb_array_elements(shipments) order by value->>'shop' loop
 if coalesce(jsonb_array_length(shipment->'items'),0)=0 then raise exception 'السلة فارغة'; end if;
 for item in select value from jsonb_array_elements(shipment->'items') loop
 if coalesce((item->>'quantity')::int,0)<1 or not exists(select from products p where p.id=(item->>'product_id')::uuid and p.shop_id=(shipment->>'shop')::uuid and p.price=(item->>'unit_price')::numeric and p.status='published'
 and (case when nullif(item->>'variant_id','') is null then not exists(select from product_variants
    where product_id=p.id) else exists(select from product_variants
    where product_id=p.id and is_active and id=(item->>'variant_id')::uuid) end)) then
    raise exception 'راجع السعر والمقاس وتوفر المنتج'; end if;
 end loop;
 result:=customer_place_order((shipment->>'shop')::uuid,shipment->'items',address_text,contact,note,'shop_delivery',method,receipt,case when n>1 then batch end,expected,n);
 amount:=amount+result.total;
 end loop;
 if amount is distinct from round(expected,2) then raise exception 'تغير الإجمالي، حدّث السلة'; end if;
end $$;
revoke execute on function public.customer_place_order(uuid,jsonb,text,text,text,text,uuid,text,uuid,numeric,integer) from public,anon,authenticated;

create function public.guard_dispatch() returns trigger language plpgsql security definer set search_path=public as $$
begin
 if tg_op='INSERT' or new.payment_receipt_url is distinct from old.payment_receipt_url then
 if not exists(select from storage.objects where bucket_id='checkout-proofs' and 'private:'||name=new.payment_receipt_url and split_part(name,'/',1)=new.customer_id::text) then raise exception 'إثبات غير متاح'; end if;
 if tg_op='UPDATE' then
  if old.payment_status<>'issue_reported' then raise exception 'التصحيح غير مطلوب'; end if;
  perform notify_all_admins('تصحيح حوالة','تم إرفاق إثبات جديد',jsonb_build_object('route','/admin/orders','order_id',old.id));
  insert into order_events(order_id,shop_id,action,detail) values(old.id,old.shop_id,'previous_receipt',old.payment_receipt_url);
 end if;
end if;
if tg_op='INSERT' then
 select g.delivery_fee into new.delivery_fee from gaza_regions g left join gaza_regions parent on g.parent_id=parent.id
 where g.is_active and g.is_delivery_available and (g.name=split_part(new.delivery_address,' — ',1) or parent.name||' · '||g.name=split_part(new.delivery_address,' — ',1))
 order by g.parent_id nulls first,g.sort_order limit 1;
 if not found then raise exception 'منطقة التوصيل غير متاحة'; end if;
 new.total:=new.subtotal+new.delivery_fee;
 select concat_ws(' • ',s.name,s.city,s.address,coalesce(s.phone,p.phone)) into new.pickup from shops s join profiles p on p.id=s.owner_id where s.id=new.shop_id;
 return new;
 end if;
 if old.payment_status='verified' and (new.payment_status<>'verified' or new.payment_receipt_url is distinct from old.payment_receipt_url) then raise exception 'تم اعتماد الحوالة مسبقاً'; end if;
 if new.payment_status='verified' and old.payment_status<>'verified' then
 if old.status='cancelled' then raise exception 'طلب ملغى'; end if;
 new.status:='confirmed';
 insert into notifications(title,body,audience,target_user_id,shop_id,sender_role,target_scope,metadata)
 select 'طلب مدفوع جديد','راجع الطلب وابدأ التجهيز','shop',owner_id,id,'system','user',jsonb_build_object('event_type','order_created','route','/shop/orders/'||new.id,'order_id',new.id) from shops where id=new.shop_id;
 elsif new.status is distinct from old.status then
 if not coalesce(((old.status='confirmed' and new.status='processing' and new.payment_status='verified') or
 (old.status='processing' and old.dispatch='coordinated' and new.status='shipped' and new.dispatch='transit') or
 (old.status='shipped' and new.status='delivered' and new.received_at is not null) or
 (old.status in ('pending','confirmed','processing','shipped') and new.status='cancelled')),false) then raise exception 'انتقال غير مسموح، راجع إدارة التوصيل'; end if;
 if new.status='cancelled' then
 update product_variants v set stock=stock+x.qty from (select variant_id,sum(quantity) qty from order_items where order_id=new.id group by variant_id)x where x.variant_id=v.id;
 new.dispatch:=null;
 end if;
 end if;
 return new;
end $$;
create trigger guard_dispatch before insert or update on public.orders for each row execute function public.guard_dispatch();

create function public.shop_mark_ready(p_order_id uuid) returns public.orders
language plpgsql security definer set search_path=public as $$
declare r orders; sid uuid:=require_approved_shop();
begin
 update orders set dispatch='ready',updated_at=now()
 where id=p_order_id and shop_id=sid and status='processing' and payment_status='verified' and dispatch is null
 returning * into r;
 if not found then raise exception 'حدّث الطلب للتحقق من حالته'; end if;
 perform notify_all_admins('طلب جاهز للاستلام','نسّق الاستلام مع شركة التوصيل',jsonb_build_object('route','/admin/delivery','order_id',r.id));
 return r;
end $$;
grant execute on function public.shop_mark_ready(uuid) to authenticated;
create or replace function public.shop_update_order_status(p_order_id uuid,p_status public.order_status) returns public.orders language plpgsql security definer set search_path=public as $$
declare r orders; sid uuid:=require_approved_shop();
begin
 select * into r from orders where id=p_order_id and shop_id=sid and payment_status='verified' for update;
 if not found then raise exception 'الطلب غير متاح'; end if;
 if (p_status='processing' and r.status='confirmed') or (p_status='cancelled' and r.status in ('confirmed','processing')) or (p_status='shipped' and r.dispatch='coordinated') then
 update orders set status=p_status,dispatch=case when p_status='shipped' then 'transit' end,updated_at=now() where id=r.id returning * into r;
 else raise exception 'حدّث الطلب وانتظر تنسيق الإدارة'; end if;
 return r;
end $$;

-- Only customers and admins receive checkout notifications before verification.
create or replace function public.trg_notify_on_order_insert() returns trigger language plpgsql security definer set search_path=public as $$
begin
 if new.checkout_group_id is null or not exists(select from orders where checkout_group_id=new.checkout_group_id and id<>new.id) then
 perform notify_all_admins('حوالة للمراجعة','راجع المبلغ والإثبات قبل تأكيد الطلب',jsonb_build_object('route','/admin/orders','order_id',new.id,'event_type','transfer_review'));
 end if;
 insert into notifications(title,body,audience,target_user_id,sender_role,target_scope,metadata)
 values('استلمنا طلبك','الحوالة بانتظار مراجعة الإدارة','customer',new.customer_id,'system','user',jsonb_build_object('route','/customer/orders/'||new.id,'order_id',new.id));
 return new;
end $$;

create table public.payment_references(
 reference text primary key, batch uuid unique not null, actor uuid default auth.uid(), created_at timestamptz default now(),
 amount numeric(14,2) not null, proof text not null, order_ids uuid[] not null
);
alter table public.payment_references enable row level security;

create function public.operations_data(is_admin boolean) returns jsonb language plpgsql security definer set search_path=public as $$
declare sid uuid;
begin
 if is_admin then perform require_admin(); else sid:=require_approved_shop(); end if;
 return jsonb_build_object(
 'settings',case when is_admin then (select to_jsonb(d) from dispatch_settings d) end,
 'shops',(select coalesce(jsonb_agg(jsonb_build_object('id',s.id,
      'name',s.name,
      'deduction',(select coalesce(sum(b.amount),0) from payout_reversals b
    where b.shop_id=s.id and deducted_from is null),
      'recipient',a.recipient,
      'approved',a.approved) order by s.name),'[]') from shops s left join transfer_accounts a on a.shop_id=s.id
    where (is_admin or s.id=sid) and (s.status='approved' or exists(select from orders x
    where x.shop_id=s.id and x.payment_status='verified'))),
 'orders',(select coalesce(jsonb_agg(jsonb_build_object('id',o.id,
      'shop',o.shop_id,
      'name',s.name,
      'amount',o.shop_net_amount,
      'gross',o.subtotal,
      'commission',o.platform_commission,
      'rate',o.commission_rate,
      'returned',o.refund_amount,
      'return_cost',o.returned_fee,
      'changed',o.changed_mind,
      'status',o.status,
      'fee',o.delivery_fee,
      'cost',carrier_cost,
      'dispatch',dispatch,
      'pickup',case when is_admin then coalesce(pickup,concat_ws(' • ',s.name,s.city,s.address,s.phone)) end,
      'destination',case when is_admin then concat_ws(' • ',p.full_name,o.delivery_address,o.phone) end,
      'reason',case when disputed then (select detail from order_events e
    where e.order_id=o.id and e.action in ('dispute','late_dispute') order by e.id desc limit 1) end,
      'held',disputed,
      'refund',refund_ref is not null,
      'deducted_from',(select b.deducted_from from payout_reversals b
    where b.order_id=o.id),
      'transfer',transfer_id,
      'available',coalesce(received_at<=now()-interval '48 hours',false),
      'date',received_at) order by o.created_at desc),'[]') from orders o join shops s on s.id=o.shop_id left join profiles p on p.id=o.customer_id
    where (is_admin or o.shop_id=sid) and payment_status='verified' and (market_order or received_at is not null or dispatch is not null or status not in ('delivered','cancelled'))),
 'subscriptions',case when is_admin then (select coalesce(sum(amount),0) from shop_subscriptions where status='approved') end,
 'charges',case when is_admin then (select coalesce(jsonb_agg(to_jsonb(c) order by c.created_at desc),'[]') from carrier_charges c) else '[]'::jsonb end,
 'incomes',case when is_admin then (select coalesce(jsonb_agg(to_jsonb(m)||jsonb_build_object('kind','income') order by m.created_at desc),'[]') from payment_references m) else '[]'::jsonb end,
 'payments',case when is_admin then (select coalesce(jsonb_agg(to_jsonb(m) order by m.created_at desc),'[]') from market_payments m) else '[]'::jsonb end,
 'transfers',(select coalesce(jsonb_agg(to_jsonb(t) order by created_at desc),'[]') from weekly_transfers t where is_admin or t.shop_id=sid));
end $$;

create function public.operations_act(op text, target uuid default null, detail text default '', value_num numeric default null, proof_path text default null, ids uuid[] default null, expected_account text default null) returns void language plpgsql security definer set search_path=public as $$
declare r orders; sid uuid; account transfer_accounts; tid uuid; total_due numeric; n int;
begin
 if auth.uid() is null then raise exception 'سجّل الدخول'; end if;
 detail:=trim(detail);
 if op in ('account','ack','problem') then
 sid:=require_approved_shop();
 if op='account' and length(detail)>5 then
 insert into transfer_accounts values(sid,detail,false) on conflict(shop_id) do update set recipient=excluded.recipient,approved=false;
 elsif op in ('ack','problem') then
 update weekly_transfers set state=op where id=target and shop_id=sid and state='sent';
 if not found then raise exception 'الحوالة غير متاحة'; end if;
 if op='problem' then perform notify_all_admins('مشكلة في حوالة محل','راجع سجل الحوالات',jsonb_build_object('route','/admin/finance','transfer_id',target)); end if;
 else raise exception 'أدخل بيانات الاستلام كاملة'; end if;
 elsif op in ('receive','dispute') then
 select * into r from orders where id=target and customer_id=auth.uid() and payment_status='verified' for update;
 if op='receive' and r.status='shipped' and r.dispatch='transit' then
 update orders set status='delivered',dispatch='delivered',received_at=now(),updated_at=now() where id=target;
 elsif op='dispute' and not r.disputed and r.status='delivered' and r.transfer_id is null and r.received_at>now()-interval '48 hours' and r.refund_ref is null and length(detail)>0 then
 update orders set disputed=true where id=target;
 perform notify_all_admins('اعتراض على طلب',detail,jsonb_build_object('route','/admin/finance','order_id',target));
 else raise exception 'الإجراء غير متاح أو انتهت مهلة الاعتراض'; end if;
 else
 perform require_admin();
 if op in ('pay','carrier','refund','return_customer') then
  detail:=lower(trim(detail));
  if coalesce(length(detail),0)<2 or proof_path is null or not exists(
   select from storage.objects where bucket_id='settlement-proofs' and name=proof_path
   and split_part(name,'/',1)=auth.uid()::text
  ) then raise exception 'أدخل مرجعاً وأرفق الإثبات'; end if;
 end if;
 if op='rate' and value_num between 0 and 100 then
  update dispatch_settings set rate=round(value_num,2);
 elsif op='carrier' then
  perform 1 from carrier_charges where id=any(ids) order by id for update;
  select sum(amount),count(*) into total_due,n from carrier_charges where id=any(ids) and payment_id is null;
  if n=0 or n<>cardinality(ids) or total_due is distinct from value_num then raise exception 'تغيرت مستحقات الشركة، راجع الكشف'; end if;
  insert into market_payments(kind,amount,reference,proof,order_ids)
   select 'carrier',total_due,detail,proof_path,array_agg(distinct order_id) from carrier_charges where id=any(ids) returning id into tid;
  update carrier_charges set payment_id=tid where id=any(ids);
 elsif op='settings' and length(detail)>5 and value_num between 0 and 5000 then
 update dispatch_settings set fee=value_num,carrier=detail;
 update shops set delivery_fee=value_num;
 elsif op='approve' then
 update transfer_accounts set approved=true where shop_id=target and recipient=detail;
 if not found then raise exception 'تغيرت بيانات الاستلام'; end if;
 elsif op='pay' then
 select * into account from transfer_accounts where shop_id=target and approved for update;
 if not found or account.recipient is distinct from expected_account then raise exception 'تحقق من الحساب والإثبات'; end if;
 perform 1 from orders where id=any(ids) order by id for update;
 select sum(shop_net_amount),count(*) into total_due,n from orders
    where id=any(ids) and shop_id=target and status='delivered' and payment_status='verified' and transfer_id is null and not disputed and refund_ref is null and received_at<=now()-interval '48 hours';
 select total_due-coalesce(sum(amount),0) into total_due from payout_reversals where shop_id=target and deducted_from is null;
 if n=0 or total_due<=0 or n<>cardinality(ids) or total_due is distinct from value_num then raise exception 'تغيرت المستحقات، راجع الكشف'; end if;
 insert into weekly_transfers(shop_id,recipient,amount,reference,proof) values(target,account.recipient,total_due,detail,proof_path) returning id into tid;
 insert into market_payments(id,kind,amount,reference,proof,order_ids)
 values(tid,'shop',total_due,detail,proof_path,ids);
 insert into shop_payouts(id,shop_id,amount,payment_method,reference_no,paid_by)
 values(tid,target,total_due,'manual_transfer',detail,auth.uid());
 update payout_reversals set deducted_from=tid where shop_id=target and deducted_from is null;
 update orders set transfer_id=tid where id=any(ids);
 insert into notifications(title,body,audience,target_user_id,shop_id,sender_role,target_scope,metadata)
 select 'حوالة جديدة',total_due||' ₪ • يرجى تأكيد الاستلام','shop',owner_id,id,'system','user',jsonb_build_object('route','/shop/finance') from shops where id=target;
 elsif op='resolve' then
 update weekly_transfers set state='sent' where id=target and state='problem';
 else
 select * into r from orders where id=target and payment_status='verified' for update;
 if not found then raise exception 'الطلب غير متاح'; end if;
 if op='coordinate' and r.dispatch='ready' then
 update orders set dispatch='coordinated' where id=target;
 insert into notifications(title,body,audience,target_user_id,shop_id,sender_role,target_scope,metadata)
 select 'تم التنسيق مع الشركة','أكّد تسليم الطرد بعد استلام المندوب له','shop',owner_id,id,'system','user',jsonb_build_object('order_id',target,'route','/shop/orders/'||target) from shops where id=r.shop_id;
 elsif op='delivered' and r.status='shipped' and r.dispatch='transit' then update orders set status='delivered',dispatch='delivered',received_at=now(),updated_at=now() where id=target;
 elsif op='failed' and r.dispatch='transit' then update orders set dispatch='failed' where id=target;
 elsif op='retry' and r.dispatch='failed' then update orders set dispatch='transit' where id=target;
 elsif op='cost' and r.dispatch in ('transit','failed','delivered') and r.carrier_cost is null and value_num>=0 then
 update orders set carrier_cost=round(value_num,2) where id=target;
 if round(value_num,2)>0 then insert into carrier_charges(order_id,leg,amount) values(target,'outbound',round(value_num,2)); end if;
 elsif op='late_dispute' and r.status='delivered' and not r.disputed and r.refund_ref is null and r.transfer_id is not null and length(detail)>0 then
 update orders set disputed=true where id=target;
 elsif op='release' and r.disputed then update orders set disputed=false where id=target;
 elsif op in ('refund','return_customer') and (r.disputed or r.status='cancelled' or r.dispatch='failed') and r.refund_ref is null then
  if op='return_customer' and (not coalesce(r.dispatch in ('failed','delivered'),false) or r.carrier_cost is null) then raise exception 'سجّل تكلفة الذهاب أولاً'; end if;
  if coalesce(r.dispatch in ('failed','delivered'),false) and r.carrier_cost is null then raise exception 'سجّل تكلفة الذهاب أولاً'; end if;
  if value_num is null or value_num<0 or round(value_num,2)<>value_num then raise exception 'تحقق من تكلفة الإرجاع'; end if;
  -- A change of mind retains the quoted outbound fee and actual return charge.
  total_due:=case when op='return_customer' then r.subtotal-value_num else r.total end;
  if total_due<0 then raise exception 'تكلفة الإرجاع تتجاوز قيمة المنتجات'; end if;
  if value_num>0 then
   insert into carrier_charges(order_id,leg,amount) values(target,'return',value_num);
  end if;
  insert into market_payments(kind,amount,reference,proof,order_ids)
   values('refund',total_due,detail,proof_path,array[target]);
  if r.transfer_id is not null then
    perform 1 from transfer_accounts where shop_id=r.shop_id for update;
    insert into payout_reversals(order_id,shop_id,amount) values(r.id,r.shop_id,r.shop_net_amount);
  end if;
  update orders set refund_ref=detail,refund_amount=total_due,changed_mind=(op='return_customer'),returned_fee=value_num,disputed=false,
   commission_status='void',status=case when status='shipped' then 'cancelled'::order_status else status end where id=target;
  insert into notifications(title,body,audience,target_user_id,sender_role,target_scope,metadata)
  values('تم تسجيل الاسترداد',total_due||' ₪','customer',r.customer_id,'system','user',jsonb_build_object('route','/customer/orders/'||target,'order_id',target));
 else raise exception 'حدّث الصفحة وتحقق من البيانات'; end if;
 end if;
 end if;
 insert into order_events(order_id,shop_id,action,detail) values(r.id,coalesce(r.shop_id,sid),op,concat_ws(' • ',detail,value_num::text,target::text));
end $$;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('settlement-proofs','settlement-proofs',false,6000000,array['image/jpeg','image/png','image/webp']);
create policy settlement_upload on storage.objects for insert to authenticated with check(bucket_id='settlement-proofs' and public.current_user_role()='admin' and (storage.foldername(name))[1]=auth.uid()::text);
create function public.can_read_transfer(path text) returns boolean language sql stable security definer set search_path=public as $$ select exists(select from weekly_transfers t join shops s on s.id=t.shop_id
    where t.proof=path and (s.owner_id=auth.uid() or current_user_role()='admin')) $$;
create policy settlement_read on storage.objects for select to authenticated using(bucket_id='settlement-proofs' and (public.current_user_role()='admin' or public.can_read_transfer(name)));

create function public.operation_counts(is_admin boolean) returns jsonb language plpgsql security definer set search_path=public as $$
declare sid uuid;
begin
 if is_admin then
 perform require_admin();
 return jsonb_build_object('1',(select count(distinct coalesce(checkout_group_id,id)) from orders
    where payment_status='pending_verification' and status='pending'),'2',(select count(*) from orders
    where dispatch in ('ready','failed')),'3',(select count(distinct shop_id) from orders
    where payment_status='verified' and transfer_id is null and refund_ref is null and (disputed or status='cancelled' or (shop_net_amount>0 and received_at<=now()-interval '48 hours')))+(select count(*) from weekly_transfers
    where state='problem')+(select count(*) from transfer_accounts
    where not approved),'4',(select count(*) from shops
    where status='pending'));
 end if;
 sid:=require_approved_shop();
 return jsonb_build_object('2',(select count(*) from orders
    where shop_id=sid and payment_status='verified' and (status='confirmed' or dispatch='coordinated')),'3',(select count(*) from weekly_transfers
    where shop_id=sid and state='sent'));
end $$;
-- Keep pre-verification resubmissions out of shop notifications.
create function public.filter_unpaid_notice() returns trigger language plpgsql security definer set search_path=public as $$
begin
 if new.audience='shop' and not exists(select from profiles
    where id=new.target_user_id and role='admin') and new.metadata->>'event_type' is distinct from 'order_created' and new.metadata ? 'order_id' and not exists(select from orders
    where id::text=new.metadata->>'order_id' and payment_status in ('verified','not_required')) then return null; end if;
 return new;
end $$;
create trigger unpaid_notice before insert on public.notifications for each row execute function public.filter_unpaid_notice();
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('checkout-proofs','checkout-proofs',false,6000000,array['image/jpeg','image/png','image/webp']);
create policy checkout_upload on storage.objects for insert to authenticated with check(bucket_id='checkout-proofs' and (storage.foldername(name))[1]=auth.uid()::text);
create policy checkout_read on storage.objects for select to authenticated using(bucket_id='checkout-proofs' and ((storage.foldername(name))[1]=auth.uid()::text or public.current_user_role()='admin'));
revoke execute on function public.admin_verify_order_payment(uuid,boolean,text,boolean) from public,anon,authenticated;
-- A rejected unpaid group returns all inventory, never leave siblings stranded.
create or replace function public.admin_update_order_status(p_order_id uuid,p_status text)
returns public.orders language plpgsql security definer set search_path=public as $$
declare r orders;
begin
 perform require_admin();
 select * into r from orders where id=p_order_id;
 if not found or p_status is distinct from 'cancelled' then raise exception 'راجع إدارة التوصيل'; end if;
 if r.payment_status in ('pending_verification','issue_reported') then
   update orders set status='cancelled' where coalesce(checkout_group_id,id)=coalesce(r.checkout_group_id,r.id)
      and status='pending' and payment_status in ('pending_verification','issue_reported');
 else
   update orders set status='cancelled' where id=r.id and status in ('confirmed','processing');
 end if;
 if not found then raise exception 'تعذر إلغاء الطلب'; end if;
 select * into r from orders where id=p_order_id;
 return r;
end $$;
create function public.review_transfer(p_order_id uuid,p_approved boolean,p_issue_note text default null,p_apply_to_group boolean default true)
returns jsonb language plpgsql security definer set search_path=public as $$
declare r orders; batch_id uuid;
begin
 perform require_admin();
 select * into r from orders where id=p_order_id;
 batch_id:=coalesce(r.checkout_group_id,r.id);
 perform 1 from orders where coalesce(checkout_group_id,id)=batch_id order by id for update;
 if not found or exists(select from orders
    where coalesce(checkout_group_id,id)=batch_id and (payment_receipt_url is distinct from r.payment_receipt_url or payment_status='verified' or status='cancelled' or customer_id<>r.customer_id)) then
    raise exception 'تحقق من حالة الحوالة'; end if;
 if p_approved then
 if exists(select from orders where coalesce(checkout_group_id,id)=batch_id and payment_status<>'pending_verification') then raise exception 'بانتظار تصحيح الحوالة'; end if;
 if nullif(trim(p_issue_note),'') is null then raise exception 'أدخل رقم العملية'; end if;
 insert into payment_references(reference,batch,amount,proof,order_ids)
 select lower(trim(p_issue_note)),batch_id,sum(total),r.payment_receipt_url,array_agg(id)
 from orders where coalesce(checkout_group_id,id)=batch_id;
 end if;
 return admin_verify_order_payment(p_order_id,p_approved,p_issue_note,true);
end $$;

create or replace function public.shop_dashboard_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  sid uuid;
  v_total_products int := 0;
  v_published_products int := 0;
  v_stock_units bigint := 0;
  v_total_orders int := 0;
  v_pending_orders int := 0;
  v_sales_total numeric(12, 2) := 0;
begin
  sid := public.require_shop_owner();

  select
    coalesce(total_products, 0),
    coalesce(published_products, 0),
    coalesce(stock_units, 0)
  into v_total_products, v_published_products, v_stock_units
  from public.shop_product_counters
  where shop_id = sid;

  select
    count(*)::int,
    count(*) filter (where status in ('pending', 'confirmed', 'processing'))::int,
    coalesce(sum(shop_net_amount) filter (where status in ('delivered', 'shipped', 'processing', 'confirmed')), 0)::numeric(12, 2)
  into v_total_orders, v_pending_orders, v_sales_total
  from public.orders
  where shop_id = sid and payment_status in ('verified','not_required') and refund_ref is null;

  return jsonb_build_object(
    'products', coalesce(v_total_products, 0),
    'published_products', coalesce(v_published_products, 0),
    'orders', coalesce(v_total_orders, 0),
    'pending_orders', coalesce(v_pending_orders, 0),
    'sales_total', coalesce(v_sales_total, 0),
    'stock_units', coalesce(v_stock_units, 0)
  );
end;
$$;

-- Keep the subscription screens in sync with the one payout flow.
create or replace function public.get_admin_subscription_and_payout_overview()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_total_sub_revenue numeric(12, 2) := 0;
  v_active_subs int := 0;
  v_expired_subs int := 0;
  v_pending_subs int := 0;
  v_total_shops_sales numeric(12, 2) := 0;
  v_total_paid_to_shops numeric(12, 2) := 0;
  v_total_owed_to_shops numeric(12, 2) := 0;
  v_shops jsonb := '[]'::jsonb;
  v_pending_list jsonb := '[]'::jsonb;
begin
  perform public.require_admin();

  select coalesce(sum(amount), 0)
  into v_total_sub_revenue
  from public.shop_subscriptions
  where status = 'approved';

  select count(*)
  into v_pending_subs
  from public.shop_subscriptions
  where status = 'pending';

  with order_agg as (
    select
      o.shop_id,
      count(*)::int as total_orders,
      count(*) filter (where o.status = 'delivered')::int as delivered_orders,
      count(*) filter (where o.status not in ('delivered', 'cancelled'))::int as in_progress_orders,
      count(*) filter (where o.status = 'cancelled')::int as cancelled_orders,
      coalesce(sum(o.shop_net_amount) filter (
        where o.status='delivered' and not o.disputed and (o.received_at<=now()-interval '48 hours' or not o.market_order)
      ), 0)::numeric(12, 2) as verified_sales,
      coalesce(sum(o.shop_net_amount) filter (
        where o.status not in ('delivered', 'cancelled')
      ), 0)::numeric(12, 2) as in_progress_sales
    from public.orders o
    where o.payment_status in ('verified','not_required') and o.refund_ref is null
    group by o.shop_id
  ),
  payout_agg as (
    select
      p.shop_id,
      coalesce(sum(p.amount), 0)::numeric(12, 2) as total_paid_out,
      count(*)::int as payouts_count,
      max(p.paid_at) as last_payout_at
    from public.shop_payouts p
    group by p.shop_id
  ),
  pending_sub_agg as (
    select
      s.shop_id,
      count(*)::int as pending_sub_count
    from public.shop_subscriptions s
    where s.status = 'pending'
    group by s.shop_id
  ),
  shop_rows as (
    select
      sh.id as shop_id,
      sh.name as shop_name,
      sh.city as shop_city,
      sh.status::text as shop_status,
      pr.full_name as owner_name,
      pr.phone as owner_phone,
      case
        when sh.subscription_status = 'active'
          and sh.subscription_ends_at is not null
          and sh.subscription_ends_at <= now() then 'expired'
        else sh.subscription_status
      end as effective_subscription_status,
      sh.subscription_plan_name,
      coalesce(sh.subscription_price, 0)::numeric(10, 2) as subscription_price,
      sh.subscription_starts_at,
      sh.subscription_ends_at,
      coalesce(ps.pending_sub_count, 0) > 0 as has_pending_subscription,
      coalesce(oa.total_orders, 0) as total_orders,
      coalesce(oa.delivered_orders, 0) as delivered_orders,
      coalesce(oa.in_progress_orders, 0) as in_progress_orders,
      coalesce(oa.cancelled_orders, 0) as cancelled_orders,
      coalesce(oa.verified_sales, 0)::numeric(12, 2) as verified_sales,
      coalesce(oa.in_progress_sales, 0)::numeric(12, 2) as in_progress_sales,
      coalesce(pa.total_paid_out, 0)::numeric(12, 2) as total_paid_out,
      greatest(0, coalesce(oa.verified_sales, 0) - coalesce(pa.total_paid_out, 0))::numeric(12, 2) as remaining_owed,
      coalesce(pa.payouts_count, 0) as payouts_count,
      pa.last_payout_at
    from public.shops sh
    left join public.profiles pr on pr.id = sh.owner_id
    left join order_agg oa on oa.shop_id = sh.id
    left join payout_agg pa on pa.shop_id = sh.id
    left join pending_sub_agg ps on ps.shop_id = sh.id
    where sh.status <> 'draft'
  )
  select
    count(*) filter (where effective_subscription_status = 'active'),
    count(*) filter (where effective_subscription_status = 'expired'),
    coalesce(sum(verified_sales), 0),
    coalesce(sum(total_paid_out), 0),
    coalesce(sum(remaining_owed), 0),
    coalesce(jsonb_agg(
      jsonb_build_object(
        'shop_id', shop_id,
        'shop_name', shop_name,
        'shop_city', shop_city,
        'shop_status', shop_status,
        'owner_name', owner_name,
        'owner_phone', owner_phone,
        'subscription_status', effective_subscription_status,
        'subscription_plan_name', subscription_plan_name,
        'subscription_price', subscription_price,
        'subscription_starts_at', subscription_starts_at,
        'subscription_ends_at', subscription_ends_at,
        'has_pending_subscription', has_pending_subscription,
        'total_orders', total_orders,
        'delivered_orders', delivered_orders,
        'in_progress_orders', in_progress_orders,
        'cancelled_orders', cancelled_orders,
        'verified_sales', verified_sales,
        'in_progress_sales', in_progress_sales,
        'total_paid_out', total_paid_out,
        'remaining_owed', remaining_owed,
        'payouts_count', payouts_count,
        'last_payout_at', last_payout_at
      )
      order by remaining_owed desc, verified_sales desc, shop_name asc
    ), '[]'::jsonb)
  into
    v_active_subs,
    v_expired_subs,
    v_total_shops_sales,
    v_total_paid_to_shops,
    v_total_owed_to_shops,
    v_shops
  from shop_rows;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', ss.id,
      'shop_id', ss.shop_id,
      'shop_name', sh.name,
      'shop_city', sh.city,
      'owner_name', pr.full_name,
      'owner_phone', pr.phone,
      'plan_id', ss.plan_id,
      'plan_name', ss.plan_name,
      'amount', ss.amount,
      'duration_days', ss.duration_days,
      'payment_method_name', ss.payment_method_name,
      'payment_account_number', ss.payment_account_number,
      'receipt_url', ss.receipt_url,
      'status', ss.status,
      'is_renewal', ss.is_renewal,
      'notes', ss.notes,
      'rejection_reason', ss.rejection_reason,
      'starts_at', ss.starts_at,
      'ends_at', ss.ends_at,
      'created_at', ss.created_at,
      'reviewed_at', ss.reviewed_at
    )
    order by
      case when ss.status = 'pending' then 0 else 1 end,
      ss.created_at desc
  ), '[]'::jsonb)
  into v_pending_list
  from public.shop_subscriptions ss
  join public.shops sh on sh.id = ss.shop_id
  left join public.profiles pr on pr.id = sh.owner_id;

  return jsonb_build_object(
    'total_subscription_revenue', v_total_sub_revenue,
    'active_subscriptions_count', v_active_subs,
    'expired_subscriptions_count', v_expired_subs,
    'pending_subscriptions_count', v_pending_subs,
    'total_shops_sales', v_total_shops_sales,
    'total_paid_to_shops', v_total_paid_to_shops,
    'total_owed_to_shops', v_total_owed_to_shops,
    'shops', v_shops,
    'subscriptions', v_pending_list
  );
end;
$$;

create or replace function public.get_shop_financial_statement(
  p_shop_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_is_admin boolean := (public.current_user_role() = 'admin');
  v_shop public.shops;
  v_owner_name text;
  v_owner_phone text;
  v_effective_sub_status text;
  v_days_remaining int := 0;
  v_total_orders int := 0;
  v_delivered_orders int := 0;
  v_in_progress_orders int := 0;
  v_cancelled_orders int := 0;
  v_verified_sales numeric(12, 2) := 0;
  v_in_progress_sales numeric(12, 2) := 0;
  v_total_paid_out numeric(12, 2) := 0;
  v_remaining_owed numeric(12, 2) := 0;
  v_orders jsonb := '[]'::jsonb;
  v_payouts jsonb := '[]'::jsonb;
  v_subscriptions jsonb := '[]'::jsonb;
begin
  if v_uid is null then
    raise exception 'يرجى تسجيل الدخول أولاً';
  end if;

  if v_is_admin and p_shop_id is not null then
    select * into v_shop from public.shops where id = p_shop_id;
  else
    select * into v_shop from public.shops where owner_id = v_uid;
  end if;

  if v_shop.id is null then
    raise exception 'لم يتم العثور على المتجر';
  end if;

  select full_name, phone into v_owner_name, v_owner_phone
  from public.profiles where id = v_shop.owner_id;

  if v_shop.subscription_status = 'active'
     and v_shop.subscription_ends_at is not null
     and v_shop.subscription_ends_at <= now() then
    v_effective_sub_status := 'expired';
  else
    v_effective_sub_status := v_shop.subscription_status;
  end if;

  if v_shop.subscription_ends_at is not null and v_shop.subscription_ends_at > now() then
    v_days_remaining := greatest(0, ceil(extract(epoch from (v_shop.subscription_ends_at - now())) / 86400.0)::int);
  end if;

  select
    count(*)::int,
    count(*) filter (where status = 'delivered')::int,
    count(*) filter (where status not in ('delivered', 'cancelled'))::int,
    count(*) filter (where status = 'cancelled')::int,
    coalesce(sum(shop_net_amount) filter (
      where status='delivered' and not disputed and (received_at<=now()-interval '48 hours' or not market_order)
    ), 0)::numeric(12, 2),
    coalesce(sum(shop_net_amount) filter (
      where status not in ('delivered', 'cancelled')
    ), 0)::numeric(12, 2)
  into
    v_total_orders,
    v_delivered_orders,
    v_in_progress_orders,
    v_cancelled_orders,
    v_verified_sales,
    v_in_progress_sales
  from public.orders
  where shop_id = v_shop.id and payment_status in ('verified','not_required') and refund_ref is null;

  select coalesce(sum(amount), 0)::numeric(12, 2)
  into v_total_paid_out
  from public.shop_payouts
  where shop_id = v_shop.id;

  v_remaining_owed := greatest(0, v_verified_sales - v_total_paid_out);

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', o.id,
      'status', o.status::text,
      'payment_status', o.payment_status,
      'delivery_mode', o.delivery_mode,
      'subtotal', o.subtotal,
      'delivery_fee', o.delivery_fee,
      'total', o.shop_net_amount,
      'payment_method_name', o.payment_method_name,
      'customer_name', coalesce(cp.full_name, 'عميل'),
      'created_at', o.created_at
    )
    order by o.created_at desc
  ), '[]'::jsonb)
  into v_orders
  from (
    select * from public.orders
    where shop_id = v_shop.id and payment_status in ('verified','not_required') and refund_ref is null
    order by created_at desc
    limit 100
  ) o
  left join public.profiles cp on cp.id = o.customer_id;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', p.id,
      'shop_id', p.shop_id,
      'amount', p.amount,
      'payment_method', p.payment_method,
      'reference_no', p.reference_no,
      'receipt_url', p.receipt_url,
      'notes', p.notes,
      'paid_at', p.paid_at,
      'created_at', p.created_at
    )
    order by p.paid_at desc
  ), '[]'::jsonb)
  into v_payouts
  from public.shop_payouts p
  where p.shop_id = v_shop.id;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', ss.id,
      'shop_id', ss.shop_id,
      'shop_name', v_shop.name,
      'plan_id', ss.plan_id,
      'plan_name', ss.plan_name,
      'amount', ss.amount,
      'duration_days', ss.duration_days,
      'payment_method_name', ss.payment_method_name,
      'payment_account_number', ss.payment_account_number,
      'receipt_url', ss.receipt_url,
      'status', ss.status,
      'is_renewal', ss.is_renewal,
      'notes', ss.notes,
      'rejection_reason', ss.rejection_reason,
      'starts_at', ss.starts_at,
      'ends_at', ss.ends_at,
      'created_at', ss.created_at,
      'reviewed_at', ss.reviewed_at
    )
    order by ss.created_at desc
  ), '[]'::jsonb)
  into v_subscriptions
  from public.shop_subscriptions ss
  where ss.shop_id = v_shop.id;

  return jsonb_build_object(
    'shop_id', v_shop.id,
    'shop_name', v_shop.name,
    'shop_city', v_shop.city,
    'owner_name', v_owner_name,
    'owner_phone', v_owner_phone,
    'subscription_status', v_effective_sub_status,
    'subscription_plan_name', v_shop.subscription_plan_name,
    'subscription_price', coalesce(v_shop.subscription_price, 0),
    'subscription_starts_at', v_shop.subscription_starts_at,
    'subscription_ends_at', v_shop.subscription_ends_at,
    'days_remaining', v_days_remaining,
    'total_orders', v_total_orders,
    'delivered_orders', v_delivered_orders,
    'in_progress_orders', v_in_progress_orders,
    'cancelled_orders', v_cancelled_orders,
    'verified_sales', v_verified_sales,
    'in_progress_sales', v_in_progress_sales,
    'total_paid_out', v_total_paid_out,
    'remaining_owed', v_remaining_owed,
    'orders', v_orders,
    'payouts', v_payouts,
    'subscriptions', v_subscriptions
  );
end;
$$;
create function public.market_rate() returns numeric language sql stable security definer set search_path=public as $$ select rate from dispatch_settings $$;
-- Only change the original seed text. Custom plan names, prices and durations are untouched.
update public.subscription_plans set description=case description
 when 'اشتراك شهري كامل لنشر المنتجات واستقبال الطلبات بدون أي عمولة على المبيعات (0%).' then 'اشتراك شهري لنشر المنتجات واستقبال الطلبات.'
 when 'اشتراك ربع سنوي موفر للمتاجر النشطة مع 100% من أرباح مبيعاتك.' then 'اشتراك ربع سنوي للمتاجر النشطة.'
 when 'أفضل قيمة — اشتراك سنة كاملة لمتجرك بدون عمولات على الطلبات.' then 'اشتراك سنة كاملة لمتجرك.' end
where description in ('اشتراك شهري كامل لنشر المنتجات واستقبال الطلبات بدون أي عمولة على المبيعات (0%).','اشتراك ربع سنوي موفر للمتاجر النشطة مع 100% من أرباح مبيعاتك.','أفضل قيمة — اشتراك سنة كاملة لمتجرك بدون عمولات على الطلبات.');
-- Only the checked functions above may write settlement and order records.
revoke insert,update,delete on public.orders,public.shop_payouts from anon,authenticated;
revoke execute on function public.operations_act(text,uuid,text,numeric,text,uuid[],text),public.operations_data(boolean),public.operation_counts(boolean),
 public.checkout_shipments(jsonb,text,text,text,uuid,text,numeric),public.review_transfer(uuid,boolean,text,boolean) from public,anon;
grant execute on function public.operations_act(text,uuid,text,numeric,text,uuid[],text),public.operations_data(boolean),public.operation_counts(boolean),
 public.checkout_shipments(jsonb,text,text,text,uuid,text,numeric),public.review_transfer(uuid,boolean,text,boolean),public.market_rate() to authenticated;
notify pgrst,'reload schema';
commit;

