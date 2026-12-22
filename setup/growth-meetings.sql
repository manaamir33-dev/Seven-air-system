-- Weekly 1-on-1 meetings, daily question per rep, tasks from meetings, and the quote lock.
-- Run after growth.sql / growth-chats.sql. Coach (scheduled task) writes agendas, questions and tasks directly.

create table if not exists mgr_meet_slots (
  rep_id uuid primary key references app_users(id),
  dow int not null check (dow between 0 and 6),   -- 0 = Sunday ... 6 = Saturday (postgres dow)
  at_time text not null default '12:00' check (at_time ~ '^[0-2][0-9]:[0-5][0-9]$'),
  set_by uuid references app_users(id),
  at timestamptz not null default now()
);

create table if not exists mgr_meetings (
  id bigserial primary key,
  rep_id uuid not null references app_users(id),
  day date not null,
  at_time text not null default '12:00',
  status text not null default 'planned' check (status in ('planned','done','cancelled')),
  agenda jsonb,          -- {topic, why, goal, points:[{title, say}], ask:[..]}  written by the coach
  agenda_at timestamptz,
  summary text,          -- written by Mohamed after the meeting
  summary_by uuid references app_users(id),
  summary_at timestamptz,
  coach_at timestamptz,  -- when the coach turned the summary into tasks and questions
  created_at timestamptz not null default now(),
  unique (rep_id, day)
);

create table if not exists mgr_rep_tasks (
  id bigserial primary key,
  rep_id uuid not null references app_users(id),
  meeting_id bigint references mgr_meetings(id),
  source text not null default 'meeting' check (source in ('meeting','chat','coach')),
  title text not null,
  detail text,
  due date not null,
  status text not null default 'open' check (status in ('open','done')),
  done_note text,
  done_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists mgr_daily_q (
  id bigserial primary key,
  rep_id uuid not null references app_users(id),
  day date not null,
  source text not null default 'chat' check (source in ('chat','meeting','retry')),
  topic text,
  q text not null,
  opts jsonb not null,     -- 4 strings
  correct int not null check (correct between 0 and 3),
  expl jsonb not null,     -- 4 strings: why each option is right or wrong
  why text,                -- what in this rep's own work made the coach ask this
  pick int,
  ok boolean,
  answered_at timestamptz,
  retry_of bigint references mgr_daily_q(id),
  created_at timestamptz not null default now()
);
create index if not exists mgr_daily_q_rep on mgr_daily_q(rep_id, day);
create index if not exists mgr_rep_tasks_rep on mgr_rep_tasks(rep_id, status);

do $$ declare t text; begin
  foreach t in array array['mgr_meet_slots','mgr_meetings','mgr_rep_tasks','mgr_daily_q'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('drop trigger if exists audit_%s on %I', t, t);
    execute format('create trigger audit_%s after insert or update or delete on %I for each row execute function audit_trigger()', t, t);
    execute format('drop trigger if exists keep_%s on %I', t, t);
    execute format('create trigger keep_%s before delete on %I for each row execute function no_delete()', t, t);
  end loop;
end $$;
revoke all on sequence mgr_meetings_id_seq, mgr_rep_tasks_id_seq, mgr_daily_q_id_seq from anon, authenticated;

-- internal: make sure every rep with a slot has meetings for the next two weeks
create or replace function public.grow_meet_ensure() returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  insert into mgr_meetings (rep_id, day, at_time)
  select s.rep_id, d::date, s.at_time
  from mgr_meet_slots s join app_users a on a.id = s.rep_id and a.active,
       generate_series(cairo_today(), cairo_today() + 13, interval '1 day') d
  where extract(dow from d) = s.dow
  on conflict (rep_id, day) do nothing;
end $$;
revoke execute on function grow_meet_ensure() from public, anon, authenticated;

create or replace function public.grow_meetings() returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare u app_users := must('sales_manager'); t date := cairo_today(); r jsonb;
begin
  perform grow_meet_ensure();
  select jsonb_build_object(
    'today', t,
    'slots', coalesce((select jsonb_agg(jsonb_build_object('rep_id', s.rep_id, 'dow', s.dow, 'at_time', s.at_time)) from mgr_meet_slots s), '[]'),
    'reps', coalesce((select jsonb_agg(jsonb_build_object(
        'id', a.id, 'name', a.name,
        'answered7', (select count(*) from mgr_daily_q q where q.rep_id = a.id and q.answered_at > now() - interval '7 days'),
        'right7', (select count(*) from mgr_daily_q q where q.rep_id = a.id and q.answered_at > now() - interval '7 days' and q.ok),
        'open_q', (select count(*) from mgr_daily_q q where q.rep_id = a.id and q.day <= t and q.answered_at is null),
        'open_t', (select count(*) from mgr_rep_tasks k where k.rep_id = a.id and k.status = 'open'),
        'late_t', (select count(*) from mgr_rep_tasks k where k.rep_id = a.id and k.status = 'open' and k.due < t),
        'done_t7', (select count(*) from mgr_rep_tasks k where k.rep_id = a.id and k.done_at > now() - interval '7 days'),
        'missing_summary', (select count(*) from mgr_meetings m where m.rep_id = a.id and m.status = 'planned' and m.day < t)
      ) order by a.name) from app_users a where a.role = 'sales' and a.active), '[]'),
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'id', m.id, 'rep_id', m.rep_id, 'name', a.name, 'day', m.day, 'at_time', m.at_time, 'status', m.status,
        'agenda', m.agenda, 'summary', m.summary, 'summary_at', m.summary_at, 'coach_at', m.coach_at,
        'tasks', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'title', k.title, 'status', k.status, 'due', k.due, 'note', k.done_note) order by k.id) from mgr_rep_tasks k where k.meeting_id = m.id), '[]')
      ) order by m.day desc, a.name)
      from mgr_meetings m join app_users a on a.id = m.rep_id
      where m.status <> 'cancelled' and m.day between t - 28 and t + 14), '[]')
  ) into r;
  return r;
