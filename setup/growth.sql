-- ═════════════ Growth: Mohamed's development program (sales manager) ═════════════
-- Visible to Mohamed (sales_manager) and the owner only. Everything goes through functions that start with must('sales_manager').
-- The only thing typed by hand every day is the number of new WhatsApp chats; the rest is pulled from the system.

create table if not exists mgr_meta (key text primary key, value text);

create table if not exists mgr_daily (
  day date primary key,
  msgs int not null check (msgs >= 0),
  win text, problem text, tomorrow text,
  by_user uuid not null references app_users(id),
  updated_at timestamptz not null default now()
);

create table if not exists mgr_orders (          -- written by the coach (Claude), ticked by Mohamed
  id bigint generated always as identity primary key,
  day date not null default cairo_today(),
  kind text not null check (kind in ('daily', 'weekly', 'challenge')),
  title text not null, why text,
  status text not null default 'open' check (status in ('open', 'done', 'skipped')),
  done_at timestamptz, result_note text,
  created_at timestamptz not null default now()
);

create table if not exists mgr_notes (           -- the coach's reviews
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('weekly', 'monthly', 'alert', 'welcome')),
  title text not null, body text not null,
  at timestamptz not null default now()
);

create table if not exists mgr_drills (          -- hard situations: Mohamed answers, the coach grades
  id bigint generated always as identity primary key,
  week int not null, seq int not null default 1,
  scenario text not null, hint text,
  answer text, answered_at timestamptz,
  feedback text, score int check (score between 1 and 5), feedback_at timestamptz,
  unique (week, seq)
);

create table if not exists mgr_lessons (
  id int primary key,
  week int not null, seq int not null,
  title text not null, minutes int not null default 15,
  body text not null, task text not null,
  quiz jsonb not null default '[]',
  source text
);

create table if not exists mgr_progress (
  lesson_id int primary key references mgr_lessons(id),
  done_at timestamptz not null default now(),
  score int, total int, takeaway text
);

create table if not exists mgr_1on1 (
  id bigint generated always as identity primary key,
  user_id uuid not null references app_users(id),
  day date not null default cairo_today(),
  topic text not null, agreed text not null, next_check date,
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);

