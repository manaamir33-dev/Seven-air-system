-- Sales desk («إدارة السيلز»): one page where Mohamed and Mana set targets, deductions, customer discounts and the rules.
-- A past month keeps the base pay, commission rate and unlock share it was worked under.
alter table public.sales_targets add column if not exists base numeric check (base >= 0);

-- the rules a month is paid by: the snapshot kept when they were later changed, otherwise today's
create or replace function public.sales_rules_at(p_month date) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce((select x->'rules' from jsonb_array_elements(setting('sales_rules_past', '[]')) x
    where (x->>'until')::date >= month_of(p_month) order by (x->>'until')::date limit 1), sales_rules())
$$;

create or replace function public.sales_base_at(p_user uuid, p_month date) returns numeric
language sql stable security definer set search_path to 'public' as $$
  select coalesce((select base from sales_targets where user_id = p_user and month = month_of(p_month)),
    (select base_salary from sales_profiles where user_id = p_user), 0)
$$;

-- this month's base is the running one and earlier months keep the old figure; another month's base is that month's alone
create or replace function public.sales_base_put(p_user uuid, p_month date, p_base numeric) returns void
language plpgsql security definer set search_path to 'public' as $$
declare cur date := month_of(cairo_today()); m date := month_of(p_month); old numeric := coalesce((select base_salary from sales_profiles where user_id = p_user), 0);
begin
  if p_base is null or p_base < 0 then raise exception 'bad_amount'; end if;
  if sales_base_at(p_user, m) = p_base then return; end if;
  if m > cur then raise exception 'bad_state'; end if;
  if m < cur then
    insert into sales_targets (user_id, month, base) values (p_user, m, p_base) on conflict (user_id, month) do update set base = excluded.base;
    return;
  end if;
  insert into sales_targets (user_id, month, base) values (p_user, (cur - interval '1 month')::date, old) on conflict (user_id, month) do nothing;
  update sales_targets set base = old where user_id = p_user and month < cur and base is null;
  update sales_targets set base = null where user_id = p_user and month = cur and base is not null;
  insert into sales_profiles (user_id, base_salary) values (p_user, p_base) on conflict (user_id) do update set base_salary = excluded.base_salary;
end $$;

create or replace function public.sales_desk(p_month date default null) returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
declare u app_users := must('sales_manager'); cur date := month_of(cairo_today()); m date := month_of(coalesce(p_month, cairo_today()));
begin
  return jsonb_build_object('month', m, 'current', cur, 'is_owner', can(u, 'owner'),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'base', sales_base_at(s.id, m), 'stats', sales_month_stats(s.id, m),
        'prev', coalesce((select t.target from sales_targets t where t.user_id = s.id and t.month = (m - interval '1 month')::date), 0)) order by s.name), '[]')
      from app_users s where s.role = 'sales' and s.active),
    'adjustments', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'user', a.user_id, 'name', s.name, 'kind', a.kind, 'amount', a.amount, 'note', a.note,
        'by', b.name, 'at', a.at, 'cancelled', a.cancelled, 'cancel_reason', a.cancel_reason,
        'pending', exists (select 1 from remove_requests r where r.kind = 'deduction' and r.ref_id = a.id and r.status = 'pending')) order by a.at desc), '[]')
      from sales_adjustments a join app_users s on s.id = a.user_id join app_users b on b.id = a.by_user where a.month = m),
    'late', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'user', c.user_id, 'name', s.name, 'day', c.day, 'minutes', c.minutes, 'text', late_text(c),
        'cost', round(sales_base_at(c.user_id, m) / (sales_rules_at(m)->>'day_divisor')::numeric * c.day_fraction, 2), 'pct', c.commission_pct, 'waived', c.waived, 'waive_reason', c.waive_reason,
        'pending', exists (select 1 from remove_requests r where r.kind = 'late' and r.ref_id = c.id and r.status = 'pending')) order by c.day desc), '[]')
      from late_cases c join app_users s on s.id = c.user_id where month_of(c.day) = m),
    'discounts', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'job', i.id, 'code', i.code, 'customer', i.customer_name, 'amount', d.amount, 'reason', d.reason,
        'status', d.status, 'by', b.name, 'at', d.requested_at, 'closed', i.collected_at is not null or i.status = 'cancelled', 'max', d.amount + case when d.status = 'approved' then (inst_money(i.id)->>'remaining')::numeric else greatest((inst_money(i.id)->>'remaining')::numeric - d.amount, 0) end)
        order by d.status = 'pending' desc, d.requested_at desc), '[]')
      from discounts d join installations i on i.id = d.installation_id join app_users b on b.id = d.requested_by
      where d.status = 'pending' or month_of((d.requested_at at time zone 'Africa/Cairo')::date) = m),
    'jobs', (select coalesce(jsonb_agg(x order by x->>'code' desc), '[]') from (select jsonb_build_object('id', i.id, 'code', i.code, 'customer', i.customer_name, 'remaining', (inst_money(i.id)->>'remaining')::numeric) x
      from installations i where i.collected_at is null and i.status <> 'cancelled' and not i.off_system) q where (x->>'remaining')::numeric > 0),
    'rules', sales_rules(), 'crm', crm_rules(), 'terms', setting('sales_terms', '[]'));