end $$;

create or replace function public.grow_meet_slot_set(p_rep uuid, p_dow int, p_time text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare u app_users := must('sales_manager'); old mgr_meet_slots;
begin
  if not exists (select 1 from app_users where id = p_rep and role = 'sales' and active) then raise exception 'bad_rep'; end if;
  if p_dow is null or p_dow < 0 or p_dow > 6 then raise exception 'bad_dow'; end if;
  if p_time is null or p_time !~ '^[0-2][0-9]:[0-5][0-9]$' then raise exception 'bad_time'; end if;
  select * into old from mgr_meet_slots where rep_id = p_rep;
  insert into mgr_meet_slots (rep_id, dow, at_time, set_by) values (p_rep, p_dow, p_time, u.id)
  on conflict (rep_id) do update set dow = excluded.dow, at_time = excluded.at_time, set_by = excluded.set_by, at = now();
  if old.rep_id is not null and old.dow <> p_dow then
    update mgr_meetings set status = 'cancelled' where rep_id = p_rep and status = 'planned' and day >= cairo_today() and summary is null;
  end if;
  update mgr_meetings set status = 'planned' where rep_id = p_rep and status = 'cancelled' and day >= cairo_today() and extract(dow from day) = p_dow;
  update mgr_meetings set at_time = p_time where rep_id = p_rep and status = 'planned' and day >= cairo_today() and summary is null;
  perform grow_meet_ensure();
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.grow_meet_move(p_id bigint, p_day date, p_time text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare u app_users := must('sales_manager'); m mgr_meetings;
begin
  select * into m from mgr_meetings where id = p_id;
  if not found then raise exception 'no_meeting'; end if;
  if m.status <> 'planned' or m.summary is not null then raise exception 'meeting_closed'; end if;
  if p_day < cairo_today() or p_day > cairo_today() + 60 then raise exception 'bad_day'; end if;
  if p_time is null or p_time !~ '^[0-2][0-9]:[0-5][0-9]$' then raise exception 'bad_time'; end if;
  if exists (select 1 from mgr_meetings where rep_id = m.rep_id and day = p_day and id <> m.id) then raise exception 'day_taken'; end if;
  update mgr_meetings set day = p_day, at_time = p_time, agenda = case when day = p_day then agenda else null end, agenda_at = case when day = p_day then agenda_at else null end where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.grow_meet_summary(p_id bigint, p_text text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare u app_users := must('sales_manager'); m mgr_meetings;
begin
  select * into m from mgr_meetings where id = p_id;
  if not found or m.status = 'cancelled' then raise exception 'no_meeting'; end if;
  if m.day > cairo_today() then raise exception 'summary_future'; end if;
  if length(trim(coalesce(p_text, ''))) < 40 then raise exception 'summary_short'; end if;
  if length(p_text) > 6000 then raise exception 'summary_long'; end if;
  update mgr_meetings set summary = trim(p_text), summary_by = u.id, summary_at = now(), status = 'done', coach_at = null where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

-- rep side
create or replace function public.rep_daily() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
declare u app_users := must('sell'); t date := cairo_today();
begin
  return jsonb_build_object(
    'day', t,
    'gate', crm_gate(u.id),
    'qs', coalesce((select jsonb_agg(
        case when q.answered_at is null
          then jsonb_build_object('id', q.id, 'day', q.day, 'topic', q.topic, 'q', q.q, 'opts', q.opts, 'source', q.source)
          else jsonb_build_object('id', q.id, 'day', q.day, 'topic', q.topic, 'q', q.q, 'opts', q.opts, 'source', q.source,
                                  'pick', q.pick, 'ok', q.ok, 'correct', q.correct, 'expl', q.expl, 'why', q.why) end
        order by q.day, q.id)
      from mgr_daily_q q where q.rep_id = u.id and q.day <= t and (q.answered_at is null or q.day = t)), '[]'),
    'tasks', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'title', k.title, 'detail', k.detail, 'due', k.due, 'status', k.status,
        'late', k.status = 'open' and k.due < t, 'note', k.done_note) order by k.status desc, k.due, k.id)
      from mgr_rep_tasks k where k.rep_id = u.id and (k.status = 'open' or k.done_at > now() - interval '7 days')), '[]'),
    'meeting', (select jsonb_build_object('day', m.day, 'at_time', m.at_time) from mgr_meetings m
                where m.rep_id = u.id and m.status = 'planned' and m.day >= t order by m.day limit 1),
    'stats', jsonb_build_object(
      'answered', (select count(*) from mgr_daily_q q where q.rep_id = u.id and q.answered_at > now() - interval '30 days'),
      'right', (select count(*) from mgr_daily_q q where q.rep_id = u.id and q.answered_at > now() - interval '30 days' and q.ok))
  );