do $$ declare t text; begin
  foreach t in array array['mgr_meta', 'mgr_daily', 'mgr_orders', 'mgr_notes', 'mgr_drills', 'mgr_lessons', 'mgr_progress', 'mgr_1on1'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
  foreach t in array array['mgr_daily', 'mgr_orders', 'mgr_drills', 'mgr_progress', 'mgr_1on1'] loop
    execute format('drop trigger if exists audit_%1$s on %1$I', t);
    execute format('create trigger audit_%1$s after insert or update or delete on %1$I for each row execute function audit_trigger()', t);
  end loop;
  foreach t in array array['mgr_daily', 'mgr_1on1', 'mgr_progress'] loop
    execute format('drop trigger if exists keep_%1$s on %1$I', t);
    execute format('create trigger keep_%1$s before delete on %1$I for each row execute function no_delete()', t);
  end loop;
end $$;

-- ───────────── helpers (closed to the app) ─────────────
create or replace function grow_start() returns date language plpgsql security definer set search_path = public as $$
declare v text;
begin
  select value into v from mgr_meta where key = 'start';
  if v is null then return null; end if;
  return v::date;
end $$;

create or replace function grow_week_no() returns int language sql stable security definer set search_path = public as $$
  select case when grow_start() is null then 1 else least(6, greatest(1, ((cairo_today() - grow_start()) / 7) + 1)) end
$$;

-- what is out of line right now, worked out live from the system's own data
create or replace function grow_live_orders() returns jsonb language plpgsql security definer set search_path = public as $$
declare t date := cairo_today(); m date := month_of(cairo_today()); r record; n int; out jsonb := '[]'; st date := grow_start();
  now_c time := (now() at time zone 'Africa/Cairo')::time; tgt int := coalesce((select value::int from mgr_meta where key = 'monthly_target'), 50);
  elapsed int; deals int;
begin
  if st is not null and t - 1 >= st and extract(dow from t - 1) <> 5 and not exists (select 1 from mgr_daily where day = t - 1) then
    out := out || jsonb_build_array(jsonb_build_object('key', 'close_y', 'level', 'high', 'title', 'قفلة امبارح ناقصة',
      'why', 'اقفل يوم امبارح الأول (عدد الرسايل بس) عشان الأرقام تفضل مظبوطة.'));
  end if;

  for r in select id, name from app_users where role = 'sales' and active order by name loop
    if extract(dow from t) <> 5 and now_c > time '11:15' and not exists (
        select 1 from attendance a where a.user_id = r.id and a.day = t and (a.check_in is not null or a.status = 'off')) then
      out := out || jsonb_build_array(jsonb_build_object('key', 'att_' || r.id, 'level', 'high', 'title', r.name || ' لسه ما سجلتش حضور النهارده',
        'why', 'الشيفت 11 للـ 7. اتصل بيها أو سجّل اليوم إجازة لو كده فعلاً. القاعدة واحدة على الكل.'));
    end if;
    select count(*) into n from quotes q where q.sales_id = r.id and q.call_due is not null and q.called_at is null and q.call_due < now();
    if n > 0 then
      out := out || jsonb_build_array(jsonb_build_object('key', 'nocall_' || r.id, 'level', 'high', 'title', r.name || ': ' || n || ' عرض سعر عدّى ميعاد مكالمته',
        'why', 'كل عرض لازم يتبعه مكالمة. افتح معاها الموضوع النهارده وحدد ميعاد واضح.'));
    end if;
    select count(*) into n from crm_misses c where c.sales_id = r.id and not c.void and (c.at at time zone 'Africa/Cairo')::date >= t - 3;
    if n > 0 then
      out := out || jsonb_build_array(jsonb_build_object('key', 'miss_' || r.id, 'level', 'normal', 'title', r.name || ': فاتها ' || n || ' متابعة في آخر 3 أيام',
        'why', 'اسألها إيه اللي عطّلها وسجّل اتفاقكم في الـ 1-to-1 بدل ما تعدّيها.'));
    end if;
    select count(*) into n from late_cases c where c.user_id = r.id and c.meeting_at is null and not c.waived and c.day >= t - 14;
    if n > 0 then
      out := out || jsonb_build_array(jsonb_build_object('key', 'meet_' || r.id, 'level', 'high', 'title', r.name || ': ' || n || ' تأخير من غير 1-to-1 مسجل',
        'why', 'القاعدة بتقول إن كل تأخير بيتبعه 1-to-1 مكتوب. اعمله النهارده.'));
    end if;
  end loop;

  select count(*) into n from quote_exceptions where status = 'pending' and manager_ok is null;
  if n > 0 then
    out := out || jsonb_build_array(jsonb_build_object('key', 'exc', 'level', 'high', 'title', n || ' طلب استثناء مستنيك',
      'why', 'قرار معلّق بيوقف حد من الشغل. خد قرار واكتب سببه.'));
  end if;

  select count(*) into n from sales_adjustments where kind = 'deduction' and cancelled and month = m;
  if n > 0 then
    out := out || jsonb_build_array(jsonb_build_object('key', 'reversed', 'level', 'normal', 'title', 'اتلغت ' || n || ' خصم الشهر ده',
      'why', 'قبل ما تاخد قرار خصم جديد اسأل نفسك: هل هتثبت عليه؟ لو لأ، متاخدوش.'));
  end if;

  select count(*) into elapsed from generate_series(m::timestamp, t::timestamp, interval '1 day') g where extract(dow from g) <> 5;
  select count(*) into deals from installations where status <> 'cancelled' and month_of((created_at at time zone 'Africa/Cairo')::date) = m;
  if elapsed >= 6 and deals < (tgt::numeric * elapsed / 26) * 0.8 then
    out := out || jsonb_build_array(jsonb_build_object('key', 'pace', 'level', 'normal', 'title', 'الشهر ماشي أبطأ من المطلوب (' || deals || ' تركيب من ' || tgt || ')',
      'why', 'روح على القمع: فين بتقع الناس؟ في الرد، ولا العرض، ولا المتابعة؟'));
  end if;
  return out;
end $$;

-- ───────────── the screen ─────────────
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
    'quotes', (select count(*) from quotes q where (q.created_at at time zone 'Africa/Cairo')::date between m and t),
    'called', (select count(*) from quotes q where q.call_due is not null and q.called_at is not null and (q.created_at at time zone 'Africa/Cairo')::date between m and t),
    'agreed', (select count(distinct k.customer_id) from calls k where k.result = 'agreed' and (k.started_at at time zone 'Africa/Cairo')::date between m and t),
    'deals', (select count(*) from installations i where i.status <> 'cancelled' and (i.created_at at time zone 'Africa/Cairo')::date between m and t),
    'target', coalesce((select value::int from mgr_meta where key = 'monthly_target'), 50));
  fw := jsonb_build_object(
    'msgs', coalesce((select sum(msgs) from mgr_daily where day between w7 and t), 0),
    'quotes', (select count(*) from quotes q where (q.created_at at time zone 'Africa/Cairo')::date between w7 and t),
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

create or replace function grow_close(p_day date, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); d date := coalesce(p_day, cairo_today()); n int;
begin
  if d < cairo_today() - 1 or d > cairo_today() then raise exception 'not_allowed:old_day' using errcode = '42501'; end if;
  if extract(dow from d) = 5 then raise exception 'friday_off'; end if;
  if coalesce(p->>'msgs', '') !~ '^[0-9]{1,5}$' then raise exception 'msgs_required'; end if;
  n := (p->>'msgs')::int;
  insert into mgr_daily (day, msgs, win, problem, tomorrow, by_user)
  values (d, n, nullif(trim(p->>'win'), ''), nullif(trim(p->>'problem'), ''), nullif(trim(p->>'tomorrow'), ''), u.id)
  on conflict (day) do update set msgs = excluded.msgs, win = excluded.win, problem = excluded.problem, tomorrow = excluded.tomorrow, by_user = u.id, updated_at = now();
  return jsonb_build_object('ok', true);
end $$;

create or replace function grow_order_set(p_id bigint, p_status text, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager');
begin
  if p_status not in ('open', 'done', 'skipped') then raise exception 'bad_status'; end if;
  if p_status = 'skipped' and coalesce(trim(p_note), '') = '' then raise exception 'reason_required'; end if;
  update mgr_orders set status = p_status, done_at = case when p_status = 'open' then null else now() end, result_note = nullif(trim(p_note), '') where id = p_id;
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── the team ─────────────
create or replace function grow_team() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sales_manager'); t date := cairo_today();
begin
  return jsonb_build_object('people', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name,
      'w7', crm_person_stats(s.id, t - 6, t), 'm30', crm_person_stats(s.id, t - 29, t),
      'deals30', (select count(*) from installations i where i.sales_id = s.id and i.status <> 'cancelled' and (i.created_at at time zone 'Africa/Cairo')::date >= t - 29),
      'late_days30', (select count(*) from attendance a where a.user_id = s.id and a.day >= t - 29 and a.late_minutes > 0),
      'open_late', (select count(*) from late_cases c where c.user_id = s.id and c.meeting_at is null and not c.waived),
      'last_1on1', (select max(day) from mgr_1on1 o where o.user_id = s.id),
      'meetings', (select coalesce(jsonb_agg(jsonb_build_object('day', o.day, 'topic', o.topic, 'agreed', o.agreed, 'next', o.next_check) order by o.day desc, o.id desc), '[]')
        from (select * from mgr_1on1 where user_id = s.id order by day desc, id desc limit 4) o)) order by s.name), '[]')
    from app_users s where s.role = 'sales' and s.active));
