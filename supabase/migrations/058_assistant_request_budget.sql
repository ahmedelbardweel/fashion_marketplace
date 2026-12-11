begin;

create table if not exists public.assistant_request_budget (
  user_id uuid not null references auth.users(id) on delete cascade,
  day date not null,
  requests integer not null default 0,
  last_request_at timestamptz not null default now(),
  primary key (user_id, day)
);
alter table public.assistant_request_budget enable row level security;
revoke all on public.assistant_request_budget from anon, authenticated;

-- Atomic across Edge Function instances; never accepts another user's ID.
create or replace function public.consume_assistant_request()
returns boolean language plpgsql security definer set search_path = public
as $$
declare
  uid uuid := auth.uid();
  today date := (now() at time zone 'UTC')::date;
  accepted integer;
begin
  if uid is null or not exists (
    select 1 from public.profiles where id = uid and is_active = true
      and role::text in ('customer', 'shop', 'admin')
  ) then return false; end if;

  insert into public.assistant_request_budget(user_id, day, requests, last_request_at)
    values (uid, today, 1, now())
  on conflict (user_id, day) do update
    set requests = assistant_request_budget.requests + 1, last_request_at = now()
    where assistant_request_budget.requests < 30
      and assistant_request_budget.last_request_at < now() - interval '3 seconds'
  returning requests into accepted;
  delete from public.assistant_request_budget where user_id = uid and day < today - 7;
  return accepted is not null;
end;
$$;
revoke all on function public.consume_assistant_request() from public, anon;
grant execute on function public.consume_assistant_request() to authenticated;
commit;