end $$;

create or replace function public.rep_q_answer(p_id bigint, p_pick int) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare u app_users := must('sell'); q mgr_daily_q; d date;
begin
  select * into q from mgr_daily_q where id = p_id and rep_id = u.id for update;
  if not found then raise exception 'not_found'; end if;
  if q.answered_at is not null then raise exception 'already_answered'; end if;
  if p_pick is null or p_pick < 0 or p_pick > 3 then raise exception 'bad_pick'; end if;
  update mgr_daily_q set pick = p_pick, ok = (p_pick = q.correct), answered_at = now() where id = q.id;
  if p_pick <> q.correct and q.source <> 'retry' then
    d := cairo_today() + 2;
    if extract(dow from d) = 5 then d := d + 1; end if;
    insert into mgr_daily_q (rep_id, day, source, topic, q, opts, correct, expl, why, retry_of)
    values (q.rep_id, d, 'retry', q.topic, q.q, q.opts, q.correct, q.expl, q.why, q.id);
  end if;
  return jsonb_build_object('ok', p_pick = q.correct, 'correct', q.correct, 'expl', q.expl, 'why', q.why);
end $$;

create or replace function public.rep_task_done(p_id bigint, p_note text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare u app_users := must('sell');
begin
  if length(trim(coalesce(p_note, ''))) < 10 then raise exception 'note_short'; end if;
  update mgr_rep_tasks set status = 'done', done_note = trim(p_note), done_at = now() where id = p_id and rep_id = u.id and status = 'open';
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object('ok', true);
end $$;

-- what is waiting for a rep: calls, the daily question, overdue tasks. Nothing locks the quotes any more (Mana, Dec 2026):
-- 'blocked' stays in the answer, always false; the counts are shown on his home and on #/daily.
create or replace function public.crm_gate(p_user uuid) returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
declare n int := crm_open_quotes(p_user); lim int := (crm_rules()->>'block_at')::int; ex quote_exceptions; u app_users;
        oq int := 0; ot int := 0; tk int := 0; ex_ok boolean; calls_b boolean; daily_b boolean;
begin
  select * into u from app_users where id = p_user;
  select * into ex from quote_exceptions where sales_id = p_user and (status = 'pending' or (status = 'approved' and until > now())) order by id desc limit 1;
  ex_ok := coalesce(ex.status = 'approved', false);
  if u.role = 'sales' then
    select count(*) into oq from mgr_daily_q where rep_id = p_user and day <= cairo_today() and answered_at is null;
    select count(*) into ot from mgr_rep_tasks where rep_id = p_user and status = 'open' and due < cairo_today();
    select count(*) into tk from mgr_rep_tasks where rep_id = p_user and status = 'open' and due >= cairo_today();
  end if;
  calls_b := u.role = 'sales' and n >= lim and not ex_ok;
  daily_b := u.role = 'sales' and (oq + ot) > 0 and not ex_ok;
  return jsonb_build_object('open', n, 'limit', lim, 'sales', u.role = 'sales',
    'blocked', false,
    'reason', null,
    'daily_q', oq, 'daily_t', ot, 'tasks_open', tk,
    'exception', case when ex.id is null then null else jsonb_build_object('id', ex.id, 'status', ex.status, 'until', ex.until, 'owner_ok', ex.owner_ok, 'manager_ok', ex.manager_ok) end);
end $$;

revoke execute on function grow_meetings(), grow_meet_slot_set(uuid,int,text), grow_meet_move(bigint,date,text), grow_meet_summary(bigint,text),
  rep_daily(), rep_q_answer(bigint,int), rep_task_done(bigint,text) from public, anon;
grant execute on function grow_meetings(), grow_meet_slot_set(uuid,int,text), grow_meet_move(bigint,date,text), grow_meet_summary(bigint,text),
  rep_daily(), rep_q_answer(bigint,int), rep_task_done(bigint,text) to authenticated;