end $$;

create or replace function grow_1on1_add(p_user uuid, p_topic text, p_agreed text, p_next date) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager');
begin
  if not exists (select 1 from app_users where id = p_user and role = 'sales' and active) then raise exception 'bad_user'; end if;
  if length(trim(coalesce(p_topic, ''))) < 3 then raise exception 'topic_required'; end if;
  if length(trim(coalesce(p_agreed, ''))) < 10 then raise exception 'agreed_required'; end if;
  insert into mgr_1on1 (user_id, topic, agreed, next_check, by_user) values (p_user, trim(p_topic), trim(p_agreed), p_next, u.id);
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── study ─────────────
create or replace function grow_study() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sales_manager'); wk int := grow_week_no();
begin
  return jsonb_build_object('week', wk, 'lessons', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'week', l.week, 'seq', l.seq, 'title', l.title, 'minutes', l.minutes,
      'unlocked', l.week <= wk, 'done', p.lesson_id is not null, 'score', p.score, 'total', p.total) order by l.week, l.seq), '[]')
    from mgr_lessons l left join mgr_progress p on p.lesson_id = l.id));
end $$;

create or replace function grow_lesson(p_id int) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sales_manager'); l mgr_lessons; p mgr_progress;
begin
  select * into l from mgr_lessons where id = p_id;
  if not found then raise exception 'not_found'; end if;
  if l.week > grow_week_no() then raise exception 'locked'; end if;
  select * into p from mgr_progress where lesson_id = p_id;
  return jsonb_build_object('id', l.id, 'week', l.week, 'title', l.title, 'minutes', l.minutes, 'body', l.body, 'task', l.task, 'source', l.source,
    'done', p.lesson_id is not null, 'score', p.score, 'total', p.total, 'takeaway', p.takeaway,
    'quiz', (select coalesce(jsonb_agg(case when p.lesson_id is not null then q else q - 'a' - 'why' end order by ord), '[]')
      from jsonb_array_elements(l.quiz) with ordinality as x(q, ord)));
