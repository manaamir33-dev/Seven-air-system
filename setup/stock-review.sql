-- Youssef's nightly review of the day's installations, and the day close.
-- Rules (sizes in inches):
--   back to back: no duct, no reducer.
--   duct = the core hole size.  reducer = from the fan size down to the hole size, only when fan > hole.
--   (a 5" fan on a 5" hole, or a 4" on a 4", takes none; a 5" fan on a 4" hole takes a 5→4 reducer and a 4" duct.)
-- The stock already leaves when a job is marked installed (stock_deduct); this review checks what was taken, lets Youssef correct it
-- (the stock is put back and taken again), and the close is what says «the day is done». After 21:00 Cairo everyone is told if it is not closed.

create table if not exists install_review (
  installation_id bigint primary key references installations(id),
  fan_in int check (fan_in in (4, 5, 6, 8, 10, 12, 14)),
  hole_in int check (hole_in in (4, 5, 6, 8, 10, 12)),
  back_to_back boolean not null default false,
  warranty text check (warranty in ('both', 'device', 'install', 'none')),   -- both = device + installation, device = device only, install = installation only
  pre_installed boolean not null default false,                               -- the flat already had its ducting
  flags jsonb not null default '[]',
  reviewed_by uuid references app_users(id),
  reviewed_at timestamptz,
  updated_by uuid references app_users(id),
  updated_at timestamptz not null default now()
);
create table if not exists stock_day_close (
  day date primary key,
  closed_by uuid not null references app_users(id),
  closed_at timestamptz not null default now(),
  installs int not null default 0,
  flagged int not null default 0
);
do $$ declare t text; begin
  foreach t in array array['install_review', 'stock_day_close'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    if not exists (select 1 from pg_trigger where tgname = 'audit_' || t) then
      execute format('create trigger audit_%s after insert or update or delete on %I for each row execute function audit_trigger()', t, t);
    end if;
    if not exists (select 1 from pg_trigger where tgname = 'keep_' || t) then
      execute format('create trigger keep_%s before delete on %I for each row execute function no_delete()', t, t);
    end if;
  end loop;
end $$;

create or replace function ar_nums(t text) returns int[] language sql immutable as $$
  select coalesce(array(select m[1]::int from regexp_matches(translate(coalesce(t, ''), '٠١٢٣٤٥٦٧٨٩', '0123456789'), '(\d+)', 'g') m), '{}'::int[])
$$;

create or replace function review_expected(p_fan int, p_hole int, p_b2b boolean) returns jsonb language sql immutable as $$
  select case
    when coalesce(p_b2b, false) then jsonb_build_object('b2b', true)
    when p_fan is null or p_hole is null then null
    else jsonb_build_object('b2b', false, 'duct', p_hole,
      'reducer_from', case when p_fan > p_hole then p_fan end, 'reducer_to', case when p_fan > p_hole then p_hole end)
  end
$$;

-- what looks wrong on a job: the list of lines (Egyptian Arabic) shown in red to Youssef and told to management at the close
create or replace function review_flags(p_id bigint) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r install_review; e jsonb; f text[] := '{}'; it record; nm int[]; ducts int[] := '{}'; reds int[][] := '{}'; red_n int := 0;
        red_match boolean := false; devs int[] := '{}'; d int;
begin
  select * into r from install_review where installation_id = p_id;
  e := review_expected(r.fan_in, r.hole_in, coalesce(r.back_to_back, false));
  if e is null then return to_jsonb(array['حجم المروحة وفتحة الكور لسه ماتسجلوش']); end if;
  for it in select p.name, p.size, p.kind from installation_items x join products p on p.id = x.product_id where x.installation_id = p_id loop
    if it.name like 'علب صاج%' or it.name = 'صاج' then
      nm := ar_nums(coalesce(it.size, '') || ' ' || it.name); if cardinality(nm) > 0 then ducts := ducts || nm[1]; end if;
    elsif it.name like 'مسلوب%' or it.name like 'مساليب%' then
      nm := ar_nums(it.name);
      if cardinality(nm) >= 2 then
        red_n := red_n + 1;
        if (e->>'reducer_from') is not null and nm[1] = (e->>'reducer_from')::int and nm[2] = (e->>'reducer_to')::int then red_match := true; end if;
      end if;
    elsif it.kind = 'device' and it.name like 'بلاور%' then
      nm := ar_nums(it.size); if cardinality(nm) > 0 then devs := devs || nm[1]; end if;
    end if;
  end loop;
  if (e->>'b2b')::boolean then
    if cardinality(ducts) > 0 then f := f || 'باك تو باك ومعاه صاج'; end if;
    if red_n > 0 then f := f || 'باك تو باك ومعاه مسلوب'; end if;
  else
    d := (e->>'duct')::int;
    if cardinality(ducts) = 0 then f := f || ('مفيش علبة صاج ' || d || ' بوصة');
    elsif exists (select 1 from unnest(ducts) x where x <> d) then f := f || ('الصاج مش ' || d || ' بوصة زي فتحة الكور'); end if;
    if (e->>'reducer_from') is not null and not red_match then f := f || ('مسلوب من ' || (e->>'reducer_from') || ' إلى ' || (e->>'reducer_to') || ' ناقص');
    elsif (e->>'reducer_from') is null and red_n > 0 then f := f || 'فيه مسلوب والمروحة على فتحة بنفس حجمها'; end if;
    if r.fan_in >= 6 and r.fan_in = r.hole_in then f := f || ('مروحة ' || r.fan_in || ' بوصة على فتحة ' || r.hole_in || ': راجع المسلوب'); end if;
    if cardinality(devs) > 0 and exists (select 1 from unnest(devs) x where x <> r.fan_in) then f := f || 'المروحة اللي اتصرفت مش بحجم المروحة المسجلة'; end if;
  end if;
  return to_jsonb(f);
end $$;

create or replace function review_job(i installations) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', i.id, 'code', i.code, 'time', i.time_text, 'customer', i.customer_name, 'status', i.status, 'team', i.team_text,
    'stock_done', i.stock_done_at is not null,
    'items', (select coalesce(jsonb_agg(jsonb_build_object('product_id', x.product_id, 'name', p.name, 'size', p.size, 'qty', x.qty, 'unit', p.unit) order by p.name, p.size), '[]')
              from installation_items x join products p on p.id = x.product_id where x.installation_id = i.id),
    'spec', (select jsonb_build_object('fan', r.fan_in, 'hole', r.hole_in, 'b2b', r.back_to_back, 'warranty', r.warranty, 'pre', r.pre_installed) from install_review r where r.installation_id = i.id),
    'expected', (select review_expected(r.fan_in, r.hole_in, r.back_to_back) from install_review r where r.installation_id = i.id),
    'flags', review_flags(i.id),
    'reviewed_at', (select r.reviewed_at from install_review r where r.installation_id = i.id))
$$;

-- the day: jobs of that date, and the last days that are still not closed
create or replace function review_list(p_day date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('stock'); d date := coalesce(p_day, cairo_today());
begin
  return jsonb_build_object('day', d, 'today', cairo_today(),
    'closed', (select jsonb_build_object('by', a.name, 'at', c.closed_at, 'installs', c.installs, 'flagged', c.flagged) from stock_day_close c join app_users a on a.id = c.closed_by where c.day = d),
    'open_days', (select coalesce(jsonb_agg(x.day order by x.day), '[]') from (
        select distinct i.scheduled_date day from installations i
        where i.status = 'installed' and i.scheduled_date between cairo_today() - 7 and cairo_today()
          and not exists (select 1 from stock_day_close c where c.day = i.scheduled_date)) x),
    'jobs', (select coalesce(jsonb_agg(review_job(i) order by i.time_text nulls last, i.id), '[]') from installations i
             where i.scheduled_date = d and i.status in ('installed', 'distributed', 'new', 'seen')));
end $$;

-- every product with a size, for the pickers (no prices)
create or replace function review_catalog() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('stock');
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'size', p.size, 'unit', p.unit, 'group', g.name, 'qty', stock_qty(p.id)) order by g.sort, p.name, p.size), '[]')
          from products p left join product_groups g on g.id = p.group_id where p.active and coalesce(g.name, '') <> 'إضافات الكوتيشن');
