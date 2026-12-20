-- Supabase SQL Editor, after 065. All fixture data and rate changes roll back.
begin;
do $check$
begin
 if not exists(select from pg_trigger where tgname='guard_dispatch' and tgrelid='public.orders'::regclass and tgenabled<>'D')
 or not exists(select from pg_trigger where tgname='orders_commission_before_trg' and tgrelid='public.orders'::regclass and tgenabled<>'D')
 then raise exception 'Order triggers missing'; end if;
 if has_function_privilege('authenticated','public.shop_verify_order_payment(uuid,boolean,text)','EXECUTE')
 or has_function_privilege('authenticated','public.admin_record_shop_payout(uuid,numeric,text,text,text,text)','EXECUTE')
 or has_function_privilege('anon','public.operations_data(boolean)','EXECUTE')
 or has_table_privilege('authenticated','public.orders','UPDATE') then raise exception 'Unexpected direct grants'; end if;
 if (select count(*) from storage.buckets where id in ('checkout-proofs','settlement-proofs') and not public)<>2 then raise exception 'Private buckets missing'; end if;
 if exists(select from public.weekly_transfers t where t.amount is distinct from
    ((select sum(shop_net_amount) from public.orders where transfer_id=t.id)-
     (select coalesce(sum(amount),0) from public.payout_reversals where deducted_from=t.id))) then raise exception 'Shop transfer mismatch'; end if;
 if exists(select from public.market_payments m where kind='carrier' and amount is distinct from
    (select sum(c.amount) from public.carrier_charges c where c.payment_id=m.id)) then raise exception 'Carrier payment mismatch'; end if;
end $check$;
create temporary table dispatch_check(
 status public.order_status default 'pending',subtotal numeric,total numeric,
 commission_type text, commission_fixed_fee numeric,commission_rate numeric,
 platform_commission numeric, shop_net_amount numeric,commission_status text,refund_ref text
) on commit drop;
create trigger test_snapshot before insert or update on dispatch_check for each row execute function public.orders_commission_before_fn();
update public.dispatch_settings set rate=10;
insert into dispatch_check(subtotal,total) values(40,50);
update public.dispatch_settings set rate=15;
update dispatch_check set status='delivered';
do $check$
begin
 if not exists(select from dispatch_check where commission_rate=10 and platform_commission=4 and shop_net_amount=36 and commission_status='due')
 then raise exception 'Commission snapshot or delivery fee inclusion error'; end if;
end $check$;
select 'OK' as dispatch_smoke;
rollback;