end $$;

-- targets and base pay for everyone at once; only what changed is written and announced
create or replace function public.sales_targets_save(p_month date, p jsonb) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare u app_users := must('sales_manager'); m date := month_of(coalesce(p_month, cairo_today())); x jsonb; s app_users; t numeric; b numeric; ot numeric; ob numeric; ch text[] := '{}';
begin
  for x in select * from jsonb_array_elements(p) loop
    select * into s from app_users where id = (x->>'id')::uuid and role = 'sales';
    if s.id is null then raise exception 'not_found'; end if;
    t := (x->>'target')::numeric; b := (x->>'base')::numeric;
    if t < 0 or b < 0 then raise exception 'bad_amount'; end if;
    ot := coalesce((select target from sales_targets where user_id = s.id and month = m), 0); ob := sales_base_at(s.id, m);
    if t is not null and t <> ot then
      insert into sales_targets (user_id, month, target) values (s.id, m, t) on conflict (user_id, month) do update set target = excluded.target;
      ch := ch || (s.name || ': التارجت ' || money_txt(ot) || ' ← ' || money_txt(t));
      perform notify(array[s.id], 'sales', 'تارجت شهر ' || to_char(m, 'MM/YYYY') || ': ' || money_txt(t) || ' جنيه',
        'العمولة بتفتح بعد ' || money_txt(round(t * (sales_rules_at(m)->>'unlock_share')::numeric)) || ' جنيه', 'sales', null);
    end if;
    if b is not null and b <> ob then
      perform sales_base_put(s.id, m, b);
      ch := ch || (s.name || ': الأساسي ' || money_txt(ob) || ' ← ' || money_txt(b));
      perform notify(array[s.id], 'salary', 'المرتب الأساسي بقى ' || money_txt(b) || ' جنيه', case when m = month_of(cairo_today()) then 'من شهر ' else 'لشهر ' end || to_char(m, 'MM/YYYY'), 'sales', null);
    end if;
  end loop;
  if cardinality(ch) = 0 then raise exception 'nothing_changed'; end if;
  perform notify(array_remove(key_ids(array['owner', 'mohamed']), u.id), 'sales', u.name || ' عدّل تارجت ' || to_char(m, 'MM/YYYY'), array_to_string(ch, E'\n'), 'sales', null);
  return jsonb_build_object('ok', true, 'changed', cardinality(ch));
end $$;

