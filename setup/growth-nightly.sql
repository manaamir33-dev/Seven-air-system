-- Nightly close per rep: Mohamed types each rep's TOTAL chats tonight; the system subtracts the previous total.
-- Duplicate quotes (same rep, same phone) are counted once.
create table if not exists mgr_daily_rep (
  day date not null, rep_id uuid not null references app_users(id),
  total int not null check (total >= 0), new_chats int not null default 0,
  updated_at timestamptz not null default now(), primary key (day, rep_id));
alter table mgr_daily_rep enable row level security;

alter table quotes add column if not exists is_dup boolean not null default false;
create or replace function quotes_mark_dup() returns trigger language plpgsql as $$
begin
  if length(norm_phone(new.customer_phone)) >= 7 and exists (select 1 from quotes o where o.sales_id = new.sales_id and norm_phone(o.customer_phone) = norm_phone(new.customer_phone) and o.id <> coalesce(new.id, -1)) then new.is_dup := true; end if;
  return new;
end $$;
drop trigger if exists quotes_dup_trg on quotes;
create trigger quotes_dup_trg before insert on quotes for each row execute function quotes_mark_dup();
update quotes q set is_dup = true where length(norm_phone(q.customer_phone)) >= 7 and exists (select 1 from quotes o where o.sales_id = q.sales_id and norm_phone(o.customer_phone) = norm_phone(q.customer_phone) and o.id < q.id);

create or replace function crm_person_stats(p_user uuid, f date, t date) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'quotes', (select count(*) from quotes q where not q.is_dup and q.sales_id = p_user and (q.created_at at time zone 'Africa/Cairo')::date between f and t),
    'no_phone', (select count(*) from quotes q where q.sales_id = p_user and q.customer_id is null and (q.created_at at time zone 'Africa/Cairo')::date between f and t),
    'called', (select count(*) from quotes q where q.sales_id = p_user and q.call_due is not null and q.called_at is not null and (q.created_at at time zone 'Africa/Cairo')::date between f and t),
    'not_called', (select count(*) from quotes q where q.sales_id = p_user and q.call_due is not null and q.called_at is null and (q.created_at at time zone 'Africa/Cairo')::date between f and t),
    'late_first', (select count(*) from crm_misses m where m.sales_id = p_user and m.kind = 'first_call' and not m.void and (m.at at time zone 'Africa/Cairo')::date between f and t),
    'missed_followups', (select count(*) from crm_misses m where m.sales_id = p_user and m.kind = 'followup' and not m.void and (m.at at time zone 'Africa/Cairo')::date between f and t),
    'open_now', crm_open_quotes(p_user), 'blocked', exists (select 1 from crm_blocks b where b.user_id = p_user)) ||
  (select jsonb_build_object('calls', count(*), 'answered', count(*) filter (where outcome = 'answered'), 'no_answer', count(*) filter (where outcome <> 'answered'),
      'thinking', count(*) filter (where result = 'thinking'), 'agreed', count(*) filter (where result = 'agreed'), 'not_interested', count(*) filter (where result = 'not_interested'),
      'late_calls', count(*) filter (where late), 'avg_seconds', coalesce(round(avg(seconds) filter (where outcome = 'answered')), 0))
    from calls k where k.sales_id = p_user and (k.started_at at time zone 'Africa/Cairo')::date between f and t)
$$;

create or replace function grow_home() returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); t date := cairo_today(); m date := month_of(cairo_today()); st date; d date; streak int := 0;
  wk_total int; wk_closed int; w7 date := cairo_today() - 6; dm jsonb; fm jsonb; fw jsonb;