end $$;

-- Youssef corrects a job: spec (fan, hole, back to back, warranty) and what was taken. The stock is put back and taken again if it already left.
create or replace function review_save(p_id bigint, p_spec jsonb, p_items jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock'); i installations; it jsonb; before_items jsonb;
begin
  select * into i from installations where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if exists (select 1 from stock_day_close where day = i.scheduled_date) then raise exception 'day_closed'; end if;
  if i.collected_at is not null and i.stock_done_at is not null then raise exception 'locked_after_collection'; end if;
  if p_spec is not null then
    insert into install_review (installation_id, fan_in, hole_in, back_to_back, warranty, pre_installed, updated_by, updated_at)
    values (p_id, nullif(p_spec->>'fan', '')::int, nullif(p_spec->>'hole', '')::int, coalesce((p_spec->>'b2b')::boolean, false), nullif(p_spec->>'warranty', ''),
            coalesce((p_spec->>'pre')::boolean, false), u.id, now())
    on conflict (installation_id) do update set fan_in = excluded.fan_in, hole_in = excluded.hole_in, back_to_back = excluded.back_to_back,
      warranty = excluded.warranty, pre_installed = excluded.pre_installed, updated_by = u.id, updated_at = now();
  end if;
  if p_items is not null then
    select coalesce(jsonb_agg(jsonb_build_object('product_id', product_id, 'qty', qty)), '[]') into before_items from installation_items where installation_id = p_id;
    if i.stock_done_at is not null then perform stock_return(p_id); end if;
    delete from installation_items where installation_id = p_id;
    for it in select * from jsonb_array_elements(p_items) loop
      if coalesce((it->>'qty')::numeric, 0) > 0 then
        insert into installation_items (installation_id, product_id, qty) values (p_id, (it->>'product_id')::bigint, (it->>'qty')::numeric);
      end if;
    end loop;
    perform log_event(p_id, 'review_items', jsonb_build_object('before', before_items, 'after', p_items));
    if i.collected_at is not null or i.status = 'installed' then perform stock_deduct(p_id); end if;
  end if;
  return review_job((select x from installations x where x.id = p_id));
end $$;

-- closes the day: every installed job needs its spec; the flags are saved with the close and told to management
create or replace function review_close(p_day date) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock'); i record; n int := 0; bad int := 0; fl jsonb; lines text[] := '{}'; missing text[] := '{}';
begin
  if p_day > cairo_today() then raise exception 'future_day'; end if;
  if exists (select 1 from stock_day_close where day = p_day) then raise exception 'already_closed'; end if;
  for i in select * from installations where scheduled_date = p_day and status = 'installed' loop
    if not exists (select 1 from install_review r where r.installation_id = i.id and (r.back_to_back or (r.fan_in is not null and r.hole_in is not null))) then
      missing := missing || i.code;
    end if;
  end loop;
  if cardinality(missing) > 0 then raise exception 'spec_missing:%', array_to_string(missing, ' ، '); end if;
  for i in select * from installations where scheduled_date = p_day and status = 'installed' loop
    fl := review_flags(i.id); n := n + 1;
    insert into install_review (installation_id, flags, reviewed_by, reviewed_at, updated_by) values (i.id, fl, u.id, now(), u.id)
      on conflict (installation_id) do update set flags = fl, reviewed_by = u.id, reviewed_at = now();
    if jsonb_array_length(fl) > 0 then bad := bad + 1; lines := lines || (i.code || ': ' || (fl->>0)); end if;
  end loop;
  insert into stock_day_close (day, closed_by, installs, flagged) values (p_day, u.id, n, bad);
  perform notify(mgmt_ids() || key_ids(array['owner']), 'stock_review', 'يوسف قفل مخزن ' || to_char(p_day, 'DD/MM'),
    case when n = 0 then 'مفيش تركيبات في اليوم ده' when bad = 0 then n || ' تركيبة، كلها مظبوطة' else n || ' تركيبة، ' || bad || ' فيها ملاحظات — ' || array_to_string(lines, ' | ') end, 'stock', null);
  return jsonb_build_object('ok', true, 'installs', n, 'flagged', bad);
end $$;

-- run by pg_cron at 21:00 Cairo: a job day with installed jobs that is not closed is told to everyone, once a day
create or replace function review_night_check() returns int language plpgsql security definer set search_path = public as $$
declare d date; days text[] := '{}'; today date := cairo_today(); told text;
begin
  if extract(hour from now() at time zone 'Africa/Cairo') < 21 then return 0; end if;
  told := coalesce(setting('review_night_told', '""') #>> '{}', '');
  if told = today::text then return 0; end if;
  for d in select distinct i.scheduled_date from installations i
           where i.status = 'installed' and i.scheduled_date between today - 3 and today
             and not exists (select 1 from stock_day_close c where c.day = i.scheduled_date) order by 1 loop
    days := days || to_char(d, 'DD/MM');
  end loop;
  if cardinality(days) = 0 then return 0; end if;
  perform notify(mgmt_ids() || key_ids(array['owner', 'youssef']), 'stock_review', 'يوسف لسه ما قفلش المخزن',
    'لسه مقفولش: ' || array_to_string(days, '، ') || '. لازم يتقفل يوم بيوم.', 'stock', null);
  insert into settings (key, value) values ('review_night_told', to_jsonb(today::text)) on conflict (key) do update set value = excluded.value;
  return cardinality(days);
end $$;

revoke execute on function review_night_check(), review_job(installations), review_flags(bigint), ar_nums(text), review_expected(int, int, boolean) from public, anon, authenticated;
revoke execute on function review_list(date), review_catalog(), review_save(bigint, jsonb, jsonb), review_close(date) from public, anon;
grant execute on function review_list(date), review_catalog(), review_save(bigint, jsonb, jsonb), review_close(date) to authenticated;
