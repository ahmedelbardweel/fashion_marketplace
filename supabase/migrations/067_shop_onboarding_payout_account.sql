-- ============================================================================
-- Migration 067: Mandatory Shop Payout Account During Onboarding
-- ============================================================================
-- Allows draft, pending, rejected, and approved shop owners to save and read
-- their payout/transfer account details (`transfer_accounts`) during account
-- setup, before the shop is approved by Admin.
-- ============================================================================

begin;

create or replace function public.shop_set_transfer_account(p_detail text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  sid uuid := public.current_shop_id();
  clean_detail text := trim(coalesce(p_detail, ''));
begin
  if auth.uid() is null then
    raise exception 'سجّل الدخول';
  end if;

  if sid is null then
    raise exception 'حساب المتجر غير موجود بعد';
  end if;

  if length(clean_detail) <= 5 then
    raise exception 'أدخل بيانات الاستلام كاملة';
  end if;

  insert into public.transfer_accounts (shop_id, recipient, approved)
  values (sid, clean_detail, false)
  on conflict (shop_id) do update
  set
    recipient = excluded.recipient,
    approved = case
      when public.transfer_accounts.recipient is not distinct from excluded.recipient
      then public.transfer_accounts.approved
      else false
    end;
end;
$$;

create or replace function public.shop_get_transfer_account()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  sid uuid := public.current_shop_id();
  rec public.transfer_accounts;
begin
  if auth.uid() is null or sid is null then
    return null;
  end if;

  select * into rec
  from public.transfer_accounts
  where shop_id = sid;

  if rec.shop_id is null then
    return null;
  end if;

  return jsonb_build_object(
    'recipient', rec.recipient,
    'approved', rec.approved
  );
end;
$$;

revoke all on function public.shop_set_transfer_account(text) from public, anon;
grant execute on function public.shop_set_transfer_account(text) to authenticated;

revoke all on function public.shop_get_transfer_account() from public, anon;
grant execute on function public.shop_get_transfer_account() to authenticated;

notify pgrst, 'reload schema';
commit;