begin
  st := grow_start();
  if st is null then
    if u.partner_key = 'mohamed' then insert into mgr_meta (key, value) values ('start', t::text) on conflict do nothing; end if;
    st := coalesce(grow_start(), t);
  end if;

  d := case when exists (select 1 from mgr_daily where day = t) then t else t - 1 end;
  loop
    exit when d < st;
    if extract(dow from d) = 5 then d := d - 1; continue; end if;
    exit when not exists (select 1 from mgr_daily where day = d);
    streak := streak + 1; d := d - 1;
  end loop;

  select count(*) filter (where true), count(*) filter (where exists (select 1 from mgr_daily x where x.day = g::date))
    into wk_total, wk_closed from generate_series(greatest(st, t - 13)::timestamp, t::timestamp, interval '1 day') g where extract(dow from g) <> 5;

  fm := jsonb_build_object(
    'msgs', coalesce((select sum(msgs) from mgr_daily where day between m and t), 0),
    'quotes', (select count(*) from quotes q where not q.is_dup and (q.created_at at time zone 'Africa/Cairo')::date between m and t),
    'called', (select count(*) from quotes q where q.call_due is not null and q.called_at is not null and (q.created_at at time zone 'Africa/Cairo')::date between m and t),
    'agreed', (select count(distinct k.customer_id) from calls k where k.result = 'agreed' and (k.started_at at time zone 'Africa/Cairo')::date between m and t),
    'deals', (select count(*) from installations i where i.status <> 'cancelled' and (i.created_at at time zone 'Africa/Cairo')::date between m and t),
    'target', coalesce((select value::int from mgr_meta where key = 'monthly_target'), 50));
  fw := jsonb_build_object(
    'msgs', coalesce((select sum(msgs) from mgr_daily where day between w7 and t), 0),
    'quotes', (select count(*) from quotes q where not q.is_dup and (q.created_at at time zone 'Africa/Cairo')::date between w7 and t),
    'called', (select count(*) from quotes q where q.call_due is not null and q.called_at is not null and (q.created_at at time zone 'Africa/Cairo')::date between w7 and t),
    'agreed', (select count(distinct k.customer_id) from calls k where k.result = 'agreed' and (k.started_at at time zone 'Africa/Cairo')::date between w7 and t),
    'deals', (select count(*) from installations i where i.status <> 'cancelled' and (i.created_at at time zone 'Africa/Cairo')::date between w7 and t));

  dm := jsonb_build_object(
    'deductions', (select count(*) from sales_adjustments where kind = 'deduction' and month = m),
    'deductions_reversed', (select count(*) from sales_adjustments where kind = 'deduction' and month = m and cancelled),
    'late_cases', (select count(*) from late_cases where month_of(day) = m),
    'late_waived', (select count(*) from late_cases where month_of(day) = m and waived),
    'items', (select coalesce(jsonb_agg(x order by x->>'at' desc), '[]') from (
        select jsonb_build_object('kind', 'خصم', 'who', p.name, 'amount', a.amount, 'reason', a.cancel_reason, 'by', b.name, 'at', a.at) x
          from sales_adjustments a join app_users p on p.id = a.user_id left join app_users b on b.id = a.cancelled_by
          where a.kind = 'deduction' and a.month = m and a.cancelled
        union all
        select jsonb_build_object('kind', 'تأخير', 'who', p.name, 'amount', null, 'reason', c.waive_reason, 'by', b.name, 'at', c.created_at)
          from late_cases c join app_users p on p.id = c.user_id left join app_users b on b.id = c.waived_by
          where month_of(c.day) = m and c.waived) z));

  return jsonb_build_object('me', u.name, 'day', t, 'today', (select to_jsonb(x) - 'by_user' from mgr_daily x where x.day = t),
    'reps', grow_reps(t),
    'streak', streak, 'closed_14', wk_closed, 'days_14', wk_total,
    'live', grow_live_orders(),
    'orders', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'kind', o.kind, 'title', o.title, 'why', o.why, 'status', o.status, 'note', o.result_note, 'day', o.day) order by (o.status = 'open') desc, o.id desc), '[]')
      from (select * from mgr_orders where status = 'open' or done_at > now() - interval '7 days' order by id desc limit 25) o),
    'funnel', jsonb_build_object('month', fm, 'week', fw),
    'decisions', dm,
    'program', jsonb_build_object('start', st, 'week', grow_week_no(),
      'done', (select count(*) from mgr_progress), 'total', (select count(*) from mgr_lessons),
      'week_done', (select count(*) from mgr_progress p join mgr_lessons l on l.id = p.lesson_id where l.week = grow_week_no()),
      'week_total', (select count(*) from mgr_lessons where week = grow_week_no())),
    'next_lesson', (select jsonb_build_object('id', l.id, 'title', l.title, 'minutes', l.minutes, 'week', l.week) from mgr_lessons l
      where l.week <= grow_week_no() and not exists (select 1 from mgr_progress p where p.lesson_id = l.id) order by l.week, l.seq limit 1),
    'open_drills', (select count(*) from mgr_drills where week <= grow_week_no() and answered_at is null),
    'unread_note', (select jsonb_build_object('id', n.id, 'title', n.title, 'at', n.at) from mgr_notes n order by n.at desc limit 1));
end $$;

