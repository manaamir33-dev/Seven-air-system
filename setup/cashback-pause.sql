-- Seven Partners: no points or cashback on jobs entered while the offers run; the devices still count toward the level.
-- Jobs entered before the first day, and balances already earned, are untouched. It ends by itself after the last day.
insert into settings (key, value) values ('loyalty_pause', '{"from": "2026-12-30", "until": "2027-01-31"}')
on conflict (key) do update set value = excluded.value, updated_at = now();

create or replace function public.loyalty_off(p_at timestamptz) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select coalesce((select (p_at at time zone 'Africa/Cairo')::date between (value->>'from')::date and (value->>'until')::date
    from settings where key = 'loyalty_pause'), false)
$$;

create or replace function public.installations_cashback_pause() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if new.engineer_points and loyalty_off(coalesce(new.created_at, now())) then new.engineer_points := false; end if;
  return new;
end $$;

drop trigger if exists cashback_pause on public.installations;
create trigger cashback_pause before insert or update of engineer_id, engineer_points on public.installations
  for each row execute function public.installations_cashback_pause();

-- what the app shows: the last day of the pause when it covers this job (or a new one), otherwise null
create or replace function public.loyalty_paused(p_id bigint default null) returns text
language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform must('sell');
  if loyalty_off(coalesce((select created_at from installations where id = p_id), now())) then
    return (select value->>'until' from settings where key = 'loyalty_pause');
  end if;
  return null;
end $$;

revoke all on function public.loyalty_off(timestamptz), public.installations_cashback_pause(), public.loyalty_paused(bigint) from public, anon, authenticated;
grant execute on function public.loyalty_paused(bigint) to authenticated;
