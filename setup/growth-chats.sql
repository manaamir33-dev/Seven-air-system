-- Run after growth.sql and growth-seed.sql.
-- 1) Sales-chat review: Mohamed uploads a few WhatsApp chats per rep per day, the coach reads them and writes feedback into review.
-- 2) Lesson quiz v2: answers and explanations now live in growth-quiz.js, the database only records the score.
-- 3) Week 0 lessons built from the sales diagnosis.

create table if not exists mgr_chats (
  id bigserial primary key,
  day date not null default cairo_today(),
  rep_id uuid not null references app_users(id),
  outcome text not null check (outcome in ('closed','open','lost')),
  label text,
  body text not null,
  msgs int not null default 0,
  uploaded_by uuid references app_users(id),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  review jsonb   -- {verdict, good[], fix[], say}
);
create index if not exists mgr_chats_day_idx on mgr_chats(day, rep_id);
alter table mgr_chats enable row level security;
revoke all on public.mgr_chats from anon, authenticated;
revoke all on sequence public.mgr_chats_id_seq from anon, authenticated;
drop trigger if exists audit_mgr_chats on mgr_chats;
create trigger audit_mgr_chats after insert or update or delete on mgr_chats for each row execute function audit_trigger();
drop trigger if exists keep_mgr_chats on mgr_chats;
create trigger keep_mgr_chats before delete on mgr_chats for each row execute function no_delete();
insert into mgr_meta (key, value) values ('chats_per_rep_day', '2') on conflict (key) do nothing;

drop function if exists grow_lesson_done(int, jsonb, text);

CREATE OR REPLACE FUNCTION public.grow_chat_add(p_rep uuid, p_outcome text, p_body text, p_label text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u app_users := must('sales_manager'); r app_users; b text; n int; c int; tgt int;
begin
  select * into r from app_users where id = p_rep and role = 'sales' and active;
  if not found then raise exception 'bad_rep'; end if;
  if p_outcome not in ('closed','open','lost') then raise exception 'bad_outcome'; end if;
  b := grow_chat_mask(p_body);
  if length(trim(b)) < 150 then raise exception 'chat_too_short'; end if;
  if length(b) > 150000 then raise exception 'chat_too_long'; end if;
  select count(*) into c from mgr_chats where rep_id = p_rep and day = cairo_today();
  if c >= 4 then raise exception 'daily_cap'; end if;
  n := array_length(regexp_split_to_array(b, E'\n\\[?\\d{1,2}/\\d{1,2}/\\d{4}'), 1);
  insert into mgr_chats (rep_id, outcome, label, body, msgs, uploaded_by)
    values (p_rep, p_outcome, nullif(trim(coalesce(p_label,'')), ''), b, coalesce(n,0), u.id);
  return jsonb_build_object('ok', true);
end $function$;

CREATE OR REPLACE FUNCTION public.grow_chat_mask(t text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select regexp_replace(regexp_replace(translate(coalesce(t,''), '٠١٢٣٤٥٦٧٨٩', '0123456789'),
    '(\+?20|0020)?[ -]?0?1[0-9][ -]?[0-9]{3,4}[ -]?[0-9]{4}', '[رقم]', 'g'),
    'https?://\S*maps\S*', '[لوكيشن]', 'g')
$function$;

CREATE OR REPLACE FUNCTION public.grow_chats()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u app_users := must('sales_manager'); t date := cairo_today(); tgt int;
begin
  select coalesce((select value::int from mgr_meta where key = 'chats_per_rep_day'), 2) into tgt;
  return jsonb_build_object('target', tgt,
    'reps', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name,
        'today', (select count(*) from mgr_chats c where c.rep_id = s.id and c.day = t),
        'closed_today', (select count(*) from mgr_chats c where c.rep_id = s.id and c.day = t and c.outcome = 'closed')) order by s.name), '[]')
      from app_users s where s.role = 'sales' and s.active),
    'items', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'day', c.day, 'rep', s.name, 'outcome', c.outcome, 'label', c.label,
        'msgs', c.msgs, 'reviewed_at', c.reviewed_at, 'review', c.review) order by c.day desc, c.id desc), '[]')
      from (select * from mgr_chats order by day desc, id desc limit 40) c join app_users s on s.id = c.rep_id));
end $function$;

CREATE OR REPLACE FUNCTION public.grow_lesson_done(p_id integer, p_score integer, p_total integer, p_takeaway text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u app_users := must('sales_manager'); l mgr_lessons;
begin
  select * into l from mgr_lessons where id = p_id;
  if not found then raise exception 'not_found'; end if;
  if l.week > grow_week_no() then raise exception 'locked'; end if;
  if exists (select 1 from mgr_progress where lesson_id = p_id) then raise exception 'already_done'; end if;
  if length(trim(coalesce(p_takeaway, ''))) < 15 then raise exception 'takeaway_required'; end if;
  if p_total is null or p_total < 1 or p_total > 10 or p_score is null or p_score < 0 or p_score > p_total then raise exception 'bad_score'; end if;
  insert into mgr_progress (lesson_id, score, total, takeaway) values (p_id, p_score, p_total, trim(p_takeaway));
  return jsonb_build_object('ok', true, 'score', p_score, 'total', p_total);
end $function$;

revoke execute on function grow_chat_mask(text) from public, anon, authenticated;
revoke execute on function grow_chat_add(uuid, text, text, text), grow_chats(), grow_lesson_done(int, int, int, text) from public, anon;
grant execute on function grow_chat_add(uuid, text, text, text), grow_chats(), grow_lesson_done(int, int, int, text) to authenticated;