-- a deduction or bonus already recorded: a new amount or reason, with the one before it on record
create or replace function public.sales_adjust_edit(p_id bigint, p_amount numeric, p_note text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare u app_users := must('sales_manager'); a sales_adjustments; w text; nm text;
begin
  select * into a from sales_adjustments where id = p_id for update;
  if a.id is null then raise exception 'not_found'; end if;
  if a.cancelled or a.kind not in ('deduction', 'bonus') then raise exception 'bad_state'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'amount_required'; end if;
  if coalesce(trim(p_note), '') = '' then raise exception 'reason_required'; end if;
  if a.amount = p_amount and a.note = trim(p_note) then raise exception 'nothing_changed'; end if;
  update sales_adjustments set amount = p_amount, note = trim(p_note) where id = p_id;
  w := case a.kind when 'bonus' then 'المكافأة' else 'الخصم' end; select name into nm from app_users where id = a.user_id;
  perform notify(array[a.user_id], 'salary', w || ' اتعدل: ' || money_txt(a.amount) || ' ← ' || money_txt(p_amount) || ' جنيه', trim(p_note), 'sales', null);
  perform notify(array_remove(key_ids(array['owner', 'mohamed']), u.id), 'salary', u.name || ' عدّل ' || w || ' بتاع ' || nm || ': ' || money_txt(a.amount) || ' ← ' || money_txt(p_amount),
    'قبل: ' || coalesce(a.note, '') || E'\n' || 'بعد: ' || trim(p_note), 'sales', null);
  return jsonb_build_object('ok', true);
end $$;

-- a customer's discount: change it, or take it off with amount 0, while the job is still open
create or replace function public.discount_edit(p_id bigint, p_amount numeric, p_reason text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare u app_users := must('discount'); d discounts; i installations; room numeric; drop_it boolean := coalesce(p_amount, 0) = 0;
begin
  select * into d from discounts where id = p_id;
  if d.id is null then raise exception 'not_found'; end if;
  select * into i from installations where id = d.installation_id for update;
  select * into d from discounts where id = p_id for update;
  if d.status <> 'approved' then raise exception 'bad_state'; end if;
  if i.collected_at is not null or i.status = 'cancelled' then raise exception 'locked_after_collection'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  room := (inst_money(i.id)->>'remaining')::numeric + d.amount;
  if p_amount < 0 or p_amount > room then raise exception 'bad_amount'; end if;
  if not drop_it and p_amount = d.amount and trim(p_reason) = d.reason then raise exception 'nothing_changed'; end if;
  if drop_it then update discounts set status = 'rejected', reason = trim(p_reason), decided_by = u.id, decided_at = now() where id = p_id;
  else update discounts set amount = p_amount, reason = trim(p_reason), decided_by = u.id, decided_at = now() where id = p_id; end if;
  perform log_event(i.id, case when drop_it then 'discount_removed' else 'discount_edited' end, jsonb_build_object('from', d.amount, 'to', p_amount, 'amount', d.amount, 'reason', trim(p_reason)));
  perform notify(mgmt_ids(), 'discount', case when drop_it then 'اتشال خصم ' || money_txt(d.amount) else 'خصم اتعدل: ' || money_txt(d.amount) || ' ← ' || money_txt(p_amount) end || ' جنيه، ' || i.code,
    u.name || ': ' || trim(p_reason), 'installation', i.id);
  perform finalize_collection(i.id);
  return jsonb_build_object('ok', true);
end $$;

-- the rules. p = {"sales": {...}, "crm": {...}, "terms": ["..."]}, any part of it. Pay rules count from the 1st of this month.
create or replace function public.sales_rules_save(p jsonb) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare u app_users := must('sales_manager'); o jsonb := sales_rules(); n jsonb := sales_rules(); co jsonb := crm_rules(); cn jsonb := crm_rules(); tm jsonb; x record; q record; v numeric; arr jsonb;
  ch text[] := '{}'; prev date := (month_of(cairo_today()) - interval '1 month')::date; past jsonb := setting('sales_rules_past', '[]');
begin
  for x in select 'sales' grp, key, value from jsonb_each(coalesce(p->'sales', '{}')) union all select 'crm', key, value from jsonb_each(coalesce(p->'crm', '{}')) loop
    if x.grp = 'sales' and x.key in ('shift_start', 'shift_end') then
      if (x.value #>> '{}') !~ '^([01]\d|2[0-3]):[0-5]\d$' then raise exception 'bad_rule'; end if;
      n := n || jsonb_build_object(x.key, x.value #>> '{}'); continue;
    end if;
    if (x.grp, x.key) in (('sales', 'commission_steps'), ('crm', 'thinking_days')) then
      if jsonb_typeof(x.value) <> 'array' or jsonb_array_length(x.value) not between 1 and 10 then raise exception 'bad_rule'; end if;
      select jsonb_agg(e::numeric) into arr from jsonb_array_elements_text(x.value) e;
      if exists (select 1 from jsonb_array_elements_text(arr) e where e::numeric < 0 or e::numeric > case x.grp when 'crm' then 180 else 100 end
          or x.grp = 'crm' and (e::numeric < 1 or e::numeric <> trunc(e::numeric))) then raise exception 'bad_rule'; end if;
      if x.grp = 'sales' then n := n || jsonb_build_object(x.key, arr); else cn := cn || jsonb_build_object(x.key, arr); end if; continue;
    end if;
    select * into q from (values ('sales','break_minutes',0,240,true), ('sales','grace_minutes',0,120,true), ('sales','major_minutes',1,480,true), ('sales','minor_warnings',0,31,true),
      ('sales','major_warnings',0,31,true), ('sales','minor_day',0,5,false), ('sales','major_day',0,5,false), ('sales','steps_from',1,31,true), ('sales','day_divisor',1,31,true),
      ('sales','commission_rate',0,0.5,false), ('sales','unlock_share',0,1,false),
      ('crm','first_call_minutes',5,1440,true), ('crm','grace_minutes',0,480,true), ('crm','no_answer_max',1,jsonb_array_length(co->'no_answer_steps') + 1,true)) z(g, k, lo, hi, whole) where g = x.grp and k = x.key;
    if not found or x.value #>> '{}' !~ '^\d+(\.\d+)?$' then raise exception 'bad_rule'; end if;
    v := (x.value #>> '{}')::numeric;
    if v < q.lo or v > q.hi or q.whole and v <> trunc(v) then raise exception 'bad_rule'; end if;
    if x.grp = 'sales' then n := n || jsonb_build_object(x.key, v); else cn := cn || jsonb_build_object(x.key, v); end if;
  end loop;
  if (n->>'shift_end')::time - (n->>'shift_start')::time < interval '3 hours' or (n->>'major_minutes')::numeric <= (n->>'grace_minutes')::numeric then raise exception 'bad_rule'; end if;
  if p ? 'terms' then
    select coalesce(jsonb_agg(trim(e) order by i) filter (where trim(e) <> ''), '[]') into tm from jsonb_array_elements_text(p->'terms') with ordinality z(e, i);
    if jsonb_array_length(tm) > 40 or exists (select 1 from jsonb_array_elements_text(tm) e where length(e) > 400) then raise exception 'bad_rule'; end if;
    if tm = setting('sales_terms', '[]') then tm := null; end if;
  end if;
  select ch || coalesce(array_agg(z.label || ' ' || rule_txt(z.k, z.a) || ' ← ' || rule_txt(z.k, z.b) order by z.i), '{}') into ch from (
    select l.i, l.label, l.k, case l.g when 'crm' then co else o end -> l.k a, case l.g when 'crm' then cn else n end -> l.k b from (values
      (1,'sales','shift_start','بداية الشيفت'), (2,'sales','shift_end','نهاية الشيفت'), (3,'sales','break_minutes','البريك'), (4,'sales','grace_minutes','سماح التأخير'), (5,'sales','major_minutes','التأخير الكبير من'),
      (6,'sales','minor_warnings','تنبيهات التأخير الصغير'), (7,'sales','major_warnings','تنبيهات التأخير الكبير'), (8,'sales','minor_day','خصم التأخير الصغير'), (9,'sales','major_day','خصم التأخير الكبير'),
      (10,'sales','steps_from','خصم العمولة من التأخير رقم'), (11,'sales','commission_steps','خصم العمولة'), (12,'sales','day_divisor','اليوم = المرتب على'), (13,'sales','commission_rate','العمولة'),
      (14,'sales','unlock_share','العمولة بتفتح بعد'), (15,'crm','first_call_minutes','أول مكالمة بعد العرض خلال'), (16,'crm','grace_minutes','سماح المتابعة'),
      (17,'crm','no_answer_max','محاولات اللي ما بيردش'), (18,'crm','thinking_days','متابعات اللي بيفكر بعد')) l(i, g, k, label)) z where z.a is distinct from z.b;
  if tm is not null then ch := ch || 'البنود المكتوبة اتعدلت'::text; end if;
  if cardinality(ch) = 0 then raise exception 'nothing_changed'; end if;
  if n is distinct from o then
    -- the months before this one stay on the rules they were worked under
    if not exists (select 1 from jsonb_array_elements(past) e where (e->>'until')::date = prev) then
      past := past || jsonb_build_array(jsonb_build_object('until', prev, 'rules', o));
      insert into settings (key, value, updated_by) values ('sales_rules_past', past, u.id) on conflict (key) do update set value = excluded.value, updated_by = u.id, updated_at = now();
    end if;
    insert into settings (key, value, updated_by) values ('sales_rules', n, u.id) on conflict (key) do update set value = excluded.value, updated_by = u.id, updated_at = now();
  end if;
  if cn is distinct from co then
    insert into settings (key, value, updated_by) values ('crm_rules', cn, u.id) on conflict (key) do update set value = excluded.value, updated_by = u.id, updated_at = now();
  end if;
  if tm is not null then
    insert into settings (key, value, updated_by) values ('sales_terms', tm, u.id) on conflict (key) do update set value = excluded.value, updated_by = u.id, updated_at = now();
  end if;
  insert into audit_log (actor, action, table_name, record_id, old, new) values (u.id, 'sales_rules', 'settings', 'sales_rules',
    jsonb_build_object('sales', o, 'crm', co), jsonb_build_object('sales', n, 'crm', cn, 'terms', tm));
  perform notify(array(select id from app_users where role = 'sales' and active), 'sales', 'اللائحة اتعدلت', array_to_string(ch, E'\n'), 'sales', null);
  perform notify(array_remove(key_ids(array['owner', 'mohamed']), u.id), 'sales', u.name || ' عدّل اللائحة', array_to_string(ch, E'\n'), 'sales', null);
  return jsonb_build_object('ok', true, 'changed', to_jsonb(ch));
end $$;

create or replace function public.rule_txt(p_key text, v jsonb) returns text
language sql immutable security definer set search_path to 'public' as $$
  select case when p_key in ('commission_rate', 'unlock_share') then trim_scale((v #>> '{}')::numeric * 100) || '%'
    when p_key in ('minor_day', 'major_day') then trim_scale((v #>> '{}')::numeric) || ' يوم'
    when p_key in ('break_minutes', 'grace_minutes', 'major_minutes', 'first_call_minutes') then (v #>> '{}') || ' دقيقة'
    when p_key = 'commission_steps' then (select string_agg(e || '%', '، ' order by i) from jsonb_array_elements_text(v) with ordinality z(e, i))
    when p_key = 'thinking_days' then (select string_agg(e, '، ' order by i) from jsonb_array_elements_text(v) with ordinality z(e, i)) || ' يوم'
    else v #>> '{}' end
$$;

-- what was already there, made to follow the above: each piece must be found exactly once, or nothing is applied
do $do$
declare e record; d text;
begin
  for e in select * from (values
    (1, $x$sales_month_stats$x$, $x$r jsonb := sales_rules()$x$, $x$r jsonb := sales_rules_at(p_month)$x$),
    (2, $x$sales_month_stats$x$, $x$select coalesce((select base_salary from sales_profiles where user_id = p_user), 0) into base;$x$, $x$base := sales_base_at(p_user, m);$x$),
    (3, $x$sales_person$x$, $x$'base', (select base_salary from sales_profiles where user_id = p_user)$x$, $x$'base', sales_base_at(p_user, m)$x$),
    (4, $x$sales_me$x$, $x$'rules', sales_rules(),$x$, $x$'rules', sales_rules(), 'crm', crm_rules(), 'terms', setting('sales_terms', '[]'),$x$),
    (5, $x$sales_profile_set$x$, $x$insert into sales_profiles (user_id, base_salary) values (p_user, p_base) on conflict (user_id) do update set base_salary = excluded.base_salary;$x$, $x$perform sales_base_put(p_user, coalesce(p_month, cairo_today()), p_base);$x$),
    (6, $x$remove_target$x$, $x$where id = p_id and kind = 'deduction'$x$, $x$where id = p_id and kind in ('deduction', 'bonus')$x$),
    (7, $x$remove_target$x$, $x$'what', 'خصم ' ||$x$, $x$'what', case a.kind when 'bonus' then 'مكافأة ' else 'خصم ' end ||$x$),
    (8, $x$sales_adjust$x$, $x$return jsonb_build_object('ok', true);$x$, $x$perform notify(array_remove(key_ids(array['owner', 'mohamed']), u.id), 'salary', u.name || ' سجّل ' || case p_kind when 'bonus' then 'مكافأة ' else 'خصم ' end || money_txt(p_amount)
    || case p_kind when 'bonus' then ' لـ ' else ' على ' end || (select name from app_users where id = p_user), trim(p_note), 'sales', null);
  return jsonb_build_object('ok', true);$x$),
    (9, $x$grow_live_orders$x$, $x$now_c > time '11:15'$x$, $x$now_c > shift_start_on(r.id, t) + interval '15 minutes'$x$),
    (10, $x$grow_live_orders$x$, $x$'الشيفت 11 للـ 7. $x$, $x$'الشيفت ' || to_char(shift_start_on(r.id, t), 'HH24:MI') || ' لـ ' || to_char(shift_end_on(r.id, t), 'HH24:MI') || '. $x$)
  ) z(i, fn, was, now_is) order by i loop
    select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = e.fn;
    if position(e.now_is in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, e.was, ''))) <> length(e.was) then raise exception 'not as expected: % %', e.fn, e.i; end if;
    execute replace(d, e.was, e.now_is);
  end loop;
end $do$;

revoke all on function public.sales_rules_at(date), public.sales_base_at(uuid, date), public.sales_base_put(uuid, date, numeric), public.rule_txt(text, jsonb),
  public.sales_desk(date), public.sales_targets_save(date, jsonb), public.sales_adjust_edit(bigint, numeric, text), public.discount_edit(bigint, numeric, text), public.sales_rules_save(jsonb) from public, anon, authenticated;
grant execute on function public.sales_desk(date), public.sales_targets_save(date, jsonb), public.sales_adjust_edit(bigint, numeric, text), public.discount_edit(bigint, numeric, text), public.sales_rules_save(jsonb) to authenticated;
