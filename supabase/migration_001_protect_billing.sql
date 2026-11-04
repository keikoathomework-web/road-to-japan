-- ============================================================
-- Road to Japan — Protect billing columns (run once in SQL Editor)
--
-- Users may still update their own profile (name, level, xp, streak,
-- avatar...), but plan / subscription fields can only be changed by:
--   • the paddle-webhook Edge Function (service role), or
--   • SQL Editor, or
--   • an admin via public.admin_grant_premium() below.
-- ============================================================

create or replace function public.protect_billing_fields()
returns trigger as $$
begin
  -- auth.uid() is null for the service role (webhook) and the SQL Editor.
  if auth.uid() is not null and coalesce(current_setting('rtj.admin_grant', true), '') <> 'on' then
    if tg_op = 'INSERT' then
      new.plan := 'free';
      new.subscription_status := null;
      new.paddle_customer_id := null;
      new.paddle_subscription_id := null;
      new.billing_cycle := null;
      new.premium_start := null;
      new.premium_renew := null;
    else
      new.plan := old.plan;
      new.subscription_status := old.subscription_status;
      new.paddle_customer_id := old.paddle_customer_id;
      new.paddle_subscription_id := old.paddle_subscription_id;
      new.billing_cycle := old.billing_cycle;
      new.premium_start := old.premium_start;
      new.premium_renew := old.premium_renew;
      new.email := old.email;
    end if;
  end if;
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists trg_protect_billing_fields on public.profiles;
create trigger trg_protect_billing_fields
  before insert or update on public.profiles
  for each row execute function public.protect_billing_fields();

-- Admin-only manual grant (used by admin.html). Admins are identified by
-- their sign-in email.
create or replace function public.admin_grant_premium(target_email text, cycle text)
returns setof public.profiles as $$
begin
  if coalesce(auth.jwt() ->> 'email', '') not in ('keikoathomework@gmail.com', 'rosepublish515@gmail.com') then
    raise exception 'not allowed';
  end if;
  perform set_config('rtj.admin_grant', 'on', true);
  return query
    update public.profiles
    set plan = 'premium',
        subscription_status = 'active',
        billing_cycle = case when cycle = 'annual' then 'annual' else 'monthly' end,
        premium_start = now(),
        premium_renew = now() + case when cycle = 'annual' then interval '365 days' else interval '31 days' end,
        updated_at = now()
    where lower(email) = lower(target_email)
    returning *;
end;
$$ language plpgsql security definer;

revoke all on function public.admin_grant_premium(text, text) from public, anon;
grant execute on function public.admin_grant_premium(text, text) to authenticated;