end $$;

create or replace function grow_lesson_done(p_id int, p_answers jsonb, p_takeaway text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); l mgr_lessons; sc int := 0; tot int; i int;
begin
  select * into l from mgr_lessons where id = p_id;
  if not found then raise exception 'not_found'; end if;
  if l.week > grow_week_no() then raise exception 'locked'; end if;
  if exists (select 1 from mgr_progress where lesson_id = p_id) then raise exception 'already_done'; end if;
  if length(trim(coalesce(p_takeaway, ''))) < 15 then raise exception 'takeaway_required'; end if;
  tot := jsonb_array_length(l.quiz);
  for i in 0 .. tot - 1 loop
    if (p_answers->>i) is not null and (p_answers->>i)::int = (l.quiz->i->>'a')::int then sc := sc + 1; end if;
  end loop;
  insert into mgr_progress (lesson_id, score, total, takeaway) values (p_id, sc, tot, trim(p_takeaway));
  return jsonb_build_object('ok', true, 'score', sc, 'total', tot,
    'answers', (select coalesce(jsonb_agg(jsonb_build_object('a', (q->>'a')::int, 'why', q->>'why') order by ord), '[]') from jsonb_array_elements(l.quiz) with ordinality as x(q, ord)));
end $$;

-- ───────────── hard situations ─────────────
create or replace function grow_drills() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sales_manager');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'week', d.week, 'scenario', d.scenario, 'hint', d.hint, 'answer', d.answer, 'answered_at', d.answered_at,
      'feedback', d.feedback, 'score', d.score, 'feedback_at', d.feedback_at) order by d.week desc, d.seq) from mgr_drills d where d.week <= grow_week_no()), '[]');
end $$;

create or replace function grow_drill_answer(p_id bigint, p_answer text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); d mgr_drills;
begin
  select * into d from mgr_drills where id = p_id and week <= grow_week_no();
  if not found then raise exception 'not_found'; end if;
  if d.feedback_at is not null then raise exception 'graded'; end if;
  if length(trim(coalesce(p_answer, ''))) < 40 then raise exception 'answer_too_short'; end if;
  update mgr_drills set answer = trim(p_answer), answered_at = now() where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function grow_notes() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sales_manager');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'title', n.title, 'body', n.body, 'at', n.at) order by n.at desc)
    from (select * from mgr_notes order by at desc limit 40) n), '[]');
end $$;

-- ───────────── who may call what ─────────────
revoke execute on function grow_start(), grow_week_no(), grow_live_orders() from public, anon, authenticated;
revoke execute on function grow_home(), grow_close(date, jsonb), grow_order_set(bigint, text, text), grow_team(), grow_1on1_add(uuid, text, text, date),
  grow_study(), grow_lesson(int), grow_lesson_done(int, jsonb, text), grow_drills(), grow_drill_answer(bigint, text), grow_notes() from public, anon;
grant execute on function grow_home(), grow_close(date, jsonb), grow_order_set(bigint, text, text), grow_team(), grow_1on1_add(uuid, text, text, date),
  grow_study(), grow_lesson(int), grow_lesson_done(int, jsonb, text), grow_drills(), grow_drill_answer(bigint, text), grow_notes() to authenticated;