create or replace function grow_reps(t date) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name,
    'today_total', (select r.total from mgr_daily_rep r where r.day = t and r.rep_id = s.id),
    'today_new', (select r.new_chats from mgr_daily_rep r where r.day = t and r.rep_id = s.id),
    'last_total', (select r.total from mgr_daily_rep r where r.rep_id = s.id and r.day < t order by r.day desc limit 1),
    'last_day', (select r.day from mgr_daily_rep r where r.rep_id = s.id and r.day < t order by r.day desc limit 1),
    'quotes', (select count(*) from quotes q where q.sales_id = s.id and not q.is_dup and (q.created_at at time zone 'Africa/Cairo')::date = t),
    'dups', (select count(*) from quotes q where q.sales_id = s.id and q.is_dup and (q.created_at at time zone 'Africa/Cairo')::date = t)) order by s.name), '[]')
  from app_users s where s.role = 'sales' and s.active
$$;
revoke execute on function grow_reps(date) from public, anon, authenticated;

create or replace function grow_close(p_day date, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); d date := coalesce(p_day, cairo_today()); n int := 0; r jsonb; prev int; nw int; tot int;
begin
  if d < cairo_today() - 1 or d > cairo_today() then raise exception 'not_allowed:old_day' using errcode = '42501'; end if;
  if extract(dow from d) = 5 then raise exception 'friday_off'; end if;
  if jsonb_typeof(p->'reps') = 'array' and jsonb_array_length(p->'reps') > 0 then
    for r in select * from jsonb_array_elements(p->'reps') loop
      if coalesce(r->>'total', '') !~ '^[0-9]{1,6}$' then raise exception 'msgs_required'; end if;
      if not exists (select 1 from app_users where id = (r->>'id')::uuid and role = 'sales' and active) then raise exception 'bad_user'; end if;
      tot := (r->>'total')::int;
      select total into prev from mgr_daily_rep where rep_id = (r->>'id')::uuid and day < d order by day desc limit 1;
      nw := case when prev is null then 0 else greatest(tot - prev, 0) end;
      insert into mgr_daily_rep (day, rep_id, total, new_chats) values (d, (r->>'id')::uuid, tot, nw)
      on conflict (day, rep_id) do update set total = excluded.total, new_chats = excluded.new_chats, updated_at = now();
      n := n + nw;
    end loop;
  else
    if coalesce(p->>'msgs', '') !~ '^[0-9]{1,5}$' then raise exception 'msgs_required'; end if;
    n := (p->>'msgs')::int;
  end if;
  insert into mgr_daily (day, msgs, win, problem, tomorrow, by_user)
  values (d, n, nullif(trim(p->>'win'), ''), nullif(trim(p->>'problem'), ''), nullif(trim(p->>'tomorrow'), ''), u.id)
  on conflict (day) do update set msgs = excluded.msgs, win = excluded.win, problem = excluded.problem, tomorrow = excluded.tomorrow, by_user = u.id, updated_at = now();
  return jsonb_build_object('ok', true, 'msgs', n);
end $$;

-- the rep's own morning report: yesterday + month so far
create or replace function rep_report() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sell'); t date := cairo_today(); y date := cairo_today() - 1; m date := month_of(cairo_today());
begin
  return jsonb_build_object('y', y,
    'y_chats', (select new_chats from mgr_daily_rep where rep_id = u.id and day = y),
    'y_quotes', (select count(*) from quotes q where q.sales_id = u.id and not q.is_dup and (q.created_at at time zone 'Africa/Cairo')::date = y),
    'y_calls', (select count(*) from calls k where k.sales_id = u.id and (k.started_at at time zone 'Africa/Cairo')::date = y),
    'm_chats', coalesce((select sum(new_chats) from mgr_daily_rep where rep_id = u.id and day between m and t), 0),
    'm_quotes', (select count(*) from quotes q where q.sales_id = u.id and not q.is_dup and (q.created_at at time zone 'Africa/Cairo')::date between m and t),
    'm_calls', (select count(*) from calls k where k.sales_id = u.id and (k.started_at at time zone 'Africa/Cairo')::date between m and t),
    'm_deals', (select count(*) from installations i where i.sales_id = u.id and i.status <> 'cancelled' and (i.created_at at time zone 'Africa/Cairo')::date between m and t));
end $$;
revoke execute on function rep_report(), grow_close(date, jsonb), grow_home() from public, anon;
grant execute on function rep_report(), grow_close(date, jsonb), grow_home() to authenticated;
