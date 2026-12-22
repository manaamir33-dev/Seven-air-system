-- ===== 10_schema.sql =====
-- Seven Air operating system: tables.
-- Nobody writes to these tables directly: every change goes through a function in 20_logic.sql that
-- checks who is asking, records who did it, and keeps the history. Reading also goes through functions,
-- so each role only ever receives the fields it is allowed to see.

-- People who sign in to the company app: the four partners and the sales team.
create table app_users (
  id uuid primary key,                       -- the sign-in account (auth.users.id)
  name text not null,
  phone text,
  role text not null check (role in ('owner', 'partner', 'sales')),
  partner_key text check (partner_key in ('abdelrahman', 'mohamed', 'ibrahim', 'youssef')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Where company money sits: each custody holder's cash, InstaPay, wallet... and the separate reserve.
create table cash_accounts (
  id bigint generated always as identity primary key,
  holder_id uuid references app_users(id),
  method text not null check (method in ('cash', 'instapay', 'bank', 'wallet', 'other')),
  label text not null,
  kind text not null default 'operating' check (kind in ('operating', 'reserve')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Every movement of money in or out of an account. A balance is always the sum of its movements.
create table cash_movements (
  id bigint generated always as identity primary key,
  account_id bigint not null references cash_accounts(id),
  amount numeric(14, 2) not null,             -- positive in, negative out
  kind text not null check (kind in ('opening', 'collection', 'refund', 'cashback', 'expense', 'transfer_in', 'transfer_out', 'fee', 'correction')),
  ref_type text, ref_id bigint,
  note text,
  by_user uuid references app_users(id),
  at timestamptz not null default now()
);

-- Engineers and finishing companies in Seven Partners.
create table engineers (
  id bigint generated always as identity primary key,
  name text not null,
  phone text not null unique,
  company text,
  tier text not null default 'member',        -- manual membership level, independent of the points stages
  notes text,
  pin_hash text,                              -- for the partners portal
  token text unique default replace(gen_random_uuid()::text, '-', ''),
  active boolean not null default true,
  joined_at date not null default (now() at time zone 'Africa/Cairo')::date,
  created_by uuid references app_users(id),
  created_at timestamptz not null default now()
);

-- An installation: the job, from the sales upload to the warranty.
create table installations (
  id bigint generated always as identity primary key,
  code text generated always as ('SA-' || lpad(id::text, 5, '0')) stored,
  scheduled_date date not null,
  time_text text,                             -- free text, e.g. «الساعة 11 الصبح»
  sales_id uuid not null references app_users(id),
  customer_name text not null,
  customer_phone text not null,
  address text,
  location_url text,
  details text,                               -- devices and extras, as text until the catalog is in
  devices_count int not null default 1 check (devices_count >= 0),
  total_price numeric(14, 2) not null check (total_price >= 0),
  region text not null default 'inside' check (region in ('inside', 'outside')),
  transport_amount numeric(14, 2) not null default 0 check (transport_amount >= 0), -- part of total_price when outside
  extras_informed boolean not null default false,
  quote_sent boolean not null default false,
  finished_home boolean,                      -- العميل مشطّب؟
  quote_ref text,
  sales_notes text,
  engineer_id bigint references engineers(id),
  engineer_points boolean not null default true,  -- false: the job counts toward his level, with no points or cashback (he already got a discount)
  status text not null default 'new' check (status in ('new', 'seen', 'distributed', 'installed', 'postponed', 'cancelled')),
  team_text text,
  location_ok_by uuid references app_users(id),   -- exception: detailed address accepted without a map link
  missing_ok_by uuid references app_users(id), missing_ok_at timestamptz,
  location_ok_at timestamptz,
  collected_at timestamptz,                   -- set once, when everything owed is received
  off_system boolean not null default false,
  collected_before text,                      -- Mana or Mohamed: collected earlier outside the system (the reason); closed with no money and no counts  -- a warranty for a job done outside the system (old or outside customer): no money, no counts
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index on installations (scheduled_date);
create index on installations (customer_phone);

create table installation_events (
  id bigint generated always as identity primary key,
  installation_id bigint not null references installations(id),
  kind text not null,
  data jsonb not null default '{}',
  by_user uuid references app_users(id),
  at timestamptz not null default now()
);

create table installation_comments (
  id bigint generated always as identity primary key,
  installation_id bigint not null references installations(id),
  body text not null,
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);

-- Money received from (or returned to) the customer for an installation.
create table collections (
  id bigint generated always as identity primary key,
  installation_id bigint not null references installations(id),
  kind text not null check (kind in ('deposit', 'partial', 'final', 'refund')),
  amount numeric(14, 2) not null check (amount > 0),
  account_id bigint not null references cash_accounts(id),
  reference text,
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);

-- Extra discounts: the customer pays less than agreed. Approved by the owner or Mohamed.
create table discounts (
  id bigint generated always as identity primary key,
  installation_id bigint not null references installations(id),
  amount numeric(14, 2) not null check (amount > 0),
  reason text not null,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  requested_by uuid not null references app_users(id),
  decided_by uuid references app_users(id),
  requested_at timestamptz not null default now(),
  decided_at timestamptz
);

-- Seven Care: one warranty per installation.
create table warranties (
  id bigint generated always as identity primary key,
  installation_id bigint not null unique references installations(id),
  phone text not null,                        -- the phone the customer signs in with
  code_hash text not null,
  token text not null unique,                 -- the personal link
  starts_on date not null,
  ends_on date not null,
  status text not null default 'active' check (status in ('active', 'suspended')),
  owner_exception boolean not null default false,   -- activated by the owner before the collection was recorded
  activated_by uuid not null references app_users(id),
  activated_at timestamptz not null default now(),
  suspended_by uuid references app_users(id),
  suspended_at timestamptz,
  suspend_reason text,
  msg_sent_at timestamptz,                    -- the WhatsApp message with the warranty link went out
  msg_sent_by uuid references app_users(id)
);
create index on warranties (phone);

create table care_attempts (phone text not null, ok boolean not null, at timestamptz not null default now());

-- After-sales requests.
create table service_tickets (
  id bigint generated always as identity primary key,
  code text generated always as ('T-' || lpad(id::text, 4, '0')) stored,
  installation_id bigint not null references installations(id),
  problem text,
  source text not null default 'portal' check (source in ('portal', 'admin')),
  status text not null default 'open' check (status in ('open', 'following', 'solved')),
  seen_by uuid references app_users(id), seen_at timestamptz,
  solved_by uuid references app_users(id), solved_at timestamptz, solution text,
  created_at timestamptz not null default now()
);

create table ticket_notes (
  id bigint generated always as identity primary key,
  ticket_id bigint not null references service_tickets(id),
  body text not null,
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);

-- Seven Partners rewards. A cycle runs from one payout to the next; history is never erased.
create table loyalty_cycles (
  id bigint generated always as identity primary key,
  engineer_id bigint not null references engineers(id),
  opened_at timestamptz not null default now(),
  closed_at timestamptz
);
create unique index one_open_cycle on loyalty_cycles (engineer_id) where closed_at is null;

create table loyalty_entries (
  id bigint generated always as identity primary key,
  engineer_id bigint not null references engineers(id),
  cycle_id bigint not null references loyalty_cycles(id),
  installation_id bigint not null unique references installations(id),  -- an installation counts once
  base_amount numeric(14, 2) not null,
  devices int not null,
  at timestamptz not null default now()
);

create table payout_requests (
  id bigint generated always as identity primary key,
  engineer_id bigint not null references engineers(id),
  cycle_id bigint not null references loyalty_cycles(id),
  source text not null check (source in ('portal', 'admin')),
  status text not null default 'requested' check (status in ('requested', 'confirmed', 'paid', 'rejected')),
  points numeric(14, 2), amount numeric(14, 2),   -- fixed when confirmed
  cutoff timestamptz,                             -- entries up to here are paid by this request
  consent_note text,
  requested_by uuid references app_users(id),     -- null when the engineer asked from the portal
  confirmed_by uuid references app_users(id), confirmed_at timestamptz,
  paid_by uuid references app_users(id), paid_at timestamptz, account_id bigint references cash_accounts(id),
  requested_at timestamptz not null default now()
);

-- Settings the owner can change (rates, point value...). Values marked demo are not approved numbers.
create table settings (key text primary key, value jsonb not null, updated_by uuid references app_users(id), updated_at timestamptz not null default now());

create table notifications (
  id bigint generated always as identity primary key,
  user_id uuid not null references app_users(id),
  kind text not null,
  title text not null,
  body text,
  ref_type text, ref_id bigint,
  at timestamptz not null default now(),
  read_at timestamptz
);
create index on notifications (user_id, read_at);

create table audit_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  action text not null,
  table_name text, record_id text,
  old jsonb, new jsonb
);

-- Nothing is reachable directly; the functions are the only door.
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;


-- ===== 15_finance_schema.sql =====
-- Seven Air: the accounts side. Expenses, transfers, the reserve, corrections, partners' accounts,
-- recurring obligations, suppliers, stock, the weekly closing, the sales team and the technicians.
-- Money still lives in cash_movements: every table here points to the movements it created.

alter table cash_movements drop constraint cash_movements_kind_check;
alter table cash_movements add constraint cash_movements_kind_check check (kind in (
  'opening', 'collection', 'refund', 'cashback', 'expense', 'transfer_in', 'transfer_out', 'fee', 'correction',
  'to_reserve', 'from_reserve', 'supplier_payment', 'partner_draw', 'partner_payout', 'shortage', 'surplus', 'other_income'));
alter table cash_accounts add column location text;          -- where the reserve physically is

alter table collections drop constraint collections_kind_check;
alter table collections add constraint collections_kind_check check (kind in ('deposit', 'partial', 'final', 'refund', 'correction', 'extra'));
alter table collections drop constraint collections_amount_check;
alter table collections add constraint collections_amount_check check (amount > 0 or kind = 'correction');

-- What an installation costs us: transport (900 inside Cairo and Giza, or the real cost outside) and the products used.
alter table installations add column transport_cost numeric(14, 2);
alter table installations add column cost_snapshot numeric(14, 2);         -- fixed once, when stock is deducted
alter table installations add column stock_done_at timestamptz;

-- ── expenses ──
create table expenses (
  id bigint generated always as identity primary key,
  account_id bigint not null references cash_accounts(id),
  amount numeric(14, 2) not null check (amount > 0),
  category text not null,
  description text not null,
  spent_on date not null,                       -- the period it belongs to (may differ from the day it was paid)
  link_type text check (link_type in ('supplier', 'technician', 'employee', 'engineer', 'obligation', 'installation', 'transfer')),
  link_id bigint,
  link_user uuid references app_users(id),
  source text not null default 'manual' check (source in ('manual', 'fee', 'salary', 'tech_pay', 'tech_advance', 'cashback', 'obligation', 'refund')),
  movement_id bigint references cash_movements(id),
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);
create index on expenses (spent_on);

-- ── transfers between custody holders ──
create table transfers (
  id bigint generated always as identity primary key,
  from_account bigint not null references cash_accounts(id),
  to_account bigint not null references cash_accounts(id),
  amount numeric(14, 2) not null check (amount > 0),
  fee numeric(14, 2) not null default 0 check (fee >= 0),
  note text,
  status text not null default 'pending' check (status in ('pending', 'confirmed', 'cancelled')),
  by_user uuid not null references app_users(id),
  confirmed_by uuid references app_users(id),
  created_at timestamptz not null default now(),
  confirmed_at timestamptz,
  reminded_at timestamptz
);

-- ── the reserve: every move needs all four partners ──
create table reserve_requests (
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('deposit', 'withdraw', 'profit')),   -- profit: a week's distribution; shares to partners + a part to the reserve
  amount numeric(14, 2) not null check (amount > 0 or (kind = 'profit' and amount = 0)),
  reason text not null,
  account_id bigint references cash_accounts(id),   -- the operating account money comes from (deposit) or goes to (withdraw)
  shares jsonb,                                     -- profit only: {partner_key: amount}
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'executed')),
  check (account_id is not null or amount = 0),
  week_id bigint,
  requested_by uuid not null references app_users(id),
  executed_by uuid references app_users(id),
  created_at timestamptz not null default now(),
  executed_at timestamptz
);
create table reserve_votes (
  request_id bigint not null references reserve_requests(id),
  partner_key text not null check (partner_key in ('abdelrahman', 'mohamed', 'ibrahim', 'youssef')),
  approve boolean not null,
  note text,
  by_user uuid not null references app_users(id),
  at timestamptz not null default now(),
  primary key (request_id, partner_key)
);

-- ── corrections: never edit a movement; ask, the owner approves, a new movement fixes it ──
create table corrections (
  id bigint generated always as identity primary key,
  movement_id bigint not null references cash_movements(id),
  old_amount numeric(14, 2) not null,
  new_amount numeric(14, 2) not null,
  reason text not null,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  requested_by uuid not null references app_users(id),
  decided_by uuid references app_users(id),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  fix_movement_id bigint references cash_movements(id)
);

-- ── partners' personal accounts (not the company cash they hold) ──
create table partner_entries (
  id bigint generated always as identity primary key,
  partner_key text not null check (partner_key in ('abdelrahman', 'mohamed', 'ibrahim', 'youssef')),
  kind text not null check (kind in ('opening', 'draw', 'profit_share', 'payout', 'shortage', 'settlement')),
  amount numeric(14, 2) not null,               -- + the company owes the partner more, − less
  note text,
  movement_id bigint references cash_movements(id),
  week_id bigint,
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);

-- ── recurring obligations (ads, rent...) and their due dates ──
create table obligations (
  id bigint generated always as identity primary key,
  name text not null,
  amount numeric(14, 2) not null check (amount > 0),
  category text not null default 'أخرى',
  every_days int check (every_days > 0),        -- every N days from start_on …
  month_days int[],                             -- … or on these days of each month
  start_on date not null,
  status text not null default 'active' check (status in ('requested', 'active', 'stopped', 'rejected')),
  requested_by uuid not null references app_users(id),
  decided_by uuid references app_users(id),
  created_at timestamptz not null default now()
);
create table obligation_dues (
  id bigint generated always as identity primary key,
  obligation_id bigint not null references obligations(id),
  due_on date not null,
  amount numeric(14, 2) not null,
  status text not null default 'open' check (status in ('open', 'paid', 'skipped')),
  unique (obligation_id, due_on)
);

-- ── suppliers, purchases and payments ──
create table suppliers (
  id bigint generated always as identity primary key,
  name text not null,
  phone text,
  notes text,
  opening_balance numeric(14, 2) not null default 0,   -- what we owed them on the day the system started
  active boolean not null default true,
  created_by uuid not null references app_users(id),
  created_at timestamptz not null default now()
);
create table products (
  id bigint generated always as identity primary key,
  sku text unique,
  name text not null,
  kind text not null default 'part' check (kind in ('device', 'part', 'extra')),
  size text,
  unit text not null default 'قطعة',
  avg_cost numeric(14, 4) not null default 0,     -- weighted average purchase cost, never the sale price
  sale_price numeric(14, 2),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table kit_parts (                           -- what comes with each device
  device_id bigint not null references products(id),
  part_id bigint not null references products(id),
  qty numeric(12, 3) not null check (qty > 0),
  primary key (device_id, part_id)
);
create table purchase_invoices (
  id bigint generated always as identity primary key,
  supplier_id bigint not null references suppliers(id),
  number text,
  invoice_date date not null,
  total numeric(14, 2) not null check (total >= 0),
  paid_now boolean not null default false,         -- a cash purchase, paid at once from custody
  note text,
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);
create table purchase_lines (
  id bigint generated always as identity primary key,
  invoice_id bigint not null references purchase_invoices(id),
  product_id bigint not null references products(id),
  qty numeric(12, 3) not null check (qty > 0),
  unit_cost numeric(14, 4) not null check (unit_cost >= 0)
);
create table supplier_pay_requests (
  id bigint generated always as identity primary key,
  supplier_id bigint not null references suppliers(id),
  amount numeric(14, 2) not null check (amount > 0),          -- asked
  approved_amount numeric(14, 2),                               -- what the owner allowed
  note text,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'done', 'closed')),
  requested_by uuid not null references app_users(id),
  decided_by uuid references app_users(id),
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create table supplier_payments (
  id bigint generated always as identity primary key,
  supplier_id bigint not null references suppliers(id),
  request_id bigint references supplier_pay_requests(id),
  invoice_id bigint references purchase_invoices(id),
  amount numeric(14, 2) not null check (amount > 0),
  account_id bigint references cash_accounts(id),                -- empty: Mana's manual settlement, no custody moved
  reference text,
  movement_id bigint references cash_movements(id),
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);

-- ── stock ──
create table installation_items (
  id bigint generated always as identity primary key,
  installation_id bigint not null references installations(id),
  product_id bigint not null references products(id),
  qty numeric(12, 3) not null check (qty > 0)
);
create table stock_moves (
  id bigint generated always as identity primary key,
  product_id bigint not null references products(id),
  qty numeric(12, 3) not null,                     -- + in, − out
  unit_cost numeric(14, 4) not null default 0,
  kind text not null check (kind in ('opening', 'purchase', 'install', 'return', 'adjust')),
  ref_type text, ref_id bigint,
  note text,
  by_user uuid references app_users(id),
  at timestamptz not null default now()
);
create index on stock_moves (product_id);

-- ── the weekly closing (Friday to Thursday) ──
create table weeks (
  id bigint generated always as identity primary key,
  starts_on date not null unique,                  -- a Friday
  ends_on date not null,
  status text not null default 'open' check (status in ('open', 'closed')),
  snapshot jsonb,
  distributable numeric(14, 2),
  note text,
  closed_by uuid references app_users(id),
  closed_at timestamptz
);
create table week_counts (
  id bigint generated always as identity primary key,
  week_id bigint not null references weeks(id),
  account_id bigint not null references cash_accounts(id),
  book numeric(14, 2) not null,
  actual numeric(14, 2) not null,
  status text not null default 'counted' check (status in ('counted', 'charged', 'surplus_kept')),
  by_user uuid not null references app_users(id),
  at timestamptz not null default now(),
  unique (week_id, account_id)
);

-- ── sales team ──
create table sales_profiles (
  user_id uuid primary key references app_users(id),
  base_salary numeric(14, 2) not null default 0
);
create table sales_targets (
  user_id uuid not null references app_users(id),
  month date not null,                             -- first day of the month
  target numeric(14, 2) not null check (target >= 0),
  primary key (user_id, month)
);
create table attendance (
  id bigint generated always as identity primary key,
  user_id uuid not null references app_users(id),
  day date not null,
  status text not null default 'work' check (status in ('work', 'off')),
  check_in timestamptz, check_out timestamptz,
  late_minutes int not null default 0,
  break_start timestamptz,                         -- a break in progress
  break_minutes int not null default 0,
  note text,
  unique (user_id, day)
);
create table sales_daily (
  user_id uuid not null references app_users(id),
  day date not null,
  chats_start int, chats_end int,
  quotes_start int, quotes_end int,
  calls int, visits int, followups int, pending int, lost int,
  note text,
  updated_by uuid references app_users(id),
  updated_at timestamptz not null default now(),
  primary key (user_id, day)
);
create table sales_adjustments (                   -- deductions or advances on a month's pay, entered by Mohamed or the owner
  id bigint generated always as identity primary key,
  user_id uuid not null references app_users(id),
  month date not null,
  kind text not null check (kind in ('deduction', 'advance', 'bonus')),
  amount numeric(14, 2) not null check (amount > 0),
  note text,
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);

-- ── technicians ──
create table technicians (
  id bigint generated always as identity primary key,
  name text not null,
  phone text,
  daily_wage numeric(14, 2) not null check (daily_wage >= 0),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table tech_week_wages (                     -- the daily wage fixed for that week, so old weeks never change
  tech_id bigint not null references technicians(id),
  week_start date not null,
  daily_wage numeric(14, 2) not null,
  primary key (tech_id, week_start)
);
create table tech_days (
  tech_id bigint not null references technicians(id),
  day date not null,
  status text check (status in ('present', 'absent', 'unpaid')),
  overtime numeric(3, 1) not null default 0 check (overtime in (0, 0.5, 1, 2)),
  deduction numeric(3, 1) not null default 0 check (deduction in (0, 0.5, 1, 2)),
  note text,
  updated_by uuid references app_users(id),
  updated_at timestamptz not null default now(),
  primary key (tech_id, day)
);
create table tech_money (                          -- advances on any day and weekly pay, both real money out of custody
  id bigint generated always as identity primary key,
  tech_id bigint not null references technicians(id),
  week_start date not null,
  kind text not null check (kind in ('advance', 'pay')),
  amount numeric(14, 2) not null check (amount > 0),
  expense_id bigint references expenses(id),
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);

-- ── quotes made inside the app (the quick quote and the 3D quote) ──
create table quotes (
  id bigint generated always as identity primary key,
  code text generated always as ('Q-' || lpad(id::text, 4, '0')) stored,
  kind text not null check (kind in ('simple', '3d')),
  sales_id uuid not null references app_users(id),
  customer_name text,
  customer_phone text,
  total numeric(14, 2) not null default 0,
  items jsonb not null default '[]',
  sig text,                                        -- the same quote sent twice is recorded once
  installation_id bigint references installations(id),
  created_at timestamptz not null default now()
);
create index on quotes (sales_id, created_at);

-- «هل تم استلام ديبوزيت؟» on the job form: what the salesperson says the customer paid, until Mohamed or Ibrahim records it in his custody.
alter table installations add column deposit_claim numeric(14, 2);

-- Lateness: 11 means 11. Each case past the grace minutes is recorded with what it costs, and needs a 1-to-1 meeting with what was agreed.
alter table attendance add column early_minutes int not null default 0;
create table late_cases (
  id bigint generated always as identity primary key,
  user_id uuid not null references app_users(id),
  day date not null,
  minutes int not null,
  level text not null check (level in ('minor', 'major')),   -- minor: past the grace; major: half an hour or more
  nth int not null,                                          -- which lateness this is in the month
  level_nth int not null,                                    -- which of its kind
  warning boolean not null,                                  -- a warning only, no day taken
  day_fraction numeric(4, 2) not null default 0,             -- 0.25 / 0.5 of a day's pay
  commission_pct numeric(5, 2) not null default 0,           -- 5 / 10 / 50 % of the month's commission, on top
  investigation boolean not null default false,
  meeting_notes text, meeting_by uuid references app_users(id), meeting_at timestamptz,
  waived boolean not null default false, waived_by uuid references app_users(id), waive_reason text,
  created_at timestamptz not null default now(),
  unique (user_id, day)
);

-- Money that comes in without an installation (maintenance, an outside payment, anything else).
create table other_income (
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('maintenance', 'outside', 'other')),
  amount numeric(14, 2) not null check (amount > 0),
  source text not null,                     -- from whom / what for
  note text,
  account_id bigint not null references cash_accounts(id),
  movement_id bigint references cash_movements(id),
  received_on date not null,
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);

-- Openings for a system that started in the middle of a month and a week:
-- what a salesperson had already achieved, closed and been paid this month, and what was owed to a technician before.
alter table sales_targets alter column target set default 0;
alter table sales_targets add column opening_achieved numeric(14, 2) not null default 0,
  add column opening_deals int not null default 0, add column opening_paid numeric(14, 2) not null default 0;
alter table technicians add column opening_balance numeric(14, 2) not null default 0;   -- + we owed him before the system, − he owed us

-- The company's month before the system: totals up to the day before it started, shown with the dashboard figures
-- (never inside a weekly closing, which only counts what the system itself recorded).
create table company_openings (
  id bigint generated always as identity primary key,
  until_on date not null,                    -- the last day these totals cover
  sales numeric(14, 2) not null default 0 check (sales >= 0),
  jobs int not null default 0 check (jobs >= 0),
  profit numeric(14, 2),                     -- before expenses; empty when not known
  expenses numeric(14, 2) not null default 0 check (expenses >= 0),
  note text,
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);

-- ───────────── customers, calls and follow-ups (the logic is in 27_crm.sql) ─────────────
alter table quotes add column customer_id bigint, add column call_due timestamptz, add column called_at timestamptz, add column call_flagged boolean not null default false;

create table customers (
  id bigint generated always as identity primary key,
  sales_id uuid not null references app_users(id),
  name text,
  phone text not null,
  status text not null default 'new' check (status in ('new', 'thinking', 'agreed', 'not_interested', 'no_answer', 'out_of_area', 'cancelled')),
  next_at timestamptz,                 -- the next call; empty when nothing is planned
  next_kind text check (next_kind in ('auto', 'asked')),   -- the system's plan, or a time the customer asked for
  next_reminded boolean not null default false,
  next_flagged boolean not null default false,
  no_answer int not null default 0,    -- unanswered calls in a row
  thinking int not null default 0,     -- "still thinking" answers in a row
  close_note text,
  last_call_at timestamptz,
  created_at timestamptz not null default now(),
  unique (sales_id, phone)
);
alter table quotes add constraint quotes_customer_fk foreign key (customer_id) references customers(id);
-- a new quote for a customer the salesperson is already talking to: a revision, so no new first call
alter table quotes add column revision boolean not null default false;
create index on quotes (customer_id);
create index on customers (sales_id, next_at);

create table calls (
  id bigint generated always as identity primary key,
  customer_id bigint not null references customers(id),
  sales_id uuid not null references app_users(id),    -- who dialled
  started_at timestamptz not null,
  seconds int not null default 0,
  seconds_guess boolean not null default false,        -- away too long to measure, so the salesperson said how long
  outcome text not null check (outcome in ('answered', 'no_answer', 'busy', 'off')),
  result text check (result in ('thinking', 'agreed', 'not_interested', 'out_of_area')),
  note text,
  kind text not null check (kind in ('first', 'followup', 'extra')),
  due_at timestamptz,                                  -- the deadline this call answered
  late boolean not null default false,
  next_at timestamptz,
  next_kind text,
  at timestamptz not null default now()
);
create index on calls (sales_id, started_at);
create index on calls (customer_id, started_at);

create table crm_misses (
  id bigint generated always as identity primary key,
  sales_id uuid not null references app_users(id),
  customer_id bigint not null references customers(id),
  quote_id bigint references quotes(id),
  kind text not null check (kind in ('first_call', 'followup')),
  due_at timestamptz not null,
  void boolean not null default false,                 -- he had already dialled; the call was saved after the check ran
  at timestamptz not null default now(),
  -- Mana or Mohamed dealt with it without a call: 'upcoming' (made a coming call again) or 'cancelled' (taken off the calls)
  cleared_by uuid references app_users(id),
  cleared_at timestamptz,
  cleared_how text check (cleared_how in ('upcoming', 'cancelled'))
);
create index on crm_misses (sales_id, at);

create table crm_blocks (user_id uuid primary key references app_users(id), since timestamptz not null);

create table quote_exceptions (
  id bigint generated always as identity primary key,
  sales_id uuid not null references app_users(id),
  reason text not null,
  open_quotes int not null,
  owner_ok boolean, manager_ok boolean,
  owner_by uuid references app_users(id), manager_by uuid references app_users(id),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  until timestamptz,
  at timestamptz not null default now()
);


-- ───────────── phone notifications and Mana's messages (the logic is in 28_push.sql) ─────────────
create table push_subscriptions (
  id bigint generated always as identity primary key,
  user_id uuid not null references app_users(id),
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  device text,
  created_at timestamptz not null default now(),
  last_ok timestamptz
);
create index on push_subscriptions (user_id);
create table announcements (
  id bigint generated always as identity primary key,
  by_user uuid not null references app_users(id),
  title text not null,
  body text not null,
  recipients uuid[] not null,
  at timestamptz not null default now()
);
alter table customers add column priority text not null default 'normal' check (priority in ('hot', 'warm', 'normal'));

-- ───────────── removing a lateness or a deduction (Mohamed asks, Mana decides; logic in 29_admin.sql) ─────────────
alter table sales_adjustments add column cancelled boolean not null default false, add column cancelled_by uuid references app_users(id), add column cancel_reason text;
create table remove_requests (
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('late', 'deduction')),
  ref_id bigint not null,
  sales_id uuid not null references app_users(id),
  reason text not null,
  by_user uuid not null references app_users(id),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  decided_by uuid references app_users(id),
  decided_at timestamptz,
  at timestamptz not null default now()
);

-- ───────────── stock groups, accessories, low-stock alerts, counts (logic in 29_stock.sql) ─────────────
create table product_groups (
  id bigint generated always as identity primary key,
  name text not null unique,
  sort int not null default 0,
  consumable boolean not null default false,   -- counted by money: never taken by installations; what is used comes off at the weekly closing
  active boolean not null default true,
  created_at timestamptz not null default now()
);
insert into product_groups (name, sort, consumable) values ('مساليب', 1, false), ('شطرات خارجية', 2, false), ('جريلات داخلية مدورة', 3, false),
  ('جريلات داخلية مربعة', 4, false), ('أجهزة بلاستيك', 5, false), ('أجهزة معدن', 6, false), ('أجهزة ديكوري', 7, false), ('إكسسوارات', 8, true);
alter table products add column group_id bigint references product_groups(id), add column min_qty numeric(12, 3), add column low_alerted boolean not null default false;
alter table stock_moves drop constraint stock_moves_kind_check;
alter table stock_moves add constraint stock_moves_kind_check check (kind in ('opening', 'purchase', 'install', 'return', 'adjust', 'consumed', 'count'));
create table stock_counts (
  id bigint generated always as identity primary key,
  group_id bigint references product_groups(id),
  lines jsonb not null,          -- [{product_id, name, book, counted, diff, value}]
  diff_value numeric(14, 2) not null default 0,
  by_user uuid not null references app_users(id),
  at timestamptz not null default now()
);


-- ===== 20_logic.sql =====
-- Seven Air operating system: every rule lives here, on the server.
-- The app only calls these functions. Each one checks who is asking before it reads or changes anything.

-- ───────────── who is asking ─────────────
create or replace function me() returns app_users language plpgsql stable security definer set search_path = public as $$
declare u app_users;
begin
  select * into u from app_users where id = auth.uid() and active;
  if not found then raise exception 'not_signed_in' using errcode = '42501'; end if;
  return u;
end $$;

-- What each person may do. Kept in one place so the rules read like the agreement.
create or replace function can(u app_users, what text) returns boolean language sql immutable as $$
  -- coalesce: someone with no partner key (the sales team) must get a clear "no", never an unknown that slips through
  select coalesce(case what
    when 'manage' then u.role in ('owner', 'partner')
    when 'see_money' then u.role in ('owner', 'partner')
    when 'collect' then u.partner_key in ('mohamed', 'ibrahim')
    when 'location_ok' then u.partner_key in ('mohamed', 'ibrahim') or u.role = 'owner'
    when 'distribute' then u.partner_key = 'ibrahim' or u.role = 'owner'
    when 'discount' then u.partner_key = 'mohamed' or u.role = 'owner'
    when 'activate' then u.partner_key = 'mohamed' or u.role = 'owner'                 -- changing the customer on a job
    when 'warranty_on' then u.partner_key in ('mohamed', 'ibrahim') or u.role = 'owner'   -- the warranty: turn it on, send the message, outside certificates
    when 'owner' then u.role = 'owner'
    when 'sell' then u.role in ('owner', 'partner', 'sales')
    when 'partner' then u.role in ('owner', 'partner') and u.partner_key is not null   -- votes on the reserve
    when 'sales_manager' then u.partner_key = 'mohamed' or u.role = 'owner'            -- attendance, targets, sales pay
    when 'techs' then u.partner_key = 'ibrahim' or u.role = 'owner'                    -- the technicians' sheet
    when 'stock' then u.partner_key = 'youssef' or u.role = 'owner'                    -- products, stock, purchase invoices
    when 'is_sales' then u.role = 'sales'
    else false end, false)
$$;

create or replace function must(what text) returns app_users language plpgsql stable security definer set search_path = public as $$
declare u app_users := me();
begin
  if not can(u, what) then raise exception 'not_allowed:%', what using errcode = '42501'; end if;
  return u;
end $$;

create or replace function cairo_today() returns date language sql stable as $$ select (now() at time zone 'Africa/Cairo')::date $$;

create or replace function mgmt_ids() returns uuid[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(id), '{}') from app_users where active and role in ('owner', 'partner')
$$;
create or replace function key_ids(keys text[]) returns uuid[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(id), '{}') from app_users where active and (partner_key = any(keys) or (role = 'owner' and 'owner' = any(keys)))
$$;

create or replace function notify(who uuid[], p_kind text, p_title text, p_body text, p_ref_type text, p_ref_id bigint) returns void
language sql security definer set search_path = public as $$
  insert into notifications (user_id, kind, title, body, ref_type, ref_id)
  select distinct u, p_kind, p_title, p_body, p_ref_type, p_ref_id from unnest(who) u
  where exists (select 1 from app_users a where a.id = u and a.active)
$$;

create or replace function log_event(p_inst bigint, p_kind text, p_data jsonb default '{}') returns void
language sql security definer set search_path = public as $$
  insert into installation_events (installation_id, kind, data, by_user) values (p_inst, p_kind, coalesce(p_data, '{}'), auth.uid())
$$;

create or replace function money_txt(n numeric) returns text language sql immutable as $$
  select to_char(n, 'FM999,999,999,990') || case when n <> trunc(n) then to_char(n - trunc(n), 'FM.00') else '' end
$$;

-- ───────────── money of one installation ─────────────
create or replace function inst_money(p_id bigint) returns jsonb language sql stable security definer set search_path = public as $$
  with i as (select * from installations where id = p_id),
  d as (select coalesce(sum(amount) filter (where status = 'approved'), 0) ok, coalesce(sum(amount) filter (where status = 'pending'), 0) pend from discounts where installation_id = p_id),
  c as (select coalesce(sum(case when kind = 'refund' then -amount else amount end), 0) paid,
               coalesce(sum(amount) filter (where kind = 'deposit'), 0) dep from collections where installation_id = p_id)
  select jsonb_build_object('total', i.total_price, 'discount', d.ok, 'discount_pending', d.pend,
    'due', i.total_price - d.ok, 'paid', c.paid, 'deposit', c.dep, 'remaining', greatest(i.total_price - d.ok - c.paid, 0),
    'state', case when i.collected_at is not null then 'full' when c.paid <= 0 then 'none' when c.dep = c.paid then 'deposit' else 'partial' end)
  from i, d, c
$$;

create or replace function inst_missing_raw(i installations) returns text[] language sql immutable as $$
  select array_remove(array[
    case when coalesce(i.location_url, '') = '' and i.location_ok_at is null then 'location' end,
    case when coalesce(i.address, '') = '' then 'address' end,
    case when not i.quote_sent then 'quote' end,
    case when not i.extras_informed then 'extras' end
  ], null)
$$;
-- Management can accept a job as it is: whatever is missing stops counting, and stays visible as a note.
create or replace function inst_missing(i installations) returns text[] language sql immutable as $$
  select case when i.missing_ok_at is not null then '{}'::text[] else inst_missing_raw(i) end
$$;

-- ───────────── signing in ─────────────
create or replace function app_me() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := me();
begin
  return jsonb_build_object('id', u.id, 'name', u.name, 'role', u.role, 'partner_key', u.partner_key,
    'can', (select jsonb_object_agg(w, can(u, w)) from unnest(array['manage', 'see_money', 'collect', 'location_ok', 'distribute', 'discount', 'activate', 'warranty_on', 'owner', 'sell', 'partner', 'sales_manager', 'techs', 'stock', 'is_sales']) w),
    'unread', (select count(*) from notifications where user_id = u.id and read_at is null));
end $$;

-- ───────────── installations ─────────────
create or replace function inst_row(i installations, u app_users) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare w warranties; m jsonb := inst_money(i.id);
begin
  select * into w from warranties where installation_id = i.id;
  return jsonb_build_object('id', i.id, 'code', i.code, 'date', i.scheduled_date, 'time', i.time_text,
    'customer', i.customer_name, 'phone', i.customer_phone, 'address', i.address, 'location_url', i.location_url,
    'region', i.region, 'status', i.status, 'team', i.team_text, 'team_id', i.team_id, 'total', i.total_price, 'devices', i.devices_count,
    'sales', (select name from app_users where id = i.sales_id), 'sales_id', i.sales_id,
    'missing', to_jsonb(inst_missing(i)), 'missing_ok', i.missing_ok_at is not null, 'off_system', i.off_system, 'missing_raw', to_jsonb(inst_missing_raw(i)), 'money', m, 'collected', i.collected_at is not null,
    'deposit_claim', case when coalesce(i.deposit_claim, 0) > (m->>'deposit')::numeric and i.status <> 'cancelled' then i.deposit_claim - (m->>'deposit')::numeric end,
    'warranty', case when w.id is null then null else jsonb_build_object('status', w.status, 'ends_on', w.ends_on, 'exception', w.owner_exception, 'msg_sent', w.msg_sent_at is not null) end,
    -- management sees whether the invoice went out; jobs collected before invoices existed (17 Dec 2026) are left alone
    'invoice', case when can(u, 'manage') and i.collected_at is not null and not i.off_system then
      coalesce((select jsonb_build_object('number', v.number, 'sent', v.sent_at is not null) from invoices v where v.installation_id = i.id),
        case when i.collected_at >= timestamptz '2026-12-17 00:00:00+02' then jsonb_build_object('number', null, 'sent', false) end) end,
    'engineer', (select jsonb_build_object('id', e.id, 'name', e.name, 'points', i.engineer_points) from engineers e where e.id = i.engineer_id),
    'discounted', exists (select 1 from discounts d where d.installation_id = i.id and d.status = 'approved'), 'collected_before', i.collected_before,
    'tickets', (select jsonb_build_object('open', count(*) filter (where t.status <> 'solved'), 'all', count(*)) from service_tickets t where t.installation_id = i.id));
end $$;

create or replace function installations_list(p_from date default null, p_to date default null, p_view text default 'all') returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare u app_users := me();
begin
  return coalesce((select jsonb_agg(inst_row(i, u) order by i.scheduled_date, i.id)
    from installations i
    where (can(u, 'manage') or i.sales_id is not distinct from u.id)
      and (p_from is null or i.scheduled_date >= p_from) and (p_to is null or i.scheduled_date <= p_to)
      and case p_view
        when 'open' then i.status not in ('cancelled', 'installed') and i.collected_at is null
        when 'installed' then i.status = 'installed'
        when 'missing' then cardinality(inst_missing(i)) > 0 and i.status not in ('cancelled', 'installed') and i.collected_at is null
        when 'to_collect' then i.status = 'installed' and i.collected_at is null
        when 'to_activate' then i.collected_at is not null and not exists (select 1 from warranties w where w.installation_id = i.id)
        else true end), '[]');
end $$;

create or replace function installation_get(p_id bigint) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := me(); i installations; r jsonb; money_ok boolean;
begin
  select * into i from installations where id = p_id;
  if not found or not (can(u, 'manage') or i.sales_id is not distinct from u.id) then raise exception 'not_found'; end if;
  money_ok := can(u, 'see_money');
  r := inst_row(i, u) || jsonb_build_object(
    'details', i.details, 'transport', i.transport_amount, 'extras_informed', i.extras_informed, 'quote_sent', i.quote_sent,
    'finished_home', i.finished_home, 'quote_ref', i.quote_ref, 'sales_notes', i.sales_notes, 'created_at', i.created_at,
    'location_ok_by', (select name from app_users where id = i.location_ok_by),
    'missing_ok_by', (select name from app_users where id = i.missing_ok_by),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('kind', e.kind, 'data', e.data, 'by', a.name, 'at', e.at) order by e.at), '[]')
               from installation_events e left join app_users a on a.id = e.by_user where e.installation_id = i.id),
    'comments', (select coalesce(jsonb_agg(jsonb_build_object('body', c.body, 'by', a.name, 'at', c.at) order by c.at), '[]')
               from installation_comments c join app_users a on a.id = c.by_user where c.installation_id = i.id),
    'discounts', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'amount', d.amount, 'reason', d.reason, 'status', d.status,
               'by', a.name, 'decided_by', b.name, 'at', d.requested_at) order by d.id), '[]')
               from discounts d join app_users a on a.id = d.requested_by left join app_users b on b.id = d.decided_by where d.installation_id = i.id),
    'items', (select coalesce(jsonb_agg(jsonb_build_object('product_id', x.product_id, 'name', p.name, 'qty', x.qty, 'unit', p.unit, 'kind', p.kind) order by p.kind, p.name), '[]')
               from installation_items x join products p on p.id = x.product_id where x.installation_id = i.id),
    'stock_done', i.stock_done_at is not null,
    'profit', case when money_ok and i.collected_at is not null then jsonb_build_object('cost', i.cost_snapshot, 'transport', job_transport_cost(i),
               'profit', (inst_money(i.id)->>'paid')::numeric - coalesce(i.cost_snapshot, 0) - job_transport_cost(i)) end,
    -- the sales team sees that money arrived, never who holds it or how it came
    'collections', (select coalesce(jsonb_agg(case when money_ok then jsonb_build_object('kind', c.kind, 'amount', c.amount, 'at', c.at,
               'by', a.name, 'account', ca.label, 'account_id', c.account_id, 'reference', c.reference, 'id', c.id,
               'effective', (select move_effective(mv.id) from cash_movements mv where mv.ref_type = 'collection' and mv.ref_id = c.id))
               else jsonb_build_object('kind', c.kind, 'amount', c.amount, 'at', c.at) end order by c.at), '[]')
               from collections c join app_users a on a.id = c.by_user join cash_accounts ca on ca.id = c.account_id where c.installation_id = i.id));
  return r;
end $$;

create or replace function installation_save(p_id bigint, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sell'); i installations; new_id bigint; eng bigint; money jsonb; pend boolean := false;
begin
  if coalesce(trim(p->>'customer_name'), '') = '' or coalesce(trim(p->>'customer_phone'), '') = '' then raise exception 'customer_required'; end if;
  if (p->>'scheduled_date') is null then raise exception 'date_required'; end if;
  if coalesce((p->>'total_price')::numeric, -1) < 0 then raise exception 'price_required'; end if;
  if p->>'region' = 'outside' and coalesce((p->>'transport_amount')::numeric, 0) <= 0 then raise exception 'transport_required'; end if;
  eng := nullif(p->>'engineer_id', '')::bigint;
  if p_id is null then
    insert into installations (scheduled_date, time_text, sales_id, customer_name, customer_phone, address, location_url, details, devices_count,
      total_price, region, transport_amount, extras_informed, quote_sent, finished_home, quote_ref, sales_notes, engineer_id, engineer_points)
    values ((p->>'scheduled_date')::date, p->>'time_text',
      case when can(u, 'manage') and p ? 'sales_id' then (p->>'sales_id')::uuid else u.id end,
      trim(p->>'customer_name'), trim(p->>'customer_phone'), p->>'address', nullif(trim(p->>'location_url'), ''), p->>'details',
      coalesce((p->>'devices_count')::int, 1), (p->>'total_price')::numeric, coalesce(p->>'region', 'inside'),
      case when p->>'region' = 'outside' then coalesce((p->>'transport_amount')::numeric, 0) else 0 end,
      coalesce((p->>'extras_informed')::boolean, false), coalesce((p->>'quote_sent')::boolean, false),
      (p->>'finished_home')::boolean, p->>'quote_ref', p->>'sales_notes', eng, coalesce((p->>'engineer_points')::boolean, true))
    returning * into i;
    perform log_event(i.id, 'created');
    perform notify(mgmt_ids(), 'installation_new', 'تركيبة جديدة ' || i.code,
      u.name || '، ' || i.customer_name || '، ' || to_char(i.scheduled_date, 'DD/MM') || coalesce(' ' || i.time_text, ''), 'installation', i.id);
    if cardinality(inst_missing(i)) > 0 then
      perform notify(key_ids(array['owner', 'mohamed', 'ibrahim']), 'installation_missing', 'تركيبة ناقصة بيانات ' || i.code,
        'رفعها ' || u.name || '. الناقص: ' || array_to_string(inst_missing(i), '، '), 'installation', i.id);
    end if;
    if coalesce(nullif(p->>'deposit_claim', '')::numeric, 0) > 0 then
      update installations set deposit_claim = (p->>'deposit_claim')::numeric where id = i.id;
      -- someone who holds custody records it at once from the form; otherwise Mohamed and Ibrahim are asked who received it
      if not can(u, 'collect') then
        perform notify(key_ids(array['mohamed', 'ibrahim']), 'deposit_claim', 'عربون ' || money_txt((p->>'deposit_claim')::numeric) || ' جنيه على ' || i.code,
          u.name || ' بيقول العميل دفع عربون. اللي استلمه يسجله في عهدته.', 'installation', i.id);
      end if;
    end if;
    return jsonb_build_object('id', i.id, 'code', i.code);
  end if;
  select * into i from installations where id = p_id for update;
  if not found or not (can(u, 'manage') or (i.sales_id is not distinct from u.id and i.status in ('new', 'seen'))) then raise exception 'not_allowed:edit' using errcode = '42501'; end if;
  if i.collected_at is not null then raise exception 'locked_after_collection'; end if;
  -- a partner other than Mana: the rest saves now; the price, the devices and the items wait for Mana's yes
  if can(u, 'manage') and not can(u, 'owner') then
    money := jsonb_build_object('total_price', (p->>'total_price')::numeric, 'devices_count', coalesce((p->>'devices_count')::int, 1), 'details', p->>'details',
      'region', coalesce(p->>'region', 'inside'), 'transport_amount', case when p->>'region' = 'outside' then coalesce((p->>'transport_amount')::numeric, 0) else 0 end);
    if (money->>'total_price')::numeric is distinct from i.total_price or (money->>'devices_count')::int is distinct from i.devices_count
        or (money->>'details') is distinct from i.details or (money->>'transport_amount')::numeric is distinct from i.transport_amount then
      perform change_request('job_money', p_id, money);
      pend := true;
      p := p || jsonb_build_object('total_price', i.total_price, 'devices_count', i.devices_count, 'details', i.details, 'region', i.region, 'transport_amount', i.transport_amount);
    end if;
  end if;
  update installations set scheduled_date = (p->>'scheduled_date')::date, time_text = p->>'time_text', customer_name = trim(p->>'customer_name'),
    customer_phone = trim(p->>'customer_phone'), address = p->>'address', location_url = nullif(trim(p->>'location_url'), ''), details = p->>'details',
    devices_count = coalesce((p->>'devices_count')::int, 1), total_price = (p->>'total_price')::numeric, region = coalesce(p->>'region', 'inside'),
    transport_amount = case when p->>'region' = 'outside' then coalesce((p->>'transport_amount')::numeric, 0) else 0 end,
    extras_informed = coalesce((p->>'extras_informed')::boolean, false), quote_sent = coalesce((p->>'quote_sent')::boolean, false),
    finished_home = (p->>'finished_home')::boolean, quote_ref = p->>'quote_ref', sales_notes = p->>'sales_notes',
    engineer_id = case when can(u, 'manage') then eng else engineer_id end,
    engineer_points = case when can(u, 'manage') and p ? 'engineer_points' then coalesce((p->>'engineer_points')::boolean, true) else engineer_points end, updated_at = now()
  where id = p_id;
  perform log_event(p_id, 'edited', jsonb_build_object('before', to_jsonb(i) - 'code'));
  return jsonb_build_object('id', p_id, 'code', i.code, 'pending', pend);
end $$;

create or replace function installation_status(p_id bigint, p_status text, p_note text default null, p_date date default null, p_time text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := me(); i installations; t text;
begin
  select * into i from installations where id = p_id for update;
  if not found or not (can(u, 'manage') or i.sales_id is not distinct from u.id) then raise exception 'not_found'; end if;
  if i.status = 'cancelled' then raise exception 'already_cancelled'; end if;
  case p_status
    when 'seen' then perform must('distribute');
    when 'distributed' then perform must('distribute');
      if coalesce(trim(p_note), '') = '' then raise exception 'team_required'; end if;
    when 'installed' then perform must('manage');
    when 'postponed' then if p_date is null then raise exception 'date_required'; end if;
      if i.collected_at is not null then raise exception 'locked_after_collection'; end if;
    when 'cancelled' then if coalesce(trim(p_note), '') = '' then raise exception 'reason_required'; end if;
      if i.collected_at is not null then raise exception 'locked_after_collection'; end if;
    else raise exception 'bad_status';
  end case;
  -- a job is not handed to a team without a map link, unless Mohamed, Ibrahim or the owner accepted the address
  if p_status in ('distributed', 'installed') and 'location' = any(inst_missing(i)) then raise exception 'location_needed'; end if;
  update installations set status = case when p_status = 'postponed' then 'postponed' else p_status end,
    team_text = case when p_status = 'distributed' then trim(p_note) else team_text end,
    scheduled_date = coalesce(p_date, scheduled_date), time_text = case when p_status = 'postponed' then coalesce(p_time, time_text) else time_text end,
    updated_at = now() where id = p_id;
  perform log_event(p_id, p_status, jsonb_build_object('note', p_note, 'old_date', i.scheduled_date, 'new_date', p_date, 'old_time', i.time_text, 'new_time', p_time));
  -- what was installed leaves the stock the moment the job is marked installed; a cancelled job gives it back
  if p_status = 'installed' then perform stock_deduct(p_id); end if;
  if p_status = 'cancelled' and i.stock_done_at is not null then perform stock_return(p_id); end if;
  if p_status in ('postponed', 'cancelled') then
    t := case p_status when 'postponed' then 'تأجيل تركيبة ' else 'إلغاء تركيبة ' end || i.code;
    perform notify(mgmt_ids() || i.sales_id, 'installation_' || p_status, t, i.customer_name || coalesce('، ' || p_note, '') ||
      case when p_date is not null then '، الميعاد الجديد ' || to_char(p_date, 'DD/MM') else '' end, 'installation', p_id);
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- A detailed address can stand in for the map link, if Mohamed, Ibrahim or the owner accept it.
create or replace function installation_location_ok(p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('location_ok'); i installations;
begin
  select * into i from installations where id = p_id for update;
  if coalesce(trim(i.address), '') = '' then raise exception 'address_required'; end if;
  update installations set location_ok_by = u.id, location_ok_at = now() where id = p_id;
  perform log_event(p_id, 'location_ok');
  perform notify(mgmt_ids() || i.sales_id, 'location_ok', 'اعتماد العنوان بدون لوكيشن ' || i.code, u.name, 'installation', p_id);
  return jsonb_build_object('ok', true);
end $$;

-- «اعتمدها زي ما هي»: the job goes on without the missing pieces; the sales rep hears about it.
create or replace function installation_missing_ok(p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); i installations;
begin
  select * into i from installations where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  update installations set missing_ok_by = u.id, missing_ok_at = now() where id = p_id;
  perform log_event(p_id, 'missing_ok', jsonb_build_object('was', to_jsonb(inst_missing_raw(i))));
  perform notify(array_remove(array[i.sales_id], u.id), 'missing_ok', 'اتعتمدت زي ما هي ' || i.code, u.name, 'installation', p_id);
  return jsonb_build_object('ok', true);
end $$;

create or replace function installation_comment(p_id bigint, p_body text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me(); i installations;
begin
  select * into i from installations where id = p_id;
  if not found or not (can(u, 'manage') or i.sales_id is not distinct from u.id) then raise exception 'not_found'; end if;
  if coalesce(trim(p_body), '') = '' then raise exception 'empty'; end if;
  insert into installation_comments (installation_id, body, by_user) values (p_id, trim(p_body), u.id);
  return jsonb_build_object('ok', true);
end $$;

-- The message Ibrahim pastes in the «ترتيب التركيبات» group: what the team needs, nothing about costs or custody.
-- What goes to the technicians' WhatsApp group, in the order Mana wrote it. A line with nothing in it is left out.
create or replace function day_name_ar(d date) returns text language sql immutable as $$
  select (array['الحد', 'الاتنين', 'التلات', 'الأربع', 'الخميس', 'الجمعة', 'السبت'])[extract(dow from d)::int + 1]
$$;
create or replace function job_block(i installations) returns text language plpgsql stable security definer set search_path = public as $$
declare m jsonb := inst_money(i.id); det text := nullif(trim(coalesce(i.details, '')), ''); line text := '━━━━━━━━━━━━━━';
  team text := coalesce((select name from tech_teams where id = i.team_id), nullif(trim(coalesce(i.team_text, '')), ''));
begin
  return concat_ws(E'\n',
    '*التيم: ' || coalesce(team, 'لسه ما اتحددش') || '*',
    'رقم التركيبة: ' || i.code,
    line,
    'اسم العميل: ' || i.customer_name,
    'رقم التليفون: ' || i.customer_phone,
    'العنوان بالتفصيل: ' || coalesce(nullif(trim(coalesce(i.address, '')), ''), '—'),
    'اللوكيشن: ' || coalesce(nullif(trim(coalesce(i.location_url, '')), ''), '—'),
    line,
    '*التركيبة عبارة عن' || case i.devices_count when 0 then '' when 1 then ' (جهاز واحد)' when 2 then ' (جهازين)' else ' (' || i.devices_count || case when i.devices_count <= 10 then ' أجهزة)' else ' جهاز)' end end || ':*'
      || case when det is null then ' —' else E'\n' || det end,
    line,
    'الإجمالي: ' || money_txt((m->>'due')::numeric) || ' جنيه',
    case when coalesce(i.transport_amount, 0) > 0 then 'يشمل انتقالات: ' || money_txt(i.transport_amount) || ' جنيه' end,
    case when (m->>'paid')::numeric > 0 then 'مدفوع مقدم: ' || money_txt((m->>'paid')::numeric) || ' جنيه' end,
    case when (m->>'paid')::numeric > 0 then '*الباقي مع العميل: ' || money_txt((m->>'remaining')::numeric) || ' جنيه*' end,
    case when coalesce(i.team_text, '') <> '' and i.team_text <> coalesce(team, '') then 'ملاحظة التوزيع: ' || i.team_text end,
    case when coalesce(i.sales_notes, '') <> '' then 'ملاحظات: ' || i.sales_notes end);
end $$;
create or replace function installation_team_text(p_id bigint) returns text language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('manage'); i installations;
begin
  select * into i from installations where id = p_id;
  if i.id is null then raise exception 'not_found'; end if;
  return 'جدول يوم ' || day_name_ar(i.scheduled_date) || ' ' || to_char(i.scheduled_date, 'DD/MM') || coalesce(' — ' || nullif(trim(i.time_text), ''), '')
    || E'\n\n' || job_block(i) || E'\n\nSeven Air';
end $$;
-- The whole day in one message: every job that day that is not cancelled, in time order.
create or replace function installation_day_text(p_day date) returns text language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('manage'); r installations; n int := 0; out text := '';
begin
  for r in select r2.* from installations r2 where scheduled_date = p_day and status not in ('cancelled', 'postponed') and not r2.off_system
      order by (select case when h < 12 and r2.time_text ~ '(العصر|المغرب|بالليل|بليل)' then h + 12 else h end
                from (select substring(translate(coalesce(r2.time_text, ''), '٠١٢٣٤٥٦٧٨٩', '0123456789') from '\d+')::int h) z) nulls last, r2.id loop
    n := n + 1;
    out := out || E'\n\n\n' || '*' || n || ') ' || coalesce(nullif(trim(r.time_text), ''), 'من غير ميعاد') || '*' || E'\n' || job_block(r);
  end loop;
  if n = 0 then raise exception 'empty'; end if;
  return 'جدول يوم ' || day_name_ar(p_day) || ' ' || to_char(p_day, 'DD/MM') || ' — ' || case when n = 1 then 'تركيبة واحدة' when n = 2 then 'تركيبتين' when n <= 10 then n || ' تركيبات' else n || ' تركيبة' end
    || out || E'\n\nSeven Air';
end $$;

-- ───────────── money in ─────────────
-- Everything owed has arrived: the installation becomes a sale, and the engineer earns, once.
create or replace function loyalty_count(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare i installations; m jsonb := inst_money(p_id); cyc bigint; base numeric;
begin
  select * into i from installations where id = p_id;
  if i.engineer_id is null or i.collected_at is null or exists (select 1 from loyalty_entries where installation_id = p_id) then return; end if;
  select id into cyc from loyalty_cycles where engineer_id = i.engineer_id and closed_at is null;
  if cyc is null then insert into loyalty_cycles (engineer_id) values (i.engineer_id) returning id into cyc; end if;
  base := (m->>'paid')::numeric - case when coalesce((select (value->>'include_transport')::boolean from settings where key = 'loyalty'), false) then 0 else i.transport_amount end;
  insert into loyalty_entries (engineer_id, cycle_id, installation_id, base_amount, devices) values (i.engineer_id, cyc, p_id, greatest(base, 0), i.devices_count);
end $$;

create or replace function finalize_collection(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare i installations; m jsonb;
begin
  select * into i from installations where id = p_id for update;
  if i.collected_at is not null then return; end if;
  m := inst_money(p_id);
  if (m->>'remaining')::numeric > 0 or (m->>'discount_pending')::numeric > 0 then return; end if;
  update installations set collected_at = now() where id = p_id;
  perform log_event(p_id, 'collected', jsonb_build_object('paid', m->'paid'));
  perform notify(array[i.sales_id], 'target_up', 'تم استلام تحصيل ' || i.code, 'زاد تارجتك المحقق ' || money_txt((m->>'paid')::numeric) || ' جنيه', 'installation', p_id);
  perform loyalty_count(p_id);
  perform stock_deduct(p_id);     -- the products leave the stock once, now (25_finance_logic.sql)
end $$;

create or replace function collection_record(p_id bigint, p_kind text, p_amount numeric, p_account bigint, p_reference text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('collect'); i installations; m jsonb; a cash_accounts; k text; cid bigint;
begin
  select * into i from installations where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if i.status = 'cancelled' then raise exception 'cancelled'; end if;
  select * into a from cash_accounts where id = p_account and active and kind = 'operating';
  if not found or a.holder_id is distinct from u.id then raise exception 'not_your_account' using errcode = '42501'; end if;
  m := inst_money(p_id);
  if (m->>'remaining')::numeric <= 0 then raise exception 'nothing_remaining'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'amount_required'; end if;
  if p_amount > (m->>'remaining')::numeric then raise exception 'more_than_remaining'; end if;
  k := case p_kind when 'full' then 'final' when 'deposit' then 'deposit' when 'partial' then 'partial' else null end;
  if k is null then raise exception 'bad_kind'; end if;
  if k = 'final' and p_amount <> (m->>'remaining')::numeric then raise exception 'full_must_match_remaining'; end if;
  insert into collections (installation_id, kind, amount, account_id, reference, by_user) values (p_id, k, p_amount, p_account, p_reference, u.id) returning id into cid;
  insert into cash_movements (account_id, amount, kind, ref_type, ref_id, note, by_user) values (p_account, p_amount, 'collection', 'collection', cid, i.code, u.id);
  perform log_event(p_id, 'collection_' || k, jsonb_build_object('amount', p_amount));
  perform notify(mgmt_ids(), 'collection', u.name || ' استلم ' || money_txt(p_amount) || ' جنيه ' || a.label,
    i.code || '، ' || i.customer_name || case k when 'deposit' then '، عربون' when 'partial' then '، جزء' else '' end, 'installation', p_id);
  perform finalize_collection(p_id);
  return jsonb_build_object('ok', true, 'money', inst_money(p_id));
end $$;

create or replace function discount_request(p_id bigint, p_amount numeric, p_reason text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); i installations; m jsonb; did bigint; ok boolean;
begin
  select * into i from installations where id = p_id for update;
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  m := inst_money(p_id);
  if p_amount <= 0 or p_amount > (m->>'remaining')::numeric then raise exception 'bad_amount'; end if;
  ok := can(u, 'discount');
  insert into discounts (installation_id, amount, reason, status, requested_by, decided_by, decided_at)
  values (p_id, p_amount, trim(p_reason), case when ok then 'approved' else 'pending' end, u.id, case when ok then u.id end, case when ok then now() end)
  returning id into did;
  perform log_event(p_id, 'discount_' || case when ok then 'approved' else 'requested' end, jsonb_build_object('amount', p_amount, 'reason', p_reason));
  perform notify(mgmt_ids(), 'discount', case when ok then 'خصم إضافي ' else 'طلب خصم إضافي ' end || money_txt(p_amount) || ' جنيه، ' || i.code,
    u.name || ': ' || p_reason || '. السعر ' || money_txt((m->>'due')::numeric) || ' ← ' || money_txt((m->>'due')::numeric - p_amount), 'installation', p_id);
  if ok then perform finalize_collection(p_id); end if;
  return jsonb_build_object('ok', true, 'approved', ok);
end $$;

create or replace function discount_decide(p_discount bigint, p_approve boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('discount'); d discounts;
begin
  select * into d from discounts where id = p_discount for update;
  if d.status <> 'pending' then raise exception 'already_decided'; end if;
  update discounts set status = case when p_approve then 'approved' else 'rejected' end, decided_by = u.id, decided_at = now() where id = p_discount;
  perform log_event(d.installation_id, case when p_approve then 'discount_approved' else 'discount_rejected' end, jsonb_build_object('amount', d.amount));
  perform notify(mgmt_ids(), 'discount', case when p_approve then 'اتوافق على خصم ' else 'اترفض خصم ' end || money_txt(d.amount) || ' جنيه', u.name, 'installation', d.installation_id);
  if p_approve then perform finalize_collection(d.installation_id); end if;
  return jsonb_build_object('ok', true);
end $$;

-- Returning a deposit after a cancellation. The movement stays in the history; nothing is erased.
create or replace function refund_record(p_id bigint, p_amount numeric, p_account bigint, p_reason text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('collect'); i installations; a cash_accounts; m jsonb; cid bigint;
begin
  select * into i from installations where id = p_id for update;
  if i.collected_at is not null then raise exception 'locked_after_collection'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  select * into a from cash_accounts where id = p_account and active and kind = 'operating';
  if not found or a.holder_id is distinct from u.id then raise exception 'not_your_account' using errcode = '42501'; end if;
  m := inst_money(p_id);
  if p_amount <= 0 or p_amount > (m->>'paid')::numeric then raise exception 'bad_amount'; end if;
  insert into collections (installation_id, kind, amount, account_id, reference, by_user) values (p_id, 'refund', p_amount, p_account, p_reason, u.id) returning id into cid;
  insert into cash_movements (account_id, amount, kind, ref_type, ref_id, note, by_user) values (p_account, -p_amount, 'refund', 'collection', cid, i.code, u.id);
  perform log_event(p_id, 'refund', jsonb_build_object('amount', p_amount, 'reason', p_reason));
  perform notify(mgmt_ids(), 'refund', 'رد عربون ' || money_txt(p_amount) || ' جنيه، ' || i.code, u.name || ': ' || p_reason, 'installation', p_id);
  return jsonb_build_object('ok', true);
end $$;

-- Extras found after a job was fully collected (more duct, another reducer): the customer paid them at handover, to whoever
-- received. The price and what was paid grow together, so the job stays closed and the invoice comes out right.
-- Mana adds them at once; the other partners send them to him (change_request in 34_approvals.sql).
create or replace function collection_extra(p_id bigint, p_amount numeric, p_what text, p_account bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb;
begin
  r := change_request('collection_extra', p_id, jsonb_build_object('amount', p_amount, 'what', trim(coalesce(p_what, '')), 'account', p_account));
  return r || jsonb_build_object('money', inst_money(p_id));
end $$;

-- the extras themselves, once Mana has said yes (checked by change_check first)
create or replace function collection_extra_do(p_id bigint, p_amount numeric, p_what text, p_account bigint, p_by uuid) returns void language plpgsql security definer set search_path = public as $$
declare i installations; a cash_accounts; cid bigint; what text := trim(coalesce(p_what, ''));
begin
  select * into i from installations where id = p_id for update;
  select * into a from cash_accounts where id = p_account;
  update installations set total_price = total_price + p_amount where id = p_id;
  insert into collections (installation_id, kind, amount, account_id, reference, by_user) values (p_id, 'extra', p_amount, p_account, what, p_by) returning id into cid;
  insert into cash_movements (account_id, amount, kind, ref_type, ref_id, note, by_user) values (p_account, p_amount, 'collection', 'collection', cid, i.code, p_by);
  -- the engineer's points follow the new amount while his month is still open
  update loyalty_entries e set base_amount = e.base_amount + p_amount from loyalty_cycles c where e.installation_id = p_id and c.id = e.cycle_id and c.closed_at is null
    and (select engineer_points from installations where id = p_id);
  perform log_event(p_id, 'collection_extra', jsonb_build_object('amount', p_amount, 'what', what, 'account', a.label));
  perform notify(array_remove(mgmt_ids() || a.holder_id, (me()).id), 'collection', 'زيادات ' || money_txt(p_amount) || ' جنيه على ' || i.code,
    i.customer_name || '، ' || what || '، في ' || a.label, 'installation', p_id);
  perform notify(array[i.sales_id], 'target_up', 'زيادات على ' || i.code, 'زاد تارجتك المحقق ' || money_txt(p_amount) || ' جنيه', 'installation', p_id);
end $$;

-- ───────────── Seven Care ─────────────
create or replace function hash_code(p_salt text, p_code text) returns text language sql immutable as $$
  select encode(sha256(convert_to(p_salt || ':' || p_code, 'UTF8')), 'hex')
$$;
create or replace function new_code() returns text language sql volatile as $$ select lpad(floor(random() * 1000000)::int::text, 6, '0') $$;
create or replace function new_token() returns text language sql volatile as $$ select replace(gen_random_uuid()::text, '-', '') $$;
create or replace function norm_phone(p text) returns text language sql immutable as $$
  select regexp_replace(regexp_replace(translate(coalesce(p, ''), '٠١٢٣٤٥٦٧٨٩', '0123456789'), '\D', '', 'g'), '^(0020|20)(1\d{9})$', '0\2')
$$;

create or replace function warranty_activate(p_id bigint, p_phone text default null, p_exception boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('warranty_on'); i installations; ph text; c text; tk text; w warranties; years int;
begin
  select * into i from installations where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if exists (select 1 from warranties where installation_id = p_id) then raise exception 'already_active'; end if;
  if i.status <> 'installed' then raise exception 'not_installed'; end if;
  if i.collected_at is null then
    -- the exception (warranty before the collection is recorded): Mana or Mohamed
    if not (p_exception and can(u, 'activate')) then raise exception 'collection_first'; end if;
  end if;
  ph := norm_phone(coalesce(nullif(p_phone, ''), i.customer_phone));
  if length(ph) < 8 then raise exception 'phone_required'; end if;
  c := new_code(); tk := new_token();
  years := coalesce((select (value->>'years')::int from settings where key = 'warranty'), 3);
  insert into warranties (installation_id, phone, code_hash, token, starts_on, ends_on, owner_exception, activated_by)
  -- the warranty runs from the day of the installation, not the day it was activated
  values (p_id, ph, hash_code(tk, c), tk, i.scheduled_date, (i.scheduled_date + make_interval(years => years))::date, i.collected_at is null, u.id)
  returning * into w;
  perform log_event(p_id, 'warranty_activated', jsonb_build_object('exception', w.owner_exception));
  perform notify(mgmt_ids() || i.sales_id, 'warranty', 'اتفعل ضمان ' || i.code, i.customer_name || '، لحد ' || to_char(w.ends_on, 'DD/MM/YYYY'), 'installation', p_id);
  if w.owner_exception then
    perform notify(key_ids(array['owner', 'mohamed', 'ibrahim']), 'warranty_no_collection', 'ضمان مفعّل ولم يُسجل التحصيل ' || i.code,
      'سجّلوا التحصيلة خلال ساعة', 'installation', p_id);
  end if;
  return jsonb_build_object('ok', true, 'code', c, 'token', tk, 'phone', ph, 'starts_on', w.starts_on, 'ends_on', w.ends_on, 'years', years, 'customer', i.customer_name, 'installation', i.code);
end $$;

create or replace function warranty_new_code(p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('warranty_on'); w warranties; c text := new_code(); i installations;
begin
  select * into w from warranties where installation_id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  select * into i from installations where id = p_id;
  update warranties set code_hash = hash_code(w.token, c) where id = w.id;
  perform log_event(p_id, 'warranty_code_reissued');
  return jsonb_build_object('ok', true, 'code', c, 'token', w.token, 'phone', w.phone, 'starts_on', w.starts_on, 'ends_on', w.ends_on,
    'years', extract(year from age(w.ends_on, w.starts_on))::int, 'customer', i.customer_name, 'installation', i.code);
end $$;

-- Mana, Mohamed or Ibrahim: a warranty certificate for a job that never went through the system (an old customer, or money
-- collected outside). It makes a closed job marked off_system — no money, no sales or finance counts — and its warranty.
create or replace function warranty_create(p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('warranty_on'); d date := nullif(p->>'date', '')::date; ph text := norm_phone(p->>'phone');
  nm text := nullif(trim(coalesce(p->>'customer', '')), ''); addr text := nullif(trim(coalesce(p->>'address', '')), '');
  det text := nullif(trim(coalesce(p->>'details', '')), ''); n int := greatest(coalesce(nullif(p->>'devices', '')::int, 1), 1);
  i installations; w warranties; c text; tk text; years int;
begin
  if nm is null then raise exception 'name_required'; end if;
  if length(ph) < 8 then raise exception 'phone_required'; end if;
  if det is null then raise exception 'details_required'; end if;
  if d is null or d > cairo_today() or d < cairo_today() - interval '10 years' then raise exception 'bad_install_day'; end if;
  insert into installations (scheduled_date, sales_id, customer_name, customer_phone, address, details, devices_count, total_price, status,
      collected_at, missing_ok_by, missing_ok_at, off_system, sales_notes)
    values (d, u.id, nm, ph, addr, det, n, 0, 'installed', now(), u.id, now(), true, nullif(trim(coalesce(p->>'note', '')), ''))
    returning * into i;
  c := new_code(); tk := new_token();
  years := coalesce((select (value->>'years')::int from settings where key = 'warranty'), 3);
  insert into warranties (installation_id, phone, code_hash, token, starts_on, ends_on, owner_exception, activated_by)
    values (i.id, ph, hash_code(tk, c), tk, d, (d + make_interval(years => years))::date, false, u.id)
    returning * into w;
  perform log_event(i.id, 'off_system_created');
  perform log_event(i.id, 'warranty_activated', jsonb_build_object('off_system', true));
  perform notify(array_remove(mgmt_ids(), u.id), 'warranty', 'ضمان من بره السيستم ' || i.code, nm || ' — عمله ' || u.name, 'installation', i.id);
  return jsonb_build_object('ok', true, 'id', i.id, 'code', c, 'token', tk, 'phone', ph, 'starts_on', w.starts_on, 'ends_on', w.ends_on, 'years', years, 'customer', nm, 'installation', i.code);
end $$;

create or replace function warranty_suspend(p_id bigint, p_suspend boolean, p_reason text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner');
begin
  if p_suspend and coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  update warranties set status = case when p_suspend then 'suspended' else 'active' end, suspended_by = u.id, suspended_at = now(),
    suspend_reason = case when p_suspend then p_reason else suspend_reason end where installation_id = p_id;
  if not found then raise exception 'not_found'; end if;
  perform log_event(p_id, case when p_suspend then 'warranty_suspended' else 'warranty_resumed' end, jsonb_build_object('reason', p_reason));
  perform notify(mgmt_ids(), 'warranty', case when p_suspend then 'اتعلق ضمان ' else 'رجع ضمان ' end || (select code from installations where id = p_id), coalesce(p_reason, ''), 'installation', p_id);
  return jsonb_build_object('ok', true);
end $$;

-- The customer signs in with the phone the warranty was activated on and the code sent with it.
create or replace function care_login(p_phone text, p_code text) returns jsonb language plpgsql security definer set search_path = public as $$
declare ph text := norm_phone(p_phone); w warranties; fails int;
begin
  select count(*) into fails from care_attempts where phone = ph and not ok and at > now() - interval '15 minutes';
  if fails >= 5 then raise exception 'too_many_tries'; end if;
  select * into w from warranties where phone = ph and code_hash = hash_code(token, trim(coalesce(p_code, ''))) order by id desc limit 1;
  insert into care_attempts (phone, ok) values (ph, w.id is not null);
  if w.id is null then raise exception 'wrong_code'; end if;
  return jsonb_build_object('token', w.token);
end $$;

create or replace function care_view(p_token text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare w warranties;
begin
  select * into w from warranties where token = p_token;
  if not found then raise exception 'not_found'; end if;
  -- the link opens this one installation only, nobody else's
  return jsonb_build_object('phone', w.phone, 'items', (select jsonb_agg(jsonb_build_object(
      'code', i.code, 'customer', i.customer_name, 'address', i.address, 'location_url', i.location_url, 'details', i.details,
      'devices', i.devices_count, 'installed_on', i.scheduled_date, 'team', (select t.name from tech_teams t where t.id = i.team_id), 'sales', s.name,
      'status', x.status, 'starts_on', x.starts_on, 'ends_on', x.ends_on, 'years', extract(year from age(x.ends_on, x.starts_on))::int,
      'days_left', greatest(x.ends_on - cairo_today(), 0),
      'open_ticket', (select jsonb_build_object('code', t.code, 'status', t.status, 'at', t.created_at) from service_tickets t
                      where t.installation_id = i.id and t.status <> 'solved' order by t.id desc limit 1)) order by x.id desc)
    from warranties x join installations i on i.id = x.installation_id join app_users s on s.id = i.sales_id where x.id = w.id));
end $$;

create or replace function care_request(p_token text, p_code text, p_problem text) returns jsonb language plpgsql security definer set search_path = public as $$
declare w warranties; i installations; t service_tickets;
begin
  select * into w from warranties where token = p_token;
  if not found then raise exception 'not_found'; end if;
  select i2.* into i from installations i2 where i2.id = w.installation_id and i2.code = p_code;
  if not found then raise exception 'not_found'; end if;
  if not exists (select 1 from warranties where installation_id = i.id and status = 'active') then raise exception 'warranty_suspended'; end if;
  select * into t from service_tickets where installation_id = i.id and status <> 'solved' order by id desc limit 1;
  if t.id is null then
    insert into service_tickets (installation_id, problem, source) values (i.id, nullif(trim(p_problem), ''), 'portal') returning * into t;
    perform notify(mgmt_ids() || i.sales_id, 'ticket', 'طلب صيانة ' || t.code || '، ' || i.code,
      i.customer_name || coalesce(' — ' || (select name from tech_teams where id = i.team_id), '') || coalesce(': ' || nullif(trim(p_problem), ''), ''), 'ticket', t.id);
  elsif nullif(trim(p_problem), '') is not null and t.problem is distinct from trim(p_problem) then
    -- asked again while the first request is open: the new words join the same request
    update service_tickets set problem = concat_ws(E'\n', problem, trim(p_problem)) where id = t.id returning * into t;
  end if;
  return jsonb_build_object('ticket', t.code, 'installation', i.code, 'customer', i.customer_name, 'phone', i.customer_phone, 'address', i.address,
    'details', i.details, 'installed_on', i.scheduled_date, 'team', (select name from tech_teams where id = i.team_id), 'problem', t.problem);
end $$;

-- ───────────── after-sales ─────────────
create or replace function tickets_list(p_status text default 'open') returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := me();
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'code', t.code, 'status', t.status, 'problem', t.problem, 'at', t.created_at,
      'installation', i.code, 'installation_id', i.id, 'customer', i.customer_name, 'phone', i.customer_phone, 'sales', s.name, 'team', i.team_text,
      'seen_by', a.name, 'solved_at', t.solved_at, 'solution', t.solution) order by t.status = 'solved', t.created_at desc)
    from service_tickets t join installations i on i.id = t.installation_id join app_users s on s.id = i.sales_id left join app_users a on a.id = t.seen_by
    where (can(u, 'manage') or i.sales_id is not distinct from u.id) and (p_status = 'all' or (p_status = 'open' and t.status <> 'solved') or t.status = p_status)), '[]');
end $$;

create or replace function ticket_update(p_id bigint, p_status text, p_note text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me(); t service_tickets; i installations;
begin
  select * into t from service_tickets where id = p_id for update;
  select * into i from installations where id = t.installation_id;
  if not (can(u, 'manage') or i.sales_id is not distinct from u.id) then raise exception 'not_found'; end if;
  if p_status = 'solved' then
    if not can(u, 'manage') then raise exception 'not_allowed:solve' using errcode = '42501'; end if;
    if coalesce(trim(p_note), '') = '' then raise exception 'solution_required'; end if;
    update service_tickets set status = 'solved', solved_by = u.id, solved_at = now(), solution = trim(p_note) where id = p_id;
    perform notify(mgmt_ids() || i.sales_id, 'ticket_solved', 'اتحل طلب الصيانة ' || t.code, u.name || ': ' || p_note, 'ticket', p_id);
  elsif p_status = 'following' then
    update service_tickets set status = 'following', seen_by = coalesce(seen_by, u.id), seen_at = coalesce(seen_at, now()) where id = p_id;
  end if;
  if coalesce(trim(p_note), '') <> '' and p_status <> 'solved' then insert into ticket_notes (ticket_id, body, by_user) values (p_id, trim(p_note), u.id); end if;
  return jsonb_build_object('ok', true);
end $$;

-- Run once a day (pg_cron on the server): every request still open reminds the people following it.
create or replace function remind_open_tickets() returns int language plpgsql security definer set search_path = public as $$
declare n int := 0; r record;
begin
  for r in select t.*, i.sales_id, i.code icode from service_tickets t join installations i on i.id = t.installation_id where t.status <> 'solved' loop
    perform notify(mgmt_ids() || r.sales_id, 'ticket_reminder', 'لسه مفتوح: طلب صيانة ' || r.code, r.icode, 'ticket', r.id); n := n + 1;
  end loop;
  return n;
end $$;

-- ───────────── Seven Partners ─────────────
-- The rate is the best of the member's level and the stage the cycle reached. It applies to the whole cycle,
-- so reaching a higher stage lifts every unpaid job in it, not only the new one.
create or replace function loyalty_state(p_engineer bigint) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare e engineers; s jsonb; cyc loyalty_cycles; base numeric := 0; dev int := 0; tier_rate numeric; st jsonb; rate numeric; nxt jsonb;
  pv numeric; pts numeric; pend payout_requests; lifetime jsonb;
begin
  select * into e from engineers where id = p_engineer;
  s := coalesce((select value from settings where key = 'loyalty'), '{}');
  select * into cyc from loyalty_cycles where engineer_id = p_engineer and closed_at is null;
  if cyc.id is not null then select coalesce(sum(base_amount), 0), coalesce(sum(devices), 0) into base, dev from loyalty_entries where cycle_id = cyc.id; end if;
  tier_rate := coalesce((s->'tiers'->e.tier->>'start_rate')::numeric, 0);
  select x into st from jsonb_array_elements(coalesce(s->'stages', '[]')) x where (x->>'min_devices')::int <= dev order by (x->>'min_devices')::int desc limit 1;
  rate := greatest(tier_rate, coalesce((st->>'rate')::numeric, 0));
  -- the next stage worth showing is the next one that actually raises this member's rate
  select x into nxt from jsonb_array_elements(coalesce(s->'stages', '[]')) x
    where (x->>'min_devices')::int > dev and (x->>'rate')::numeric > rate order by (x->>'min_devices')::int limit 1;
  pv := coalesce((s->>'point_value_egp')::numeric, 1);
  pts := round(base * rate, 2);
  select * into pend from payout_requests where engineer_id = p_engineer and status in ('requested', 'confirmed') order by id desc limit 1;
  select jsonb_build_object('jobs', count(*), 'devices', coalesce(sum(devices), 0), 'paid', (select coalesce(sum(amount), 0) from payout_requests where engineer_id = p_engineer and status = 'paid'))
    into lifetime from loyalty_entries where engineer_id = p_engineer;
  return jsonb_build_object('cycle_id', cyc.id, 'base', base, 'devices', dev, 'rate', rate, 'points', pts, 'value', round(pts * pv, 2),
    'point_value', pv, 'tier', e.tier, 'tier_label', coalesce(s->'tiers'->e.tier->>'label', e.tier), 'demo', coalesce((s->>'demo')::boolean, false),
    'next', case when nxt is null then null else jsonb_build_object('min_devices', (nxt->>'min_devices')::int, 'rate', greatest(tier_rate, (nxt->>'rate')::numeric),
      'devices_left', (nxt->>'min_devices')::int - dev, 'points', round(base * greatest(tier_rate, (nxt->>'rate')::numeric), 2),
      'value', round(round(base * greatest(tier_rate, (nxt->>'rate')::numeric), 2) * pv, 2)) end,
    'pending_payout', case when pend.id is null then null else jsonb_build_object('id', pend.id, 'status', pend.status, 'at', pend.requested_at) end,
    'lifetime', lifetime);
end $$;

create or replace function engineer_view(e engineers, p_full boolean) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', e.id, 'name', e.name, 'phone', e.phone, 'company', e.company, 'tier', e.tier, 'notes', case when p_full then e.notes end,
    'member_no', 'SP-' || lpad(e.id::text, 4, '0'), 'joined_at', e.joined_at, 'has_pin', e.pin_hash is not null,
    'state', loyalty_state(e.id),
    'projects', (select coalesce(jsonb_agg(jsonb_build_object('id', case when p_full then i.id end, 'code', i.code, 'customer', i.customer_name, 'date', i.scheduled_date, 'devices', i.devices_count,
        'status', i.status, 'collected', i.collected_at is not null, 'counted', le.id is not null,
        'warranty', (select jsonb_build_object('status', w.status, 'ends_on', w.ends_on) from warranties w where w.installation_id = i.id)) order by i.scheduled_date desc), '[]')
      from installations i left join loyalty_entries le on le.installation_id = i.id where i.engineer_id = e.id and i.status <> 'cancelled'),
    'payouts', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'status', p.status, 'points', p.points, 'amount', p.amount, 'source', p.source,
        'requested_at', p.requested_at, 'paid_at', p.paid_at) order by p.id desc), '[]') from payout_requests p where p.engineer_id = e.id))
$$;

create or replace function engineers_list(p_q text default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sell'); q text := norm_phone(p_q);
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'phone', e.phone, 'company', e.company, 'tier', e.tier,
      'member_no', 'SP-' || lpad(e.id::text, 4, '0'),
      'projects', (select count(*) from installations i where i.engineer_id = e.id and i.status <> 'cancelled'),
      'value', case when can(u, 'manage') then (loyalty_state(e.id)->>'value')::numeric end) order by e.name)
    from engineers e where e.active and (coalesce(p_q, '') = '' or e.phone like '%' || q || '%' or e.name ilike '%' || p_q || '%')), '[]');
end $$;

create or replace function engineer_get(p_id bigint) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('manage'); e engineers;
begin
  select * into e from engineers where id = p_id;
  if not found then raise exception 'not_found'; end if;
  return engineer_view(e, true) || jsonb_build_object('level_pending',
    (select jsonb_build_object('level', r.payload->>'level', 'by', b.name) from change_requests r join app_users b on b.id = r.by_user
      where r.kind = 'partner_level' and r.ref_id = e.id and r.status = 'pending' order by r.at desc limit 1));
end $$;

create or replace function engineer_save(p_id bigint, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sell'); ph text := norm_phone(p->>'phone'); e engineers; lvl text; req jsonb;
begin
  if coalesce(trim(p->>'name'), '') = '' or length(ph) < 8 then raise exception 'name_phone_required'; end if;
  -- the level is Mana's: anyone else's change becomes a request he approves (sent after the rest is saved)
  if not can(u, 'owner') and coalesce(p->>'tier', '') in ('silver', 'gold', 'elite')
     and p->>'tier' is distinct from coalesce((select tier from engineers where id = p_id), 'silver') then
    lvl := p->>'tier';
  end if;
  if p_id is null then
    if exists (select 1 from engineers where phone = ph) then raise exception 'phone_exists'; end if;
    insert into engineers (name, phone, company, notes, created_by, tier) values (trim(p->>'name'), ph, p->>'company', p->>'notes', u.id,
      case when can(u, 'owner') and p->>'tier' in ('silver', 'gold', 'elite') then p->>'tier' else 'silver' end) returning * into e;
    insert into loyalty_cycles (engineer_id) values (e.id);
    perform notify(mgmt_ids(), 'engineer_new', 'عضو جديد في Seven Partners', e.name || '، ' || e.phone, 'engineer', e.id);
  else
    perform must('manage');
    update engineers set name = trim(p->>'name'), phone = ph, company = p->>'company', notes = p->>'notes',
      tier = case when can(u, 'owner') and p->>'tier' in ('silver', 'gold', 'elite') then p->>'tier' else tier end where id = p_id returning * into e;
    if not found then raise exception 'not_found'; end if;
  end if;
  if lvl is not null then
    if not can(u, 'manage') then raise exception 'level_owner_only'; end if;   -- a salesperson adds partners at Silver
    if exists (select 1 from change_requests where kind = 'partner_level' and ref_id = e.id and status = 'pending') then raise exception 'already_pending'; end if;
    req := change_request('partner_level', e.id, jsonb_build_object('level', lvl));
  end if;
  return jsonb_build_object('id', e.id, 'name', e.name, 'pending', req is not null);
end $$;

create or replace function engineer_new_pin(p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); e engineers; pin text := new_code(); tk text := new_token();
begin
  update engineers set pin_hash = hash_code(tk, pin), token = tk where id = p_id returning * into e;
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object('pin', pin, 'token', tk, 'name', e.name, 'phone', e.phone, 'member_no', 'SP-' || lpad(e.id::text, 4, '0'));
end $$;

-- Mana credits a job to a partner engineer, with points and cashback or with its devices only
-- (when the engineer already got a discount on it, he does not also get cashback).
create or replace function installation_link_engineer(p_id bigint, p_engineer bigint, p_points boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); i installations; le loyalty_entries; pts boolean := coalesce(p_points, true);
begin
  select * into i from installations where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  select * into le from loyalty_entries where installation_id = p_id;
  if le.id is not null and coalesce(i.engineer_id, 0) <> coalesce(p_engineer, 0) then
    raise exception 'already_counted';  -- changing who earned a counted job needs a correction, not an edit
  end if;
  if le.id is not null and i.engineer_points is distinct from pts then
    -- a counted job changes its points only inside the month it counted in; a past month is already in his balance
    if month_of((le.at at time zone 'Africa/Cairo')::date) <> month_of(cairo_today()) then raise exception 'month_closed'; end if;
    update loyalty_entries set base_amount = case when pts then loyalty_base(p_id) else 0 end where id = le.id;
  end if;
  update installations set engineer_id = p_engineer, engineer_points = pts where id = p_id;
  perform log_event(p_id, 'engineer_linked', jsonb_build_object('engineer', p_engineer, 'points', pts));
  perform loyalty_count(p_id);
  return jsonb_build_object('ok', true, 'points', pts);
end $$;
-- the older two-argument call (an app not refreshed yet) credits with points, as before
create or replace function installation_link_engineer(p_id bigint, p_engineer bigint) returns jsonb language sql security definer set search_path = public as $$
  select installation_link_engineer(p_id, p_engineer, true)
$$;

create or replace function partner_login(p_phone text, p_pin text) returns jsonb language plpgsql security definer set search_path = public as $$
declare ph text := norm_phone(p_phone); e engineers; fails int;
begin
  select count(*) into fails from care_attempts where phone = 'P' || ph and not ok and at > now() - interval '15 minutes';
  if fails >= 5 then raise exception 'too_many_tries'; end if;
  select * into e from engineers where phone = ph and active and pin_hash = hash_code(token, trim(coalesce(p_pin, '')));
  insert into care_attempts (phone, ok) values ('P' || ph, e.id is not null);
  if e.id is null then raise exception 'wrong_code'; end if;
  return jsonb_build_object('token', e.token);
end $$;

create or replace function partner_view(p_token text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare e engineers;
begin
  select * into e from engineers where token = p_token and active and pin_hash is not null;
  if not found then raise exception 'not_found'; end if;
  return engineer_view(e, false);
end $$;

create or replace function payout_open(e engineers, p_source text, p_by uuid, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare st jsonb := loyalty_state(e.id); r payout_requests;
begin
  if st->'pending_payout' is not null and st->'pending_payout' <> 'null'::jsonb then raise exception 'payout_pending'; end if;
  if coalesce((st->>'points')::numeric, 0) <= 0 then raise exception 'nothing_to_pay'; end if;
  insert into payout_requests (engineer_id, cycle_id, source, requested_by, consent_note) values (e.id, (st->>'cycle_id')::bigint, p_source, p_by, p_note) returning * into r;
  perform notify(mgmt_ids(), 'payout', 'طلب صرف مكافآت ' || e.name, money_txt((st->>'value')::numeric) || ' جنيه' ||
    case when p_source = 'admin' then '، أُدخل بالنيابة' else '، من البوابة' end, 'engineer', e.id);
  return jsonb_build_object('id', r.id, 'state', st);
end $$;

create or replace function partner_payout_request(p_token text) returns jsonb language plpgsql security definer set search_path = public as $$
declare e engineers;
begin
  select * into e from engineers where token = p_token and active and pin_hash is not null;
  if not found then raise exception 'not_found'; end if;
  return payout_open(e, 'portal', null, null);
end $$;

create or replace function payout_request_admin(p_engineer bigint, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); e engineers;
begin
  if coalesce(trim(p_note), '') = '' then raise exception 'consent_required'; end if;
  select * into e from engineers where id = p_engineer;
  return payout_open(e, 'admin', u.id, p_note);
end $$;

-- Confirming fixes the amount and the cut-off: jobs collected later go to the next cycle, nothing is lost or paid twice.
create or replace function payout_confirm(p_id bigint, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); r payout_requests; st jsonb;
begin
  select * into r from payout_requests where id = p_id for update;
  if r.status <> 'requested' then raise exception 'bad_state'; end if;
  if coalesce(trim(p_note), '') = '' then raise exception 'consent_required'; end if;
  st := loyalty_state(r.engineer_id);
  update payout_requests set status = 'confirmed', points = (st->>'points')::numeric, amount = (st->>'value')::numeric, cutoff = now(),
    confirmed_by = u.id, confirmed_at = now(), consent_note = concat_ws(' / ', consent_note, p_note) where id = p_id;
  return jsonb_build_object('ok', true, 'amount', st->'value');
end $$;

create or replace function payout_pay(p_id bigint, p_account bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('collect'); r payout_requests; a cash_accounts; newc bigint; e engineers;
begin
  select * into r from payout_requests where id = p_id for update;
  if r.status <> 'confirmed' then raise exception 'confirm_first'; end if;
  select * into a from cash_accounts where id = p_account and active and kind = 'operating';
  if not found or a.holder_id is distinct from u.id then raise exception 'not_your_account' using errcode = '42501'; end if;
  select * into e from engineers where id = r.engineer_id;
  -- one open cycle per engineer: close the paid one first, then open the next and move in anything collected after the cut-off
  update loyalty_cycles set closed_at = now() where id = r.cycle_id;
  insert into loyalty_cycles (engineer_id, opened_at) values (r.engineer_id, r.cutoff) returning id into newc;
  update loyalty_entries set cycle_id = newc where cycle_id = r.cycle_id and at > r.cutoff;
  update payout_requests set status = 'paid', paid_by = u.id, paid_at = now(), account_id = p_account where id = p_id;
  -- recorded as an expense linked to the engineer (25_finance_logic.sql), so it shows with the other spending
  perform expense_write(u, p_account, r.amount, 'كاش باك مهندسين', 'مكافآت Seven Partners — ' || e.name, cairo_today(), 'engineer', e.id, null, 'cashback', false);
  perform notify(mgmt_ids(), 'payout_paid', 'اتصرفت مكافآت ' || e.name, money_txt(r.amount) || ' جنيه من ' || a.label || '، ' || u.name, 'engineer', e.id);
  return jsonb_build_object('ok', true);
end $$;

create or replace function payout_reject(p_id bigint, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage');
begin
  update payout_requests set status = 'rejected', consent_note = concat_ws(' / ', consent_note, p_note), confirmed_by = u.id, confirmed_at = now()
  where id = p_id and status in ('requested', 'confirmed');
  if not found then raise exception 'bad_state'; end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function payouts_list(p_status text default 'open') returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('manage');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'engineer', e.name, 'engineer_id', e.id, 'phone', e.phone, 'status', p.status, 'source', p.source,
      'amount', coalesce(p.amount, (loyalty_state(e.id)->>'value')::numeric), 'points', coalesce(p.points, (loyalty_state(e.id)->>'points')::numeric),
      'requested_at', p.requested_at, 'by', a.name, 'note', p.consent_note) order by p.id desc)
    from payout_requests p join engineers e on e.id = p.engineer_id left join app_users a on a.id = p.requested_by
    where p_status = 'all' or (p_status = 'open' and p.status in ('requested', 'confirmed'))), '[]');
end $$;

-- ───────────── accounts, dashboard, notifications, settings ─────────────
create or replace function accounts_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'label', a.label, 'method', a.method, 'kind', a.kind, 'holder', h.name, 'holder_id', a.holder_id,
      'holder_key', h.partner_key, 'mine', a.holder_id = u.id,
      'balance', (select coalesce(sum(amount), 0) from cash_movements m where m.account_id = a.id)) order by a.kind, h.name, a.id)
    from cash_accounts a left join app_users h on h.id = a.holder_id where a.active), '[]');
end $$;

create or replace function my_accounts() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('collect');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'label', a.label, 'method', a.method) order by a.id)
    from cash_accounts a where a.holder_id = u.id and a.active and a.kind = 'operating'), '[]');
end $$;

create or replace function dashboard(p_from date default null, p_to date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := me(); f date := coalesce(p_from, date_trunc('month', cairo_today())::date); t date := coalesce(p_to, cairo_today());
  sales jsonb; cash jsonb; mine boolean := not can(u, 'manage');
begin
  select jsonb_build_object('amount', coalesce(sum((inst_money(i.id)->>'paid')::numeric), 0), 'count', count(*))
    into sales from installations i where i.collected_at is not null and not i.off_system and (i.collected_at at time zone 'Africa/Cairo')::date between f and t and (not mine or i.sales_id is not distinct from u.id);
  if can(u, 'see_money') then
    select jsonb_build_object(
      'operating', coalesce(sum(b.bal) filter (where b.kind = 'operating'), 0),
      'reserve', coalesce(sum(b.bal) filter (where b.kind = 'reserve'), 0),
      'holders', (select coalesce(jsonb_agg(x order by x->>'name'), '[]') from (select jsonb_build_object('name', h.name, 'key', h.partner_key,
          'total', sum(b2.bal)) x from (select a.holder_id, (select coalesce(sum(amount), 0) from cash_movements m where m.account_id = a.id) bal
          from cash_accounts a where a.active and a.kind = 'operating') b2 join app_users h on h.id = b2.holder_id group by h.name, h.partner_key) q))
    into cash from (select a.kind, (select coalesce(sum(amount), 0) from cash_movements m where m.account_id = a.id) bal from cash_accounts a where a.active) b;
  end if;
  return jsonb_build_object('from', f, 'to', t, 'sales', sales, 'cash', cash,
    'installations', (select jsonb_build_object(
        'today', count(*) filter (where scheduled_date = cairo_today() and status not in ('cancelled') and not off_system),
        'missing', count(*) filter (where cardinality(inst_missing(i)) > 0 and status not in ('cancelled', 'installed') and collected_at is null),
        'to_collect', count(*) filter (where status = 'installed' and collected_at is null),
        'to_activate', count(*) filter (where collected_at is not null and not exists (select 1 from warranties w where w.installation_id = i.id)))
      from installations i where not mine or i.sales_id is not distinct from u.id),
    'warranties', (select jsonb_build_object('active', count(*) filter (where w.status = 'active'), 'suspended', count(*) filter (where w.status = 'suspended'),
        'no_collection', count(*) filter (where w.owner_exception and i.collected_at is null))
      from warranties w join installations i on i.id = w.installation_id where not mine or i.sales_id is not distinct from u.id),
    'tickets', (select jsonb_build_object('open', count(*) filter (where t2.status <> 'solved'), 'solved', count(*) filter (where t2.status = 'solved'))
      from service_tickets t2 join installations i on i.id = t2.installation_id where not mine or i.sales_id is not distinct from u.id),
    'payouts', case when can(u, 'manage') then (select count(*) from payout_requests where status in ('requested', 'confirmed')) end,
    'finance', case when can(u, 'see_money') then finance_with_opening(f, t, u) end,
    'crm', case when can(u, 'sell') then crm_counts(u) end,
    'company_opening', case when can(u, 'owner') then (select to_jsonb(o) - 'by_user' from company_openings o order by id limit 1) end,
    'money_todo', case when can(u, 'see_money') then money_todo(u) end,
    'recent', (select coalesce(jsonb_agg(x), '[]') from (select jsonb_build_object('title', n.title, 'body', n.body, 'kind', n.kind, 'at', n.at, 'ref_type', n.ref_type, 'ref_id', n.ref_id) x
      from notifications n where n.user_id = u.id order by n.at desc limit 8) q));
end $$;

create or replace function notifications_list(p_limit int default 60) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := me();
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'title', n.title, 'body', n.body, 'at', n.at, 'read', n.read_at is not null,
    'ref_type', n.ref_type, 'ref_id', n.ref_id) order by n.at desc) from (select * from notifications where user_id = u.id order by at desc limit p_limit) n), '[]');
end $$;

create or replace function notifications_read() returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me();
begin
  update notifications set read_at = now() where user_id = u.id and read_at is null;
  return jsonb_build_object('ok', true);
end $$;

create or replace function settings_get() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('manage');
begin
  return coalesce((select jsonb_object_agg(key, value) from settings), '{}');
end $$;

create or replace function settings_set(p_key text, p_value jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner');
begin
  insert into settings (key, value, updated_by) values (p_key, p_value, u.id) on conflict (key) do update set value = excluded.value, updated_by = u.id, updated_at = now();
  insert into audit_log (actor, action, table_name, record_id, new) values (u.id, 'settings_set', 'settings', p_key, p_value);
  return jsonb_build_object('ok', true);
end $$;

create or replace function users_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sell');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'role', role, 'key', partner_key) order by role, name) from app_users where active), '[]');
end $$;

-- ───────────── the team on the real server ─────────────
-- A new person signs up with email and password, then asks to join. The owner approves and gives the role.
-- The very first owner is recognised by the email written in settings during setup.
create or replace function my_status() returns text language sql stable security definer set search_path = public as $$
  select case when auth.uid() is null then 'none'
    else coalesce((select case when active then 'active' else 'pending' end from app_users where id = auth.uid()), 'none') end
$$;

create or replace function staff_join(p_name text, p_phone text) returns text language plpgsql security definer set search_path = public as $$
declare em text; owner_em text; first_owner boolean;
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  if exists (select 1 from app_users where id = auth.uid()) then return my_status(); end if;
  if coalesce(trim(p_name), '') = '' then raise exception 'name_phone_required'; end if;
  select email into em from auth.users where id = auth.uid();
  owner_em := (select value #>> '{}' from settings where key = 'owner_email');
  first_owner := not exists (select 1 from app_users where role = 'owner') and lower(coalesce(em, '')) = lower(coalesce(owner_em, '-'));
  insert into app_users (id, name, phone, role, partner_key, active)
  values (auth.uid(), trim(p_name), norm_phone(p_phone), case when first_owner then 'owner' else 'sales' end,
    case when first_owner then 'abdelrahman' end, first_owner);
  if not first_owner then
    perform notify(key_ids(array['owner']), 'team_join', 'طلب انضمام للفريق', trim(p_name) || ' — ' || coalesce(em, ''), 'team', null);
  end if;
  return my_status();
end $$;

create or replace function team_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('owner');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'phone', a.phone, 'role', a.role, 'key', a.partner_key,
      'active', a.active, 'email', (select email from auth.users x where x.id = a.id), 'me', a.id = u.id) order by a.active, a.role, a.name) from app_users a), '[]');
end $$;

create or replace function team_set(p_id uuid, p_role text, p_key text, p_active boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); k text := nullif(p_key, '');
begin
  if p_id = u.id then raise exception 'not_allowed:self'; end if;
  if p_role not in ('partner', 'sales') then raise exception 'bad_state'; end if;
  if p_role = 'partner' and k is null then raise exception 'bad_state'; end if;
  if p_role = 'sales' then k := null; end if;
  if k is not null and exists (select 1 from app_users where partner_key = k and id <> p_id and active) then raise exception 'key_taken'; end if;
  update app_users set role = p_role, partner_key = k, active = p_active where id = p_id;
  if not found then raise exception 'not_found'; end if;
  -- Mohamed and Ibrahim hold custody: give them their cash and InstaPay accounts the first time
  if p_active and k in ('mohamed', 'ibrahim') and not exists (select 1 from cash_accounts where holder_id = p_id) then
    insert into cash_accounts (holder_id, method, label, kind) select p_id, m, (select name from app_users where id = p_id) || ' ' || l, 'operating'
    from (values ('cash', 'كاش'), ('instapay', 'InstaPay')) v(m, l);
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── history that cannot be silently changed ─────────────
create or replace function audit_trigger() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into audit_log (actor, action, table_name, record_id, old, new)
  values (auth.uid(), lower(tg_op), tg_table_name, coalesce(to_jsonb(new)->>'id', to_jsonb(old)->>'id'),
    case when tg_op <> 'INSERT' then to_jsonb(old) - 'code_hash' - 'pin_hash' end, case when tg_op <> 'DELETE' then to_jsonb(new) - 'code_hash' - 'pin_hash' end);
  return coalesce(new, old);
end $$;
do $$ declare t text; begin
  foreach t in array array['installations', 'collections', 'discounts', 'cash_movements', 'warranties', 'service_tickets', 'engineers', 'loyalty_entries', 'payout_requests', 'cash_accounts', 'app_users'] loop
    execute format('create trigger audit_%1$s after insert or update or delete on %1$I for each row execute function audit_trigger()', t);
  end loop;
end $$;
-- Money and history are never deleted; corrections are new entries.
create or replace function no_delete() returns trigger language plpgsql as $$ begin raise exception 'delete_not_allowed'; end $$;
do $$ declare t text; begin
  foreach t in array array['collections', 'cash_movements', 'discounts', 'installations', 'warranties', 'loyalty_entries', 'payout_requests', 'audit_log', 'installation_events'] loop
    execute format('create trigger keep_%1$s before delete on %1$I for each row execute function no_delete()', t);
  end loop;
end $$;


-- ===== 25_finance_logic.sql =====
-- Seven Air: the rules of the accounts side. Same idea as 20_logic.sql: every change goes through a
-- function that checks who is asking, moves money only through cash_movements, and never deletes.

-- ───────────── shared helpers ─────────────
create or replace function setting(p_key text, p_default jsonb default '{}') returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce((select value from settings where key = p_key), p_default)
$$;
create or replace function acc_balance(p_id bigint) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0) from cash_movements where account_id = p_id
$$;
create or replace function reserve_account() returns bigint language sql stable security definer set search_path = public as $$
  select id from cash_accounts where kind = 'reserve' and active order by id limit 1
$$;
-- Money can only leave or enter custody through an account the person holds.
create or replace function my_account(u app_users, p_account bigint) returns cash_accounts language plpgsql stable security definer set search_path = public as $$
declare a cash_accounts;
begin
  select * into a from cash_accounts where id = p_account and active and kind = 'operating';
  if not found or a.holder_id is distinct from u.id then raise exception 'not_your_account' using errcode = '42501'; end if;
  return a;
end $$;
-- Paying staff (salaries, advances): Mohamed and Ibrahim from their own custody; Mana records it from whichever custody it really left.
create or replace function pay_account(u app_users, p_account bigint) returns cash_accounts language plpgsql stable security definer set search_path = public as $$
declare a cash_accounts;
begin
  if can(u, 'owner') then
    select * into a from cash_accounts where id = p_account and active and kind = 'operating';
    if not found then raise exception 'not_your_account' using errcode = '42501'; end if;
    return a;
  end if;
  return my_account(u, p_account);
end $$;
create or replace function partner_ids() returns uuid[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(id), '{}') from app_users where active and role in ('owner', 'partner') and partner_key is not null
$$;
create or replace function partner_name(p_key text) returns text language sql stable security definer set search_path = public as $$
  select coalesce((select name from app_users where partner_key = p_key and active order by role = 'owner' desc limit 1),
    case p_key when 'abdelrahman' then 'مانا' when 'mohamed' then 'محمد' when 'ibrahim' then 'إبراهيم' when 'youssef' then 'يوسف' end)
$$;
create or replace function week_start_of(d date) returns date language sql immutable as $$
  select d - ((extract(dow from d)::int + 2) % 7)       -- the Friday on or before d
$$;
create or replace function month_of(d date) returns date language sql immutable as $$ select date_trunc('month', d)::date $$;

-- An expense is a movement out of one account plus a row saying what it was for. All partners hear about it.
create or replace function expense_insert(p_by uuid, p_account bigint, p_amount numeric, p_category text, p_desc text, p_spent_on date,
  p_link_type text, p_link_id bigint, p_link_user uuid, p_source text, p_notify boolean) returns bigint
language plpgsql security definer set search_path = public as $$
declare mid bigint; eid bigint; a cash_accounts;
begin
  if coalesce(p_amount, 0) <= 0 then raise exception 'amount_required'; end if;
  if coalesce(trim(p_desc), '') = '' then raise exception 'description_required'; end if;
  select * into a from cash_accounts where id = p_account;
  insert into cash_movements (account_id, amount, kind, ref_type, note, by_user)
  values (p_account, -p_amount, case p_source when 'fee' then 'fee' when 'cashback' then 'cashback' else 'expense' end, 'expense', p_desc, p_by)
  returning id into mid;
  insert into expenses (account_id, amount, category, description, spent_on, link_type, link_id, link_user, source, movement_id, by_user)
  values (p_account, p_amount, coalesce(nullif(trim(p_category), ''), 'أخرى'), trim(p_desc), coalesce(p_spent_on, cairo_today()), p_link_type, p_link_id, p_link_user, p_source, mid, p_by)
  returning id into eid;
  update cash_movements set ref_id = eid where id = mid;
  if p_notify then
    perform notify(partner_ids(), 'expense', 'مصروف ' || money_txt(p_amount) || ' جنيه', trim(p_desc) || ' — ' || (select name from app_users where id = p_by) || ' من ' || a.label, 'expense', eid);
  end if;
  return eid;
end $$;
create or replace function expense_write(u app_users, p_account bigint, p_amount numeric, p_category text, p_desc text, p_spent_on date,
  p_link_type text, p_link_id bigint, p_link_user uuid, p_source text, p_notify boolean default true) returns bigint
language plpgsql security definer set search_path = public as $$
begin
  perform my_account(u, p_account);
  return expense_insert(u.id, p_account, p_amount, p_category, p_desc, p_spent_on, p_link_type, p_link_id, p_link_user, p_source, p_notify);
end $$;

-- What a movement was, in words, for the account history.
-- What an outside collection is called.
create or replace function income_kind_name(k text) returns text language sql immutable set search_path = public as $$
  select case k when 'maintenance' then 'صيانة' when 'outside' then 'تحصيلة من بره' else 'تحصيلة' end
$$;

create or replace function move_desc(m cash_movements) returns text language sql stable security definer set search_path = public as $$
  select case
    when m.kind = 'opening' then 'رصيد افتتاحي'
    when m.ref_type = 'collection' then (select case c.kind when 'deposit' then 'عربون ' when 'refund' then 'رد عربون ' when 'correction' then 'تصحيح تحصيل ' when 'extra' then 'زيادات ' else 'تحصيل ' end
        || i.code || ' — ' || i.customer_name from collections c join installations i on i.id = c.installation_id where c.id = m.ref_id)
    when m.ref_type = 'expense' then (select e.description from expenses e where e.id = m.ref_id)
    when m.ref_type = 'transfer' then (select case when m.amount < 0 then 'تحويل إلى ' || h2.name else 'تحويل من ' || h1.name end
        from transfers t join cash_accounts a1 on a1.id = t.from_account join cash_accounts a2 on a2.id = t.to_account
        left join app_users h1 on h1.id = a1.holder_id left join app_users h2 on h2.id = a2.holder_id where t.id = m.ref_id)
    when m.kind in ('to_reserve', 'from_reserve') then case when m.kind = 'to_reserve' then 'إيداع في الاحتياطي' else 'سحب من الاحتياطي' end
    when m.ref_type = 'supplier_payment' then (select 'سداد لـ ' || s.name from supplier_payments p join suppliers s on s.id = p.supplier_id where p.id = m.ref_id)
    when m.ref_type = 'other_income' then (select income_kind_name(o.kind) || ' — ' || o.source from other_income o where o.id = m.ref_id)
    when m.kind in ('partner_draw', 'partner_payout') then coalesce(m.note, '')
    when m.kind = 'correction' then 'تصحيح معتمد' || coalesce(': ' || m.note, '')
    when m.kind = 'shortage' then 'عجز في الجرد'
    when m.kind = 'surplus' then 'فائض في الجرد'
    else coalesce(m.note, m.kind) end
$$;

-- ───────────── accounts and balances ─────────────
create or replace function held_out(p_account bigint) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount + fee), 0) from transfers where from_account = p_account and status = 'pending'
$$;

create or replace function money_overview() returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('see_money'); inv jsonb := stock_value();
begin
  perform dues_refresh();
  return jsonb_build_object(
    'holders', (select coalesce(jsonb_agg(x order by x->>'key' desc), '[]') from (
      select jsonb_build_object('key', h.partner_key, 'name', h.name, 'id', h.id,
        'total', sum(acc_balance(a.id)), 'held', sum(held_out(a.id)),
        'accounts', jsonb_agg(jsonb_build_object('id', a.id, 'label', a.label, 'method', a.method, 'balance', acc_balance(a.id), 'held', held_out(a.id)) order by a.id)) x
      from cash_accounts a join app_users h on h.id = a.holder_id where a.active and a.kind = 'operating' group by h.id, h.partner_key, h.name) q),
    'operating', (select coalesce(sum(acc_balance(id)), 0) from cash_accounts where active and kind = 'operating'),
    'reserve', jsonb_build_object('balance', coalesce(acc_balance(reserve_account()), 0), 'location', (select location from cash_accounts where id = reserve_account()),
       'pending', (select count(*) from reserve_requests where status in ('pending', 'approved'))),
    'stock', inv,
    'supplier_debt', (select coalesce(sum(supplier_debt(id)), 0) from suppliers),
    'to_confirm', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'amount', t.amount, 'from', h.name, 'to_label', a2.label, 'at', t.created_at)), '[]')
        from transfers t join cash_accounts a1 on a1.id = t.from_account join app_users h on h.id = a1.holder_id join cash_accounts a2 on a2.id = t.to_account
        where t.status = 'pending' and a2.holder_id = u.id),
    'votes_needed', (select count(*) from reserve_requests r where r.status = 'pending' and u.partner_key is not null
        and not exists (select 1 from reserve_votes v where v.request_id = r.id and v.partner_key = u.partner_key)),
    'to_execute', (select count(*) from reserve_requests r join cash_accounts a on a.id = r.account_id where r.status = 'approved' and a.holder_id = u.id),
    'corrections', (select count(*) from corrections where status = 'pending'),
    'supplier_requests', (select count(*) from supplier_pay_requests where (status = 'pending' and can(u, 'owner')) or (status = 'approved' and can(u, 'collect'))),
    'dues', (select count(*) from obligation_dues d join obligations o on o.id = d.obligation_id where d.status = 'open' and o.status = 'active' and d.due_on <= cairo_today()),
    'unrecorded', (select count(*) from installations i where i.status = 'installed' and i.collected_at is null and not exists (select 1 from collections c where c.installation_id = i.id)),
    'deposits', (select count(*) from installations i where i.status <> 'cancelled' and coalesce(i.deposit_claim, 0) > (inst_money(i.id)->>'deposit')::numeric));
end $$;

create or replace function holder_view(p_key text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money'); h app_users;
begin
  select * into h from app_users where partner_key = p_key and active order by role = 'owner' desc limit 1;
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object('name', h.name, 'key', h.partner_key, 'mine', h.id = u.id,
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'label', a.label, 'method', a.method, 'balance', acc_balance(a.id), 'held', held_out(a.id),
        'opening', exists (select 1 from cash_movements m where m.account_id = a.id and m.kind = 'opening')) order by a.id), '[]')
      from cash_accounts a where a.holder_id = h.id and a.active and a.kind = 'operating'),
    'moves', (select coalesce(jsonb_agg(x order by (x->>'at') desc, (x->>'id')::bigint desc), '[]') from (
      select jsonb_build_object('id', m.id, 'amount', m.amount, 'kind', m.kind, 'desc', move_desc(m), 'account', a.label, 'at', m.at, 'by', b.name,
        'pending_fix', exists (select 1 from corrections c where c.movement_id = m.id and c.status = 'pending')) x
      from cash_movements m join cash_accounts a on a.id = m.account_id left join app_users b on b.id = m.by_user
      where a.holder_id = h.id order by m.at desc, m.id desc limit 150) q));
end $$;

create or replace function account_add(p_key text, p_method text, p_label text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); h uuid; aid bigint;
begin
  select id into h from app_users where partner_key = p_key and active and p_key in ('mohamed', 'ibrahim');
  if h is null then raise exception 'not_found'; end if;
  if coalesce(trim(p_label), '') = '' then raise exception 'name_required'; end if;
  insert into cash_accounts (holder_id, method, label, kind) values (h, p_method, trim(p_label), 'operating') returning id into aid;
  return jsonb_build_object('id', aid);
end $$;

-- The owner enters each account's opening balance once, after the real count. Changes after that are corrections.
create or replace function opening_set(p_account bigint, p_amount numeric, p_note text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner');
begin
  if not exists (select 1 from cash_accounts where id = p_account and active) then raise exception 'not_found'; end if;
  if exists (select 1 from cash_movements where account_id = p_account and kind = 'opening') then raise exception 'opening_exists'; end if;
  insert into cash_movements (account_id, amount, kind, ref_type, note, by_user) values (p_account, coalesce(p_amount, 0), 'opening', 'opening', p_note, u.id);
  perform notify(partner_ids(), 'opening', 'رصيد افتتاحي ' || (select label from cash_accounts where id = p_account), money_txt(p_amount) || ' جنيه', 'money', null);
  return jsonb_build_object('ok', true);
end $$;

create or replace function reserve_location_set(p_text text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner');
begin
  update cash_accounts set location = p_text where id = reserve_account();
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── expenses ─────────────
create or replace function expense_categories() returns jsonb language sql stable security definer set search_path = public as $$
  select setting('expense_categories', '["إعلانات", "عربيات وبنزين", "أدوات وعدة", "إيجار", "نت وتليفونات", "ضيافة ومشاريب", "شحن ونقل", "رسوم تحويل", "مرتبات سيلز", "سلف سيلز", "يوميات فنيين", "سلف فنيين", "كاش باك مهندسين", "أخرى"]')
$$;

create or replace function expense_add(p_account bigint, p_amount numeric, p_category text, p_description text, p_spent_on date default null,
  p_link_type text default null, p_link_id bigint default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('collect'); eid bigint;
begin
  eid := expense_write(u, p_account, p_amount, p_category, p_description, coalesce(p_spent_on, cairo_today()), p_link_type, p_link_id, null, 'manual');
  return jsonb_build_object('id', eid);
end $$;

-- What an expense amounts to after approved corrections.
create or replace function expense_effective(e expenses) returns numeric language sql stable security definer set search_path = public as $$
  select e.amount - coalesce((select sum(f.amount) from corrections c join cash_movements f on f.id = c.fix_movement_id where c.movement_id = e.movement_id and c.status = 'approved'), 0)
$$;

create or replace function expenses_list(p_from date default null, p_to date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money'); f date := coalesce(p_from, month_of(cairo_today())); t date := coalesce(p_to, cairo_today());
begin
  return jsonb_build_object('from', f, 'to', t,
    'total', (select coalesce(sum(expense_effective(e)), 0) from expenses e where e.spent_on between f and t),
    'by_category', (select coalesce(jsonb_agg(jsonb_build_object('category', c, 'total', s) order by s desc), '[]') from (
       select e.category c, sum(expense_effective(e)) s from expenses e where e.spent_on between f and t group by e.category) q),
    'items', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'amount', expense_effective(e), 'category', e.category, 'description', e.description,
        'spent_on', e.spent_on, 'at', e.at, 'by', b.name, 'account', a.label, 'source', e.source, 'movement_id', e.movement_id) order by e.spent_on desc, e.id desc), '[]')
      from expenses e join app_users b on b.id = e.by_user join cash_accounts a on a.id = e.account_id where e.spent_on between f and t));
end $$;

-- ───────────── money in without an installation ─────────────
-- A maintenance visit, an old customer paying, anything outside the jobs: it lands in the receiver's custody and counts in the week's profit.

create or replace function income_add(p_account bigint, p_amount numeric, p_kind text, p_source text, p_note text default null, p_on date default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('collect'); a cash_accounts := my_account(u, p_account); iid bigint; mid bigint;
begin
  if coalesce(p_amount, 0) <= 0 then raise exception 'amount_required'; end if;
  if coalesce(trim(p_source), '') = '' then raise exception 'reason_required'; end if;
  if coalesce(p_kind, '') not in ('maintenance', 'outside', 'other') then raise exception 'bad_state'; end if;
  insert into other_income (kind, amount, source, note, account_id, received_on, by_user)
  values (p_kind, round(p_amount, 2), trim(p_source), nullif(trim(p_note), ''), a.id, coalesce(p_on, cairo_today()), u.id) returning id into iid;
  insert into cash_movements (account_id, amount, kind, ref_type, ref_id, by_user) values (a.id, round(p_amount, 2), 'other_income', 'other_income', iid, u.id) returning id into mid;
  update other_income set movement_id = mid where id = iid;
  perform notify(partner_ids(), 'income', u.name || ' استلم ' || money_txt(p_amount) || ' جنيه', income_kind_name(p_kind) || ' — ' || trim(p_source), 'other_income', iid);
  return jsonb_build_object('id', iid);
end $$;

-- ───────────── paying a debt straight from the expense sheet ─────────────
-- Someone on the debts list: the payment comes off what we owe him at once. Someone new: he is added to the list
-- (what we owed him before this payment, at least the payment itself), and the payment is recorded against him.
create or replace function debt_pay(p_account bigint, p_amount numeric, p_supplier bigint, p_new_name text default null, p_owed numeric default null, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('collect'); a cash_accounts := my_account(u, p_account); sid bigint := p_supplier; s suppliers; pid bigint; mid bigint;
begin
  if coalesce(p_amount, 0) <= 0 then raise exception 'amount_required'; end if;
  if sid is null then
    if coalesce(trim(p_new_name), '') = '' then raise exception 'name_phone_required'; end if;
    select id into sid from suppliers where lower(trim(name)) = lower(trim(p_new_name)) limit 1;
    if sid is null then
      insert into suppliers (name, opening_balance, created_by) values (trim(p_new_name), greatest(coalesce(p_owed, 0), round(p_amount, 2)), u.id) returning id into sid;
    end if;
  end if;
  select * into s from suppliers where id = sid;
  if not found then raise exception 'not_found'; end if;
  if round(p_amount, 2) > supplier_debt(sid) then raise exception 'more_than_debt'; end if;
  insert into supplier_payments (supplier_id, amount, account_id, reference, by_user)
  values (sid, round(p_amount, 2), a.id, coalesce(nullif(trim(p_note), ''), 'سداد مديونية'), u.id) returning id into pid;
  insert into cash_movements (account_id, amount, kind, ref_type, ref_id, by_user) values (a.id, -round(p_amount, 2), 'supplier_payment', 'supplier_payment', pid, u.id) returning id into mid;
  update supplier_payments set movement_id = mid where id = pid;
  perform notify(partner_ids(), 'supplier_paid', u.name || ' سدّد ' || money_txt(p_amount) || ' جنيه لـ ' || s.name,
    'الباقي عليكم له ' || money_txt(supplier_debt(sid)) || ' جنيه', 'supplier', sid);
  return jsonb_build_object('supplier_id', sid, 'remaining', supplier_debt(sid));
end $$;

-- ───────────── the company's figures before the system ─────────────
create or replace function company_opening_set(p_until date, p_sales numeric, p_jobs int, p_profit numeric default null, p_expenses numeric default null, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); oid bigint;
begin
  if p_until is null or p_until > cairo_today() then raise exception 'bad_state'; end if;
  if coalesce(p_sales, 0) < 0 or coalesce(p_jobs, 0) < 0 or coalesce(p_expenses, 0) < 0 then raise exception 'bad_state'; end if;
  select id into oid from company_openings order by id limit 1;
  if oid is null then
    insert into company_openings (until_on, sales, jobs, profit, expenses, note, by_user)
    values (p_until, coalesce(p_sales, 0), coalesce(p_jobs, 0), p_profit, coalesce(p_expenses, 0), nullif(trim(p_note), ''), u.id);
  else
    update company_openings set until_on = p_until, sales = coalesce(p_sales, 0), jobs = coalesce(p_jobs, 0), profit = p_profit,
      expenses = coalesce(p_expenses, 0), note = nullif(trim(p_note), ''), by_user = u.id, at = now() where id = oid;
  end if;
  perform notify(partner_ids(), 'opening', 'مبيعات قبل السيستم لحد ' || to_char(p_until, 'DD/MM'),
    money_txt(coalesce(p_sales, 0)) || ' جنيه، ' || coalesce(p_jobs, 0) || ' تركيبة — ' || u.name, 'money', null);
  return jsonb_build_object('ok', true);
end $$;

-- The dashboard's figures for a period, with the before-the-system totals added when they fall inside it.
create or replace function finance_with_opening(f date, t date, u app_users) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb := finance_summary(f, t, u); o company_openings;
begin
  select * into o from company_openings where until_on between f and t order by id limit 1;
  if not found then return r; end if;
  return r || jsonb_build_object(
    'sales', (r->>'sales')::numeric + o.sales, 'count', (r->>'count')::int + o.jobs,
    'profit', (r->>'profit')::numeric + coalesce(o.profit, 0), 'expenses', (r->>'expenses')::numeric + o.expenses,
    'margin', case when o.profit is not null and (r->>'sales')::numeric + o.sales > 0
      then round(((r->>'profit')::numeric + o.profit) / ((r->>'sales')::numeric + o.sales) * 100, 1) end,
    'opening', jsonb_build_object('until', o.until_on, 'sales', o.sales, 'jobs', o.jobs, 'profit', o.profit, 'expenses', o.expenses));
end $$;

-- ───────────── transfers between custody holders ─────────────
-- InstaPay: 0.1%, at least 0.50 and at most 20 pounds; each method has its own rule in settings.
create or replace function transfer_fee(p_method text, p_amount numeric) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(round(least((r->>'max')::numeric, greatest((r->>'min')::numeric, p_amount * (r->>'pct')::numeric)), 2), 0)
  from (select setting('transfer_fees', '{"instapay": {"pct": 0.001, "min": 0.5, "max": 20}}')->p_method r) x
$$;

create or replace function transfer_create(p_from bigint, p_to bigint, p_amount numeric, p_company_fee boolean default true, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('collect'); a1 cash_accounts := my_account(u, p_from); a2 cash_accounts; fee numeric; tid bigint;
begin
  select * into a2 from cash_accounts where id = p_to and active and kind = 'operating';
  if not found or a2.id = a1.id then raise exception 'bad_account'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'amount_required'; end if;
  fee := case when p_company_fee then transfer_fee(a1.method, p_amount) else 0 end;
  insert into transfers (from_account, to_account, amount, fee, note, by_user) values (p_from, p_to, p_amount, fee, nullif(trim(p_note), ''), u.id) returning id into tid;
  if a2.holder_id = u.id then
    perform transfer_apply(tid, u.id);       -- between your own accounts there is nobody else to confirm
  else
    perform notify(array[a2.holder_id], 'transfer_in', 'تحويل مستني تأكيدك: ' || money_txt(p_amount) || ' جنيه',
      'من ' || u.name || ' (' || a1.label || ') إلى ' || a2.label || '. اضغط «استلمت» أول ما يوصلك.', 'transfer', tid);
    perform notify(array[u.id], 'transfer_out', 'التحويل مستني تأكيد ' || (select name from app_users where id = a2.holder_id), money_txt(p_amount) || ' جنيه', 'transfer', tid);
  end if;
  return jsonb_build_object('id', tid, 'fee', fee);
end $$;

-- Confirming moves the money in one go: out of the sender, into the receiver, and the fee as its own expense.
create or replace function transfer_apply(p_id bigint, p_by uuid) returns void language plpgsql security definer set search_path = public as $$
declare t transfers;
begin
  select * into t from transfers where id = p_id for update;
  if t.status <> 'pending' then raise exception 'bad_state'; end if;
  insert into cash_movements (account_id, amount, kind, ref_type, ref_id, by_user) values (t.from_account, -t.amount, 'transfer_out', 'transfer', t.id, p_by);
  insert into cash_movements (account_id, amount, kind, ref_type, ref_id, by_user) values (t.to_account, t.amount, 'transfer_in', 'transfer', t.id, p_by);
  if t.fee > 0 then
    perform expense_insert(t.by_user, t.from_account, t.fee, 'رسوم تحويل', 'رسوم تحويل ' || money_txt(t.amount) || ' جنيه', cairo_today(), 'transfer', t.id, null, 'fee', false);
  end if;
  update transfers set status = 'confirmed', confirmed_by = p_by, confirmed_at = now() where id = p_id;
end $$;

create or replace function transfer_confirm(p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me(); t transfers; a2 cash_accounts;
begin
  select * into t from transfers where id = p_id;
  select * into a2 from cash_accounts where id = t.to_account;
  if a2.holder_id is distinct from u.id then raise exception 'not_your_account' using errcode = '42501'; end if;
  perform transfer_apply(p_id, u.id);
  perform notify(array[t.by_user, u.id], 'transfer_done', 'اتأكد استلام التحويل', money_txt(t.amount) || ' جنيه — ' || u.name || ' استلم', 'transfer', p_id);
  return jsonb_build_object('ok', true);
end $$;

create or replace function transfer_cancel(p_id bigint, p_reason text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me(); t transfers;
begin
  select * into t from transfers where id = p_id for update;
  if t.status <> 'pending' then raise exception 'bad_state'; end if;
  if t.by_user <> u.id and not can(u, 'owner') then raise exception 'not_allowed:cancel' using errcode = '42501'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  update transfers set status = 'cancelled', note = concat_ws(' / ', note, 'اتلغى: ' || p_reason) where id = p_id;
  perform notify(array[t.by_user, (select holder_id from cash_accounts where id = t.to_account)], 'transfer_cancel', 'اتلغى تحويل ' || money_txt(t.amount) || ' جنيه', p_reason, 'transfer', p_id);
  return jsonb_build_object('ok', true);
end $$;

create or replace function transfers_list(p_status text default 'all') returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'amount', t.amount, 'fee', t.fee, 'note', t.note, 'status', t.status,
      'from', h1.name, 'from_label', a1.label, 'to', h2.name, 'to_label', a2.label, 'at', t.created_at, 'confirmed_at', t.confirmed_at,
      'can_confirm', t.status = 'pending' and a2.holder_id = u.id, 'can_cancel', t.status = 'pending' and (t.by_user = u.id or can(u, 'owner')))
      order by t.status <> 'pending', t.created_at desc)
    from transfers t join cash_accounts a1 on a1.id = t.from_account join cash_accounts a2 on a2.id = t.to_account
    join app_users h1 on h1.id = a1.holder_id join app_users h2 on h2.id = a2.holder_id
    where p_status = 'all' or t.status = p_status), '[]');
end $$;

-- ───────────── the reserve: nothing moves without all four partners ─────────────
create or replace function reserve_request_create(p_kind text, p_amount numeric, p_reason text, p_account bigint, p_week bigint default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); rid bigint;
begin
  if p_kind not in ('deposit', 'withdraw') then raise exception 'bad_state'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'amount_required'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  if not exists (select 1 from cash_accounts where id = p_account and active and kind = 'operating') then raise exception 'bad_account'; end if;
  insert into reserve_requests (kind, amount, reason, account_id, requested_by, week_id) values (p_kind, p_amount, trim(p_reason), p_account, u.id, p_week) returning id into rid;
  perform notify(partner_ids(), 'reserve', case p_kind when 'deposit' then 'طلب إيداع في الاحتياطي ' else 'طلب سحب من الاحتياطي ' end || money_txt(p_amount) || ' جنيه',
    trim(p_reason) || ' — محتاج موافقة الأربعة', 'reserve', rid);
  return jsonb_build_object('id', rid);
end $$;

create or replace function reserve_vote(p_id bigint, p_approve boolean, p_note text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('partner'); r reserve_requests; n int;
begin
  select * into r from reserve_requests where id = p_id for update;
  if r.status <> 'pending' then raise exception 'bad_state'; end if;
  if exists (select 1 from reserve_votes where request_id = p_id and partner_key = u.partner_key) then raise exception 'already_voted'; end if;
  insert into reserve_votes (request_id, partner_key, approve, note, by_user) values (p_id, u.partner_key, p_approve, p_note, u.id);
  if not p_approve then
    update reserve_requests set status = 'rejected' where id = p_id;
    perform notify(partner_ids(), case when r.kind = 'profit' then 'profit' else 'reserve' end,
      case when r.kind = 'profit' then 'اترفض اقتراح توزيع الأرباح' else 'اترفض طلب الاحتياطي' end, u.name || ' رفض' || coalesce(': ' || p_note, ''), 'reserve', p_id);
  else
    select count(*) into n from reserve_votes where request_id = p_id and approve;
    if n = 4 and r.kind = 'profit' then
      perform profit_credit(r);
      update reserve_requests set status = case when r.amount > 0 then 'approved' else 'executed' end, executed_at = case when r.amount > 0 then null else now() end where id = p_id;
      perform notify(partner_ids(), 'profit', 'الأربعة وافقوا على توزيع الأرباح', 'النصيب اتحط في حساب كل واحد' ||
        case when r.amount > 0 then '، و' || money_txt(r.amount) || ' جنيه للاحتياطي مستنية تتسلم' else '' end, 'reserve', p_id);
    elsif n = 4 then
      update reserve_requests set status = 'approved' where id = p_id;
      perform notify(partner_ids(), 'reserve', 'الأربعة وافقوا على طلب الاحتياطي', money_txt(r.amount) || ' جنيه — مستني التنفيذ', 'reserve', p_id);
    else
      perform notify(partner_ids(), 'reserve', u.name || ' وافق على طلب الاحتياطي', n || '/4', 'reserve', p_id);
    end if;
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- The agreed shares go into each partner's own account; what he took as advances is already there as minus.
create or replace function profit_credit(r reserve_requests) returns void language plpgsql security definer set search_path = public as $$
declare k text; amt numeric;
begin
  for k, amt in select key, value::numeric from jsonb_each_text(coalesce(r.shares, '{}')) loop
    if amt > 0 then
      insert into partner_entries (partner_key, kind, amount, note, week_id, by_user)
      values (k, 'profit_share', amt, 'نصيب أرباح ' || coalesce((select 'أسبوع ' || to_char(starts_on, 'DD/MM') from weeks where id = r.week_id), ''), r.week_id, r.requested_by);
    end if;
  end loop;
end $$;

-- A week's distribution: proposed by the owner, carried out only when all four agree. Never while suppliers are owed.
create or replace function profit_propose(p_week bigint, p_shares jsonb, p_to_reserve numeric, p_account bigint, p_distributable numeric) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); w weeks; total numeric := 0; rid bigint; k text;
begin
  select * into w from weeks where id = p_week;
  if not found then raise exception 'not_found'; end if;
  for k in select key from jsonb_each_text(coalesce(p_shares, '{}')) loop
    if k not in ('abdelrahman', 'mohamed', 'ibrahim', 'youssef') then raise exception 'bad_state'; end if;
  end loop;
  select coalesce(sum(greatest(value::numeric, 0)), 0) into total from jsonb_each_text(coalesce(p_shares, '{}'));
  if total <= 0 then raise exception 'amount_required'; end if;
  if (select coalesce(sum(supplier_debt(id)), 0) from suppliers) > 0 then raise exception 'debts_first'; end if;
  if total + coalesce(p_to_reserve, 0) > coalesce(p_distributable, 0) then raise exception 'more_than_distributable'; end if;
  if coalesce(p_to_reserve, 0) > 0 and not exists (select 1 from cash_accounts where id = p_account and active and kind = 'operating') then raise exception 'bad_account'; end if;
  if exists (select 1 from reserve_requests where week_id = p_week and kind = 'profit' and status <> 'rejected') then raise exception 'already_proposed'; end if;
  insert into reserve_requests (kind, amount, reason, account_id, requested_by, week_id, shares)
  values ('profit', coalesce(p_to_reserve, 0), 'توزيع أرباح أسبوع ' || to_char(w.starts_on, 'DD/MM') || ' — ' || to_char(w.ends_on, 'DD/MM'),
    case when coalesce(p_to_reserve, 0) > 0 then p_account end, u.id, p_week, p_shares) returning id into rid;
  perform notify(partner_ids(), 'profit', 'اقتراح توزيع أرباح ' || money_txt(total) || ' جنيه',
    (select string_agg(partner_name(key) || ' ' || money_txt(value::numeric), '، ') from jsonb_each_text(p_shares) where value::numeric > 0) ||
    case when coalesce(p_to_reserve, 0) > 0 then '، وللاحتياطي ' || money_txt(p_to_reserve) else '' end || ' — محتاج موافقة الأربعة', 'reserve', rid);
  return jsonb_build_object('id', rid);
end $$;

-- After 4/4 the holder of the account does it for real: hands the money in, or confirms he received it.
create or replace function reserve_execute(p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me(); r reserve_requests; a cash_accounts; res bigint := reserve_account();
begin
  select * into r from reserve_requests where id = p_id for update;
  if r.status <> 'approved' then raise exception 'bad_state'; end if;
  a := my_account(u, r.account_id);
  if r.kind in ('deposit', 'profit') then
    insert into cash_movements (account_id, amount, kind, ref_type, ref_id, note, by_user) values (a.id, -r.amount, 'to_reserve', 'reserve', r.id, r.reason, u.id),
      (res, r.amount, 'to_reserve', 'reserve', r.id, r.reason, u.id);
  else
    insert into cash_movements (account_id, amount, kind, ref_type, ref_id, note, by_user) values (res, -r.amount, 'from_reserve', 'reserve', r.id, r.reason, u.id),
      (a.id, r.amount, 'from_reserve', 'reserve', r.id, r.reason, u.id);
  end if;
  update reserve_requests set status = 'executed', executed_by = u.id, executed_at = now() where id = p_id;
  perform notify(partner_ids(), 'reserve', 'اتنفذ طلب الاحتياطي', money_txt(r.amount) || ' جنيه — ' || u.name, 'reserve', p_id);
  return jsonb_build_object('ok', true);
end $$;

create or replace function reserve_view() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money'); res bigint := reserve_account();
begin
  return jsonb_build_object('balance', coalesce(acc_balance(res), 0), 'location', (select location from cash_accounts where id = res),
    'requests', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'amount', r.amount, 'reason', r.reason, 'status', r.status,
        'shares', (select jsonb_agg(jsonb_build_object('name', partner_name(key), 'amount', value::numeric) order by array_position(array['abdelrahman', 'mohamed', 'ibrahim', 'youssef'], key)) from jsonb_each_text(r.shares)),
        'account', a.label, 'holder', h.name, 'at', r.created_at, 'executed_at', r.executed_at,
        'votes', (select coalesce(jsonb_object_agg(v.partner_key, v.approve), '{}') from reserve_votes v where v.request_id = r.id),
        'approvals', (select count(*) from reserve_votes v where v.request_id = r.id and v.approve),
        'my_vote', (select v.approve from reserve_votes v where v.request_id = r.id and v.partner_key = u.partner_key),
        'can_vote', r.status = 'pending' and can(u, 'partner') and not exists (select 1 from reserve_votes v where v.request_id = r.id and v.partner_key = u.partner_key),
        'can_execute', r.status = 'approved' and a.holder_id = u.id) order by r.status not in ('pending', 'approved'), r.created_at desc), '[]')
      from reserve_requests r left join cash_accounts a on a.id = r.account_id left join app_users h on h.id = a.holder_id),
    'partners', (select jsonb_agg(jsonb_build_object('key', k, 'name', partner_name(k))) from unnest(array['abdelrahman', 'mohamed', 'ibrahim', 'youssef']) k));
end $$;

-- ───────────── corrections ─────────────
create or replace function move_effective(p_movement bigint) returns numeric language sql stable security definer set search_path = public as $$
  select m.amount + coalesce((select sum(f.amount) from corrections c join cash_movements f on f.id = c.fix_movement_id where c.movement_id = m.id and c.status = 'approved'), 0)
  from cash_movements m where m.id = p_movement
$$;

create or replace function correction_apply(p_id bigint, p_by uuid) returns void language plpgsql security definer set search_path = public as $$
declare c corrections; m cash_movements; diff numeric; fid bigint; col collections;
begin
  select * into c from corrections where id = p_id for update;
  select * into m from cash_movements where id = c.movement_id;
  diff := c.new_amount - move_effective(m.id);
  if diff = 0 then raise exception 'bad_amount'; end if;
  insert into cash_movements (account_id, amount, kind, ref_type, ref_id, note, by_user) values (m.account_id, diff, 'correction', 'correction', c.id, c.reason, p_by) returning id into fid;
  -- a corrected collection also changes what the customer has paid
  if m.ref_type = 'collection' then
    select * into col from collections where id = m.ref_id;
    insert into collections (installation_id, kind, amount, account_id, reference, by_user) values (col.installation_id, 'correction', diff, m.account_id, 'تصحيح #' || c.id, p_by);
  end if;
  update corrections set status = 'approved', decided_by = p_by, decided_at = now(), fix_movement_id = fid where id = p_id;
end $$;

-- Anyone in management can ask to fix an amount; only the owner approves. The owner's own fix applies at once.
create or replace function correction_request(p_movement bigint, p_new_amount numeric, p_reason text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('see_money'); m cash_movements; old numeric; new_signed numeric; cid bigint;
begin
  select * into m from cash_movements where id = p_movement;
  if not found then raise exception 'not_found'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  if p_new_amount is null or p_new_amount < 0 then raise exception 'bad_amount'; end if;
  if exists (select 1 from corrections where movement_id = p_movement and status = 'pending') then raise exception 'already_pending'; end if;
  old := move_effective(p_movement);
  new_signed := case when old < 0 then -p_new_amount else p_new_amount end;
  insert into corrections (movement_id, old_amount, new_amount, reason, requested_by) values (p_movement, old, new_signed, trim(p_reason), u.id) returning id into cid;
  if can(u, 'owner') then
    perform correction_apply(cid, u.id);
    perform notify(partner_ids(), 'correction', 'تصحيح مالي من المالك', move_desc(m) || ': ' || money_txt(abs(old)) || ' ← ' || money_txt(p_new_amount) || ' — ' || p_reason, 'correction', cid);
  else
    perform notify(partner_ids(), 'correction', 'طلب تعديل مبلغ', u.name || ': ' || move_desc(m) || ' ' || money_txt(abs(old)) || ' ← ' || money_txt(p_new_amount) || ' — ' || p_reason, 'correction', cid);
  end if;
  return jsonb_build_object('id', cid, 'applied', can(u, 'owner'));
end $$;

create or replace function correction_decide(p_id bigint, p_approve boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); c corrections;
begin
  select * into c from corrections where id = p_id for update;
  if c.status <> 'pending' then raise exception 'already_decided'; end if;
  if p_approve then perform correction_apply(p_id, u.id);
  else update corrections set status = 'rejected', decided_by = u.id, decided_at = now() where id = p_id; end if;
  perform notify(partner_ids(), 'correction', case when p_approve then 'اتوافق على طلب التعديل' else 'اترفض طلب التعديل' end,
    money_txt(abs(c.old_amount)) || ' ← ' || money_txt(abs(c.new_amount)), 'correction', p_id);
  return jsonb_build_object('ok', true);
end $$;

-- Mana sets a collection to what was really received. The custody follows. On a collected job, money received short
-- is either still owed by the customer (the job goes back to collect the rest) or comes off the price
-- (always so for extras recorded too high).
create or replace function collection_set(p_id bigint, p_amount numeric, p_reason text, p_rest text default 'due') returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); c collections; mv cash_movements; i installations; old numeric; diff numeric; rest text; le loyalty_entries;
begin
  select * into c from collections where id = p_id;
  if not found or c.kind not in ('deposit', 'partial', 'final', 'extra') then raise exception 'not_found'; end if;
  select * into mv from cash_movements where ref_type = 'collection' and ref_id = c.id;
  if not found then raise exception 'not_found'; end if;
  select * into i from installations where id = c.installation_id for update;
  if i.status = 'cancelled' then raise exception 'cancelled'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  if p_amount is null or p_amount < 0 then raise exception 'bad_amount'; end if;
  if coalesce(p_rest, 'due') not in ('price', 'due') then raise exception 'bad_state'; end if;
  old := move_effective(mv.id);
  diff := old - p_amount;                           -- above zero: less was received than recorded
  if diff = 0 then raise exception 'nothing_changed'; end if;
  if diff < 0 and -diff > (inst_money(i.id)->>'remaining')::numeric then raise exception 'more_than_remaining'; end if;
  perform correction_request(mv.id, p_amount, p_reason);   -- Mana's own fix: applies at once, the partners are told
  if diff > 0 and (i.collected_at is not null or c.kind = 'extra') then
    rest := case when c.kind = 'extra' or p_rest = 'price' then 'price' else 'due' end;
    if rest = 'price' then update installations set total_price = total_price - diff where id = i.id;
    else update installations set collected_at = null where id = i.id; end if;
  end if;
  -- the engineer's points follow while his month is open
  select * into le from loyalty_entries where installation_id = i.id;
  if le.id is not null and month_of((le.at at time zone 'Africa/Cairo')::date) = month_of(cairo_today()) then
    update loyalty_entries set base_amount = case when i.engineer_points then loyalty_base(i.id) else 0 end where id = le.id;
  end if;
  perform log_event(i.id, 'collection_set', jsonb_build_object('from', old, 'to', p_amount, 'reason', trim(p_reason), 'rest', rest));
  if diff < 0 then perform finalize_collection(i.id); end if;
  return jsonb_build_object('ok', true, 'rest', rest, 'money', inst_money(i.id));
end $$;

create or replace function corrections_list(p_status text default 'pending') returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'status', c.status, 'old', abs(c.old_amount), 'new', abs(c.new_amount), 'reason', c.reason,
      'what', move_desc(m), 'account', a.label, 'by', b.name, 'at', c.created_at, 'decided_by', d.name, 'decided_at', c.decided_at) order by c.created_at desc)
    from corrections c join cash_movements m on m.id = c.movement_id join cash_accounts a on a.id = m.account_id
    join app_users b on b.id = c.requested_by left join app_users d on d.id = c.decided_by
    where p_status = 'all' or c.status = p_status), '[]');
end $$;

-- ───────────── partners' personal accounts ─────────────
create or replace function partners_accounts() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money');
begin
  return (select jsonb_agg(jsonb_build_object('key', k, 'name', partner_name(k),
      'balance', (select coalesce(sum(amount), 0) from partner_entries where partner_key = k),
      'drawn', (select coalesce(-sum(amount), 0) from partner_entries where partner_key = k and kind = 'draw'),
      'entries', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'amount', e.amount, 'note', e.note, 'at', e.at, 'by', b.name) order by e.at desc), '[]')
        from (select * from partner_entries where partner_key = k order by at desc limit 40) e join app_users b on b.id = e.by_user)) order by ord)
    from unnest(array['abdelrahman', 'mohamed', 'ibrahim', 'youssef']) with ordinality x(k, ord));
end $$;

-- A partner takes money for himself: it leaves the custody it came from and is charged to his own account, not to the company's costs.
create or replace function partner_money(p_key text, p_kind text, p_amount numeric, p_account bigint, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('collect'); a cash_accounts := my_account(u, p_account); mid bigint;
begin
  if p_kind not in ('draw', 'payout') then raise exception 'bad_state'; end if;
  if p_key not in ('abdelrahman', 'mohamed', 'ibrahim', 'youssef') then raise exception 'not_found'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'amount_required'; end if;
  insert into cash_movements (account_id, amount, kind, ref_type, note, by_user)
  values (a.id, -p_amount, case p_kind when 'draw' then 'partner_draw' else 'partner_payout' end, 'partner',
    case p_kind when 'draw' then 'مسحوبات ' else 'صرف أرباح ' end || partner_name(p_key) || coalesce(' — ' || nullif(trim(p_note), ''), ''), u.id) returning id into mid;
  insert into partner_entries (partner_key, kind, amount, note, movement_id, by_user) values (p_key, p_kind, -p_amount, nullif(trim(p_note), ''), mid, u.id);
  perform notify(partner_ids(), 'partner_money', case p_kind when 'draw' then 'مسحوبات شريك: ' else 'صرف أرباح: ' end || partner_name(p_key),
    money_txt(p_amount) || ' جنيه من ' || a.label, 'partners', null);
  return jsonb_build_object('ok', true);
end $$;

create or replace function partner_opening(p_key text, p_amount numeric, p_note text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner');
begin
  if exists (select 1 from partner_entries where partner_key = p_key and kind = 'opening') then raise exception 'opening_exists'; end if;
  insert into partner_entries (partner_key, kind, amount, note, by_user) values (p_key, 'opening', coalesce(p_amount, 0), p_note, u.id);
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── recurring obligations ─────────────
create or replace function dues_refresh() returns void language plpgsql security definer set search_path = public as $$
declare o obligations; horizon date := cairo_today() + 35; m date; dd int;
begin
  for o in select * from obligations where status = 'active' loop
    if o.every_days is not null then
      insert into obligation_dues (obligation_id, due_on, amount)
      select o.id, g::date, o.amount from generate_series(o.start_on, horizon, make_interval(days => o.every_days)) g on conflict do nothing;
    elsif o.month_days is not null then
      for m in select generate_series(month_of(o.start_on), horizon, interval '1 month')::date loop
        foreach dd in array o.month_days loop
          insert into obligation_dues (obligation_id, due_on, amount)
          select o.id, x, o.amount from (select least(m + (dd - 1), (m + interval '1 month' - interval '1 day')::date) x) q
          where x >= o.start_on and x <= horizon on conflict do nothing;
        end loop;
      end loop;
    end if;
  end loop;
end $$;

create or replace function due_paid(p_due bigint) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(expense_effective(e)), 0) from expenses e where e.link_type = 'obligation' and e.link_id = p_due
$$;

create or replace function obligations_view() returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('see_money');
begin
  perform dues_refresh();
  return jsonb_build_object(
    'rules', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name, 'amount', o.amount, 'category', o.category, 'every_days', o.every_days,
        'month_days', o.month_days, 'start_on', o.start_on, 'status', o.status, 'by', b.name) order by o.status, o.name), '[]')
      from obligations o join app_users b on b.id = o.requested_by where o.status in ('active', 'requested')),
    'dues', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'name', o.name, 'category', o.category, 'due_on', d.due_on, 'amount', d.amount,
        'paid', due_paid(d.id), 'remaining', greatest(d.amount - due_paid(d.id), 0), 'late', d.due_on < cairo_today(), 'today', d.due_on = cairo_today()) order by d.due_on), '[]')
      from obligation_dues d join obligations o on o.id = d.obligation_id
      where d.status = 'open' and o.status = 'active' and d.due_on <= cairo_today() + 30),
    'paid_recent', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'name', o.name, 'due_on', d.due_on, 'paid', due_paid(d.id)) order by d.due_on desc), '[]')
      from (select * from obligation_dues where status = 'paid' order by due_on desc limit 10) d join obligations o on o.id = d.obligation_id));
end $$;

create or replace function obligation_save(p_id bigint, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('see_money'); oid bigint; days int[];
begin
  if coalesce(trim(p->>'name'), '') = '' or coalesce((p->>'amount')::numeric, 0) <= 0 then raise exception 'name_amount_required'; end if;
  days := case when jsonb_typeof(p->'month_days') = 'array' and jsonb_array_length(p->'month_days') > 0
    then (select array_agg(x::int order by x::int) from jsonb_array_elements_text(p->'month_days') x) end;
  if days is null and coalesce((p->>'every_days')::int, 0) <= 0 then raise exception 'schedule_required'; end if;
  if p_id is not null then
    perform must('owner');
    update obligations set name = trim(p->>'name'), amount = (p->>'amount')::numeric, category = coalesce(nullif(p->>'category', ''), category),
      every_days = case when days is null then (p->>'every_days')::int end, month_days = days, start_on = coalesce((p->>'start_on')::date, start_on)
    where id = p_id;
    -- open future dues follow the new rule
    delete from obligation_dues d where d.obligation_id = p_id and d.status = 'open' and d.due_on >= cairo_today() and due_paid(d.id) = 0;
    return jsonb_build_object('id', p_id);
  end if;
  insert into obligations (name, amount, category, every_days, month_days, start_on, status, requested_by, decided_by)
  values (trim(p->>'name'), (p->>'amount')::numeric, coalesce(nullif(p->>'category', ''), 'أخرى'), case when days is null then (p->>'every_days')::int end, days,
    coalesce((p->>'start_on')::date, cairo_today()), case when can(u, 'owner') then 'active' else 'requested' end, u.id, case when can(u, 'owner') then u.id end)
  returning id into oid;
  if not can(u, 'owner') then
    perform notify(key_ids(array['owner']), 'obligation', 'طلب إضافة التزام: ' || trim(p->>'name'), u.name || ' — ' || money_txt((p->>'amount')::numeric) || ' جنيه', 'obligation', oid);
  end if;
  return jsonb_build_object('id', oid);
end $$;

create or replace function obligation_decide(p_id bigint, p_status text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner');
begin
  if p_status not in ('active', 'rejected', 'stopped') then raise exception 'bad_state'; end if;
  update obligations set status = p_status, decided_by = u.id where id = p_id;
  if p_status = 'stopped' then delete from obligation_dues d where d.obligation_id = p_id and d.status = 'open' and d.due_on > cairo_today() and due_paid(d.id) = 0; end if;
  return jsonb_build_object('ok', true);
end $$;

-- Nothing leaves the cash on the due date by itself: someone pays, and only then it is an expense.
create or replace function due_pay(p_due bigint, p_amount numeric, p_account bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('collect'); d obligation_dues; o obligations;
begin
  select * into d from obligation_dues where id = p_due for update;
  if d.status <> 'open' then raise exception 'bad_state'; end if;
  select * into o from obligations where id = d.obligation_id;
  perform expense_write(u, p_account, p_amount, o.category, o.name || ' — استحقاق ' || to_char(d.due_on, 'DD/MM'), d.due_on, 'obligation', d.id, null, 'obligation');
  if due_paid(d.id) >= d.amount then update obligation_dues set status = 'paid' where id = p_due; end if;
  return jsonb_build_object('ok', true, 'remaining', greatest(d.amount - due_paid(d.id), 0));
end $$;

create or replace function due_skip(p_due bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner');
begin
  update obligation_dues set status = 'skipped' where id = p_due and status = 'open';
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── stock ─────────────
create or replace function stock_qty(p_product bigint) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(qty), 0) from stock_moves where product_id = p_product
$$;
create or replace function stock_value() returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('value', coalesce(round(sum(greatest(q, 0) * avg_cost), 2), 0), 'negative', count(*) filter (where q < 0), 'products', count(*))
  from (select p.avg_cost, stock_qty(p.id) q from products p where p.active) x
$$;

-- Goods in at cost; the average cost moves with each purchase, old stock is never re-priced at today's price.
create or replace function stock_in(p_product bigint, p_qty numeric, p_cost numeric, p_kind text, p_ref_type text, p_ref_id bigint, p_by uuid, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare pr products; q0 numeric;
begin
  select * into pr from products where id = p_product for update;
  if not found then raise exception 'not_found'; end if;
  q0 := greatest(stock_qty(p_product), 0);
  update products set avg_cost = case when q0 + p_qty > 0 then (q0 * avg_cost + p_qty * p_cost) / (q0 + p_qty) else p_cost end where id = p_product;
  insert into stock_moves (product_id, qty, unit_cost, kind, ref_type, ref_id, note, by_user) values (p_product, p_qty, p_cost, p_kind, p_ref_type, p_ref_id, p_note, p_by);
end $$;

create or replace function products_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sell');
begin
  return jsonb_build_object('summary', case when can(u, 'see_money') then stock_value() end,
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'consumable', g.consumable) order by g.sort, g.id), '[]') from product_groups g where g.active),
    'items', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'sku', p.sku, 'name', p.name, 'kind', p.kind, 'size', p.size, 'unit', p.unit,
        'qty', stock_qty(p.id), 'sale_price', p.sale_price, 'group_id', p.group_id, 'from_quote', p.from_quote, 'label', product_label(p), 'min_qty', p.min_qty, 'low', p.min_qty is not null and stock_qty(p.id) < p.min_qty,
        'consumable', coalesce((select g.consumable from product_groups g where g.id = p.group_id), false),
        'has_opening', exists (select 1 from stock_moves m where m.product_id = p.id and m.kind = 'opening'),
        'moves', (select count(*) from stock_moves m where m.product_id = p.id),
        'avg_cost', case when can(u, 'see_money') then round(p.avg_cost, 2) end,
        'value', case when can(u, 'see_money') then round(greatest(stock_qty(p.id), 0) * p.avg_cost, 2) end,
        'kit', (select coalesce(jsonb_agg(jsonb_build_object('part_id', k.part_id, 'name', x.name, 'qty', k.qty, 'unit', x.unit)), '[]') from kit_parts k join products x on x.id = k.part_id where k.device_id = p.id))
        order by p.kind, p.name), '[]') from products p where p.active));
end $$;

create or replace function product_save(p_id bigint, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock'); pid bigint := p_id; k jsonb;
begin
  if coalesce(trim(p->>'name'), '') = '' then raise exception 'name_required'; end if;
  if pid is null then
    insert into products (sku, name, kind, size, unit, sale_price) values (nullif(trim(p->>'sku'), ''), trim(p->>'name'), coalesce(nullif(p->>'kind', ''), 'part'),
      nullif(p->>'size', ''), coalesce(nullif(p->>'unit', ''), 'قطعة'), nullif(p->>'sale_price', '')::numeric) returning id into pid;
  else
    update products set sku = nullif(trim(p->>'sku'), ''), name = trim(p->>'name'), kind = coalesce(nullif(p->>'kind', ''), kind), size = nullif(p->>'size', ''),
      unit = coalesce(nullif(p->>'unit', ''), unit), sale_price = nullif(p->>'sale_price', '')::numeric where id = pid;
  end if;
  -- the count and the purchase cost, entered with the item: the opening stock (once); before any movement the cost can still be fixed
  if nullif(p->>'opening_qty', '') is not null and not exists (select 1 from stock_moves where product_id = pid and kind = 'opening') then
    perform stock_in(pid, (p->>'opening_qty')::numeric, coalesce(nullif(p->>'unit_cost', '')::numeric, 0), 'opening', null, null, u.id, 'رصيد افتتاحي من الجرد');
  elsif nullif(p->>'unit_cost', '') is not null and not exists (select 1 from stock_moves where product_id = pid) then
    update products set avg_cost = (p->>'unit_cost')::numeric where id = pid;
  end if;
  if p ? 'active' then update products set active = (p->>'active')::boolean where id = pid; end if;
  if p ? 'group_id' then update products set group_id = nullif(p->>'group_id', '')::bigint where id = pid; end if;
  if p ? 'min_qty' then update products set min_qty = case when coalesce(nullif(p->>'min_qty', '')::numeric, 0) > 0 then (p->>'min_qty')::numeric end, low_alerted = false where id = pid;
    perform stock_low_check(pid); end if;
  if jsonb_typeof(p->'kit') = 'array' then
    delete from kit_parts where device_id = pid;
    for k in select * from jsonb_array_elements(p->'kit') loop
      if (k->>'part_id')::bigint <> pid and coalesce((k->>'qty')::numeric, 0) > 0 then
        insert into kit_parts (device_id, part_id, qty) values (pid, (k->>'part_id')::bigint, (k->>'qty')::numeric) on conflict (device_id, part_id) do update set qty = excluded.qty;
      end if;
    end loop;
  end if;
  return jsonb_build_object('id', pid);
end $$;

create or replace function stock_opening(p_product bigint, p_qty numeric, p_cost numeric) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock');
begin
  if exists (select 1 from stock_moves where product_id = p_product and kind = 'opening') then raise exception 'opening_exists'; end if;
  if p_qty is null or p_cost is null or p_cost < 0 then raise exception 'bad_amount'; end if;
  perform stock_in(p_product, p_qty, p_cost, 'opening', null, null, u.id, 'رصيد افتتاحي');
  return jsonb_build_object('ok', true);
end $$;

create or replace function stock_adjust(p_product bigint, p_qty numeric, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock'); pr products;
begin
  if coalesce(p_qty, 0) = 0 then raise exception 'bad_amount'; end if;
  if coalesce(trim(p_note), '') = '' then raise exception 'reason_required'; end if;
  select * into pr from products where id = p_product;
  insert into stock_moves (product_id, qty, unit_cost, kind, note, by_user) values (p_product, p_qty, pr.avg_cost, 'adjust', trim(p_note), u.id);
  perform notify(partner_ids(), 'stock', 'تسوية مخزن: ' || pr.name, (case when p_qty > 0 then '+' else '' end) || p_qty || ' ' || pr.unit || ' — ' || p_note, 'stock', p_product);
  return jsonb_build_object('ok', true, 'qty', stock_qty(p_product));
end $$;

create or replace function product_moves(p_id bigint) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('qty', m.qty, 'kind', m.kind, 'unit_cost', round(m.unit_cost, 2), 'note', m.note, 'at', m.at, 'by', b.name,
      'ref', case m.ref_type when 'installation' then (select code from installations where id = m.ref_id) when 'invoice' then (select s.name from purchase_invoices v join suppliers s on s.id = v.supplier_id where v.id = m.ref_id) end,
      'after', (select sum(x.qty) from stock_moves x where x.product_id = m.product_id and x.id <= m.id)) order by m.id desc)
    from stock_moves m left join app_users b on b.id = m.by_user where m.product_id = p_id), '[]');
end $$;

-- What a job uses, from the catalog. Devices bring their kit with them.
create or replace function installation_items_set(p_id bigint, p_items jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sell'); i installations; it jsonb;
begin
  select * into i from installations where id = p_id for update;
  if not found or not (can(u, 'manage') or i.sales_id is not distinct from u.id) then raise exception 'not_found'; end if;
  if i.collected_at is not null and i.stock_done_at is not null then raise exception 'locked_after_collection'; end if;
  -- after «اتركبت» the list can still be corrected by management until collection: the stock is put back and taken again
  if i.stock_done_at is not null then
    if not can(u, 'manage') and not can(u, 'stock') then raise exception 'not_allowed:items' using errcode = '42501'; end if;
    perform stock_return(p_id);
  end if;
  delete from installation_items where installation_id = p_id;
  for it in select * from jsonb_array_elements(coalesce(p_items, '[]')) loop
    if coalesce((it->>'qty')::numeric, 0) > 0 then
      insert into installation_items (installation_id, product_id, qty) values (p_id, (it->>'product_id')::bigint, (it->>'qty')::numeric);
    end if;
  end loop;
  perform log_event(p_id, 'items_set', jsonb_build_object('items', p_items));
  if i.collected_at is not null or i.status = 'installed' then perform stock_deduct(p_id); end if;   -- already installed: the stock leaves now
  return jsonb_build_object('ok', true);
end $$;

-- Puts back whatever a job took from the stock (cancelled, or its list corrected).
create or replace function stock_return(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
begin
  insert into stock_moves (product_id, qty, unit_cost, kind, ref_type, ref_id, by_user)
  select product_id, -sum(qty), round(sum(qty * unit_cost) / nullif(sum(qty), 0), 2), 'return', 'installation', p_id, auth.uid()
  from stock_moves where ref_type = 'installation' and ref_id = p_id group by product_id having sum(qty) <> 0;
  update installations set stock_done_at = null, cost_snapshot = null where id = p_id;
end $$;

-- Once, when the job is marked installed (or at full collection if that came first): devices, their kits and the extras leave the stock,
-- and the job's cost is fixed at today's average cost.
-- (Redefined in 29_stock.sql with Youssef's review: the core holes decide the duct and the reducer.)
create or replace function stock_deduct(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare i installations; it record; k record; cost numeric := 0; short text[] := '{}'; q numeric;
begin
  select * into i from installations where id = p_id for update;
  if i.stock_done_at is not null or not exists (select 1 from installation_items where installation_id = p_id) then return; end if;
  -- a name that came from the quotes and was never received into the stock is not counted (a service like «فتحة كور», or a device not tracked yet)
  for it in select x.product_id, x.qty, p.avg_cost, p.kind, p.name from installation_items x join products p on p.id = x.product_id where x.installation_id = p_id
      and (not p.from_quote or exists (select 1 from stock_moves sm where sm.product_id = p.id and sm.kind in ('opening', 'purchase', 'adjust', 'count'))) loop
    insert into stock_moves (product_id, qty, unit_cost, kind, ref_type, ref_id, by_user) values (it.product_id, -it.qty, it.avg_cost, 'install', 'installation', p_id, auth.uid());
    cost := cost + it.qty * it.avg_cost;
    for k in select kp.part_id, kp.qty * it.qty q2, p.avg_cost from kit_parts kp join products p on p.id = kp.part_id where kp.device_id = it.product_id loop
      insert into stock_moves (product_id, qty, unit_cost, kind, ref_type, ref_id, by_user) values (k.part_id, -k.q2, k.avg_cost, 'install', 'installation', p_id, auth.uid());
      cost := cost + k.q2 * k.avg_cost;
    end loop;
  end loop;
  update installations set cost_snapshot = round(cost, 2), stock_done_at = now() where id = p_id;
  select array_agg(p.name || ' (' || stock_qty(p.id) || ')') into short from products p
    where stock_qty(p.id) < 0 and exists (select 1 from stock_moves m where m.product_id = p.id and m.ref_type = 'installation' and m.ref_id = p_id);
  if cardinality(short) > 0 then
    perform notify(key_ids(array['owner', 'youssef']) || mgmt_ids(), 'stock_short', 'نقص في المخزن بعد ' || i.code, array_to_string(short, '، '), 'stock', null);
  end if;
end $$;

-- ───────────── suppliers ─────────────
create or replace function supplier_debt(p_id bigint) returns numeric language sql stable security definer set search_path = public as $$
  select s.opening_balance + coalesce((select sum(total) from purchase_invoices where supplier_id = s.id), 0)
       - coalesce((select sum(amount) from supplier_payments where supplier_id = s.id), 0)
  from suppliers s where s.id = p_id
$$;
create or replace function request_paid(p_id bigint) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0) from supplier_payments where request_id = p_id
$$;

create or replace function suppliers_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money');
begin
  return jsonb_build_object('total_debt', (select coalesce(sum(supplier_debt(id)), 0) from suppliers),
    'items', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'phone', s.phone, 'debt', supplier_debt(s.id),
        'last', (select max(invoice_date) from purchase_invoices where supplier_id = s.id),
        'open_requests', (select count(*) from supplier_pay_requests r where r.supplier_id = s.id and r.status in ('pending', 'approved'))) order by supplier_debt(s.id) desc, s.name), '[]')
      from suppliers s where s.active));
end $$;

create or replace function supplier_get(p_id bigint) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money'); s suppliers;
begin
  select * into s from suppliers where id = p_id;
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object('id', s.id, 'name', s.name, 'phone', s.phone, 'notes', s.notes, 'opening', s.opening_balance, 'debt', supplier_debt(s.id),
    'invoices', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'number', v.number, 'date', v.invoice_date, 'total', v.total, 'paid_now', v.paid_now, 'note', v.note, 'by', b.name,
        'lines', (select coalesce(jsonb_agg(jsonb_build_object('name', p.name, 'qty', l.qty, 'unit_cost', l.unit_cost, 'unit', p.unit)), '[]') from purchase_lines l join products p on p.id = l.product_id where l.invoice_id = v.id))
        order by v.invoice_date desc, v.id desc), '[]') from purchase_invoices v join app_users b on b.id = v.by_user where v.supplier_id = s.id),
    'payments', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'amount', p.amount, 'account', coalesce(a.label, 'تعديل يدوي'), 'by', b.name, 'at', p.at, 'reference', p.reference) order by p.at desc), '[]')
      from supplier_payments p left join cash_accounts a on a.id = p.account_id join app_users b on b.id = p.by_user where p.supplier_id = s.id),
    -- for Mana's "already paid": money that went out as an ordinary expense and was really this supplier's
    'expenses', case when can(u, 'owner') then (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'amount', e.amount, 'description', e.description, 'category', e.category,
        'account', a.label, 'by', b.name, 'at', e.at, 'named', position(s.name in e.description) > 0) order by position(s.name in e.description) > 0 desc, e.at desc), '[]')
      from (select * from expenses x where x.source = 'manual' and x.at > now() - interval '60 days' and x.movement_id is not null
        and not exists (select 1 from corrections c where c.movement_id = x.movement_id) order by x.at desc limit 40) e
      join cash_accounts a on a.id = e.account_id join app_users b on b.id = e.by_user) end,
    'requests', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'amount', r.amount, 'approved', r.approved_amount, 'paid', request_paid(r.id),
        'remaining', greatest(coalesce(r.approved_amount, r.amount) - request_paid(r.id), 0), 'status', r.status, 'note', r.note, 'by', b.name, 'at', r.created_at) order by r.created_at desc), '[]')
      from supplier_pay_requests r join app_users b on b.id = r.requested_by where r.supplier_id = s.id));
end $$;

create or replace function supplier_save(p_id bigint, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock'); sid bigint := p_id;
begin
  if coalesce(trim(p->>'name'), '') = '' then raise exception 'name_required'; end if;
  if sid is null then
    insert into suppliers (name, phone, notes, opening_balance, created_by) values (trim(p->>'name'), nullif(p->>'phone', ''), nullif(p->>'notes', ''),
      coalesce(nullif(p->>'opening_balance', '')::numeric, 0), u.id) returning id into sid;
  else
    update suppliers set name = trim(p->>'name'), phone = nullif(p->>'phone', ''), notes = nullif(p->>'notes', '') where id = sid;
    -- only the owner fixes what we owed on day one; the audit log keeps the old figure
    if can(u, 'owner') and nullif(p->>'opening_balance', '') is not null then
      update suppliers set opening_balance = (p->>'opening_balance')::numeric where id = sid and opening_balance is distinct from (p->>'opening_balance')::numeric;
      if found then perform notify(partner_ids(), 'supplier', 'اتعدل الرصيد السابق للمورد ' || trim(p->>'name'), money_txt((p->>'opening_balance')::numeric) || ' جنيه', 'supplier', sid); end if;
    end if;
  end if;
  return jsonb_build_object('id', sid);
end $$;

-- A purchase invoice: goods in at cost. On credit it adds to what we owe; paid now it comes out of the payer's custody.
create or replace function invoice_add(p_supplier bigint, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me(); vid bigint; tot numeric := 0; l jsonb; paid boolean := coalesce((p->>'paid_now')::boolean, false); s suppliers; pid bigint; mid bigint;
begin
  if not (can(u, 'stock') or (paid and can(u, 'collect'))) then raise exception 'not_allowed:invoice' using errcode = '42501'; end if;
  select * into s from suppliers where id = p_supplier;
  if not found then raise exception 'not_found'; end if;
  if jsonb_typeof(p->'lines') = 'array' and jsonb_array_length(p->'lines') > 0 then
    select sum((x->>'qty')::numeric * (x->>'unit_cost')::numeric) into tot from jsonb_array_elements(p->'lines') x;
  else tot := coalesce(nullif(p->>'total', '')::numeric, 0); end if;
  if tot <= 0 then raise exception 'amount_required'; end if;
  insert into purchase_invoices (supplier_id, number, invoice_date, total, paid_now, note, by_user)
  values (p_supplier, nullif(p->>'number', ''), coalesce(nullif(p->>'date', '')::date, cairo_today()), round(tot, 2), paid, nullif(p->>'note', ''), u.id) returning id into vid;
  for l in select * from jsonb_array_elements(coalesce(p->'lines', '[]')) loop
    insert into purchase_lines (invoice_id, product_id, qty, unit_cost) values (vid, (l->>'product_id')::bigint, (l->>'qty')::numeric, (l->>'unit_cost')::numeric);
    perform stock_in((l->>'product_id')::bigint, (l->>'qty')::numeric, (l->>'unit_cost')::numeric, 'purchase', 'invoice', vid, u.id);
  end loop;
  if paid then
    perform my_account(u, (p->>'account_id')::bigint);
    insert into supplier_payments (supplier_id, invoice_id, amount, account_id, reference, by_user) values (p_supplier, vid, round(tot, 2), (p->>'account_id')::bigint, 'فاتورة كاش', u.id) returning id into pid;
    insert into cash_movements (account_id, amount, kind, ref_type, ref_id, by_user) values ((p->>'account_id')::bigint, -round(tot, 2), 'supplier_payment', 'supplier_payment', pid, u.id) returning id into mid;
  end if;
  perform notify(partner_ids(), 'invoice', 'فاتورة ' || case when paid then 'كاش' else 'آجل' end || ' من ' || s.name, money_txt(tot) || ' جنيه — ' || u.name ||
    case when paid then '' else '. المديونية بقت ' || money_txt(supplier_debt(p_supplier)) end, 'supplier', p_supplier);
  return jsonb_build_object('id', vid, 'total', round(tot, 2));
end $$;

create or replace function pay_request_create(p_supplier bigint, p_amount numeric, p_note text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); rid bigint; s suppliers;
begin
  select * into s from suppliers where id = p_supplier;
  if not found then raise exception 'not_found'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'amount_required'; end if;
  insert into supplier_pay_requests (supplier_id, amount, note, requested_by, status, approved_amount, decided_by, decided_at)
  values (p_supplier, p_amount, nullif(trim(p_note), ''), u.id, case when can(u, 'owner') then 'approved' else 'pending' end,
    case when can(u, 'owner') then p_amount end, case when can(u, 'owner') then u.id end, case when can(u, 'owner') then now() end) returning id into rid;
  perform notify(partner_ids(), 'supplier_request', case when can(u, 'owner') then 'سداد معتمد للمورد ' else 'طلب سداد للمورد ' end || s.name,
    money_txt(p_amount) || ' جنيه — ' || u.name || case when can(u, 'owner') then '. محمد أو إبراهيم ينفذ.' else '. مستني موافقة مانا.' end, 'supplier', p_supplier);
  return jsonb_build_object('id', rid);
end $$;

create or replace function pay_request_decide(p_id bigint, p_approve boolean, p_amount numeric default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); r supplier_pay_requests;
begin
  select * into r from supplier_pay_requests where id = p_id for update;
  if r.status <> 'pending' then raise exception 'already_decided'; end if;
  update supplier_pay_requests set status = case when p_approve then 'approved' else 'rejected' end, approved_amount = case when p_approve then coalesce(p_amount, r.amount) end,
    decided_by = u.id, decided_at = now() where id = p_id;
  perform notify(partner_ids(), 'supplier_request', case when p_approve then 'اتوافق على سداد ' else 'اترفض سداد ' end || money_txt(coalesce(p_amount, r.amount)) || ' جنيه',
    (select name from suppliers where id = r.supplier_id), 'supplier', r.supplier_id);
  return jsonb_build_object('ok', true);
end $$;

-- Paying an approved request, in one go or in parts, from one custody or two. The same part is never paid twice.
create or replace function pay_request_execute(p_id bigint, p_amount numeric, p_account bigint, p_reference text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('collect'); r supplier_pay_requests; a cash_accounts := my_account(u, p_account); rem numeric; pid bigint;
begin
  select * into r from supplier_pay_requests where id = p_id for update;
  if r.status <> 'approved' then raise exception 'bad_state'; end if;
  rem := r.approved_amount - request_paid(p_id);
  if coalesce(p_amount, 0) <= 0 then raise exception 'amount_required'; end if;
  if p_amount > rem then raise exception 'more_than_remaining'; end if;
  insert into supplier_payments (supplier_id, request_id, amount, account_id, reference, by_user) values (r.supplier_id, p_id, p_amount, a.id, nullif(trim(p_reference), ''), u.id) returning id into pid;
  insert into cash_movements (account_id, amount, kind, ref_type, ref_id, by_user) values (a.id, -p_amount, 'supplier_payment', 'supplier_payment', pid, u.id);
  if request_paid(p_id) >= r.approved_amount then update supplier_pay_requests set status = 'done' where id = p_id; end if;
  perform notify(partner_ids(), 'supplier_paid', u.name || ' سدّد ' || money_txt(p_amount) || ' جنيه لـ ' || (select name from suppliers where id = r.supplier_id),
    'من ' || a.label || case when rem - p_amount > 0 then '. باقي ' || money_txt(rem - p_amount) || ' من الطلب' else '. الطلب اكتمل' end, 'supplier', r.supplier_id);
  return jsonb_build_object('ok', true, 'remaining', rem - p_amount);
end $$;

-- Mana marks part of an approved request as already paid. Either the money went out earlier as an ordinary expense
-- (it becomes this supplier's payment: off the expenses and the profit, the custody not charged twice), or it was settled
-- outside the app (taken off the debt with his reason, no custody moved).
create or replace function pay_request_settle(p_id bigint, p_amount numeric default null, p_expense bigint default null, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); r supplier_pay_requests; e expenses; s suppliers; rem numeric; amt numeric; pid bigint;
begin
  select * into r from supplier_pay_requests where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if r.status <> 'approved' then raise exception 'bad_state'; end if;
  select * into s from suppliers where id = r.supplier_id;
  rem := r.approved_amount - request_paid(p_id);
  if p_expense is not null then
    select * into e from expenses where id = p_expense for update;
    if not found then raise exception 'not_found'; end if;
    if e.source <> 'manual' or e.movement_id is null or exists (select 1 from corrections c where c.movement_id = e.movement_id) then raise exception 'bad_state'; end if;
    amt := e.amount;
    if amt > rem then raise exception 'more_than_remaining'; end if;
    insert into supplier_payments (supplier_id, request_id, amount, account_id, reference, movement_id, by_user, at)
    values (r.supplier_id, p_id, amt, e.account_id, 'كان متسجل مصروف: ' || e.description, e.movement_id, e.by_user, e.at) returning id into pid;
    update cash_movements set kind = 'supplier_payment', ref_type = 'supplier_payment', ref_id = pid where id = e.movement_id;
    update notifications set ref_type = 'supplier', ref_id = r.supplier_id where ref_type = 'expense' and ref_id = e.id;
    perform set_config('seven.owner_delete', 'on', true);
    delete from expenses where id = e.id;
    perform set_config('seven.owner_delete', 'off', true);
  else
    amt := p_amount;
    if coalesce(amt, 0) <= 0 then raise exception 'amount_required'; end if;
    if amt > rem then raise exception 'more_than_remaining'; end if;
    if coalesce(trim(p_note), '') = '' then raise exception 'reason_required'; end if;
    insert into supplier_payments (supplier_id, request_id, amount, account_id, reference, by_user)
    values (r.supplier_id, p_id, amt, null, 'تعديل يدوي — ' || trim(p_note), u.id) returning id into pid;
  end if;
  if request_paid(p_id) >= r.approved_amount then update supplier_pay_requests set status = 'done' where id = p_id; end if;
  perform notify(partner_ids(), 'supplier_paid', u.name || ' سجّل ' || money_txt(amt) || ' جنيه اتدفعوا لـ ' || s.name,
    case when p_expense is not null then 'كانوا متسجلين مصروف «' || e.description || '» واتحولوا سداد. ' else 'تعديل يدوي: ' || trim(p_note) || '. ' end
    || 'المديونية بقت ' || money_txt(supplier_debt(r.supplier_id)), 'supplier', r.supplier_id);
  return jsonb_build_object('ok', true, 'amount', amt, 'debt', supplier_debt(r.supplier_id));
end $$;

create or replace function pay_request_close(p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner');
begin
  update supplier_pay_requests set status = 'closed', approved_amount = request_paid(p_id) where id = p_id and status = 'approved';
  if not found then raise exception 'bad_state'; end if;
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── profit ─────────────
create or replace function job_transport_cost(i installations) returns numeric language sql stable security definer set search_path = public as $$
  select case when i.region = 'inside' then coalesce((setting('costs', '{"transport_inside": 900}')->>'transport_inside')::numeric, 900)
    else coalesce(i.transport_cost, nullif(i.transport_amount, 0), 0) end
$$;

create or replace function finance_summary(f date, t date, u app_users) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb; inv jsonb := stock_value(); cash numeric; debt numeric; other numeric; cons numeric := consumables_used(f, t);
begin
  select jsonb_build_object('sales', coalesce(sum(paid), 0), 'count', count(*), 'cost', coalesce(sum(cost), 0), 'transport', coalesce(sum(tr), 0),
      'profit', coalesce(sum(paid - coalesce(cost, 0) - tr), 0), 'no_cost', count(*) filter (where cost is null))
    into r from (select (inst_money(i.id)->>'paid')::numeric paid, i.cost_snapshot cost, job_transport_cost(i) tr
      from installations i where i.collected_at is not null and not i.off_system and (i.collected_at at time zone 'Africa/Cairo')::date between f and t) x;
  select coalesce(sum(acc_balance(id)), 0) into cash from cash_accounts where active and kind = 'operating';
  select coalesce(sum(supplier_debt(id)), 0) into debt from suppliers;
  select coalesce(sum(amount), 0) into other from other_income where received_on between f and t;
  return r || jsonb_build_object(
    'margin', case when (r->>'sales')::numeric > 0 then round((r->>'profit')::numeric / (r->>'sales')::numeric * 100, 1) end,
    'job_profit', r->'profit', 'other_income', other, 'consumables', cons, 'profit', (r->>'profit')::numeric + other - cons,
    'expenses', (select coalesce(sum(expense_effective(e)), 0) from expenses e where e.spent_on between f and t),
    'stock', inv, 'supplier_debt', debt, 'operating_total', cash + (inv->>'value')::numeric);
end $$;

-- How many things are waiting for this person on the accounts side (the badge on «الحسابات»).
create or replace function money_todo(u app_users) returns int language sql stable security definer set search_path = public as $$
  select (select count(*) from transfers t join cash_accounts a on a.id = t.to_account where t.status = 'pending' and a.holder_id = u.id)::int
    + (select count(*) from reserve_requests r where r.status = 'pending' and u.partner_key is not null and not exists (select 1 from reserve_votes v where v.request_id = r.id and v.partner_key = u.partner_key))::int
    + (select count(*) from reserve_requests r join cash_accounts a on a.id = r.account_id where r.status = 'approved' and a.holder_id = u.id)::int
    + case when can(u, 'owner') then (select count(*) from corrections where status = 'pending')::int + (select count(*) from supplier_pay_requests where status = 'pending')::int else 0 end
    + case when can(u, 'collect') then (select count(*) from supplier_pay_requests where status = 'approved')::int
        + (select count(*) from installations i where i.status <> 'cancelled' and coalesce(i.deposit_claim, 0) > (inst_money(i.id)->>'deposit')::numeric)::int
        + (select count(*) from obligation_dues d join obligations o on o.id = d.obligation_id where d.status = 'open' and o.status = 'active' and d.due_on <= cairo_today())::int else 0 end
$$;

-- ───────────── the weekly closing, Friday to Thursday ─────────────
create or replace function week_row(p_start date) returns weeks language plpgsql security definer set search_path = public as $$
declare w weeks; s date := week_start_of(p_start);
begin
  insert into weeks (starts_on, ends_on) values (s, s + 6) on conflict (starts_on) do nothing;
  select * into w from weeks where starts_on = s;
  return w;
end $$;

create or replace function week_summary(w weeks) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare fin jsonb := finance_summary(w.starts_on, w.ends_on, null); inv jsonb := stock_value();
begin
  return jsonb_build_object(
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'label', a.label, 'holder', h.name, 'holder_key', h.partner_key, 'book', acc_balance(a.id),
        'count', (select jsonb_build_object('id', c.id, 'book', c.book, 'actual', c.actual, 'diff', c.actual - c.book, 'status', c.status) from week_counts c where c.week_id = w.id and c.account_id = a.id))
        order by h.name, a.id), '[]') from cash_accounts a join app_users h on h.id = a.holder_id where a.active and a.kind = 'operating'),
    'cash', (select coalesce(sum(acc_balance(id)), 0) from cash_accounts where active and kind = 'operating'),
    'reserve', coalesce(acc_balance(reserve_account()), 0),
    'sales', fin->'sales', 'jobs', fin->'count', 'cost', fin->'cost', 'transport', fin->'transport', 'profit', fin->'profit', 'margin', fin->'margin', 'no_cost', fin->'no_cost',
    'job_profit', fin->'job_profit', 'other_income', fin->'other_income', 'consumables', fin->'consumables',
    'expenses', fin->'expenses',
    'expenses_by_category', (select coalesce(jsonb_agg(jsonb_build_object('category', c, 'total', s) order by s desc), '[]') from (
        select e.category c, sum(expense_effective(e)) s from expenses e where e.spent_on between w.starts_on and w.ends_on group by e.category) q),
    'net', (fin->>'profit')::numeric - (fin->>'expenses')::numeric,
    'stock_value', inv->'value', 'stock_negative', inv->'negative',
    'supplier_debt', fin->'supplier_debt',
    'tech_due', (select coalesce(sum(greatest(tech_remaining(t.id, w.starts_on), 0)), 0) from technicians t),
    'tech_list', (select coalesce(jsonb_agg(jsonb_build_object('name', t.name, 'amount', tech_remaining(t.id, w.starts_on)) order by t.name), '[]') from technicians t where tech_remaining(t.id, w.starts_on) <> 0),
    'sales_list', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'amount', (sales_month_stats(s.id, month_of(w.ends_on))->>'remaining')::numeric) order by s.name), '[]')
       from app_users s where s.role = 'sales' and s.active and (sales_month_stats(s.id, month_of(w.ends_on))->>'remaining')::numeric <> 0),
    'supplier_list', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'amount', supplier_debt(x.id)) order by supplier_debt(x.id) desc), '[]') from suppliers x where supplier_debt(x.id) <> 0),
    'dues_list', (select coalesce(jsonb_agg(jsonb_build_object('name', o.name, 'due_on', d.due_on, 'amount', d.amount - due_paid(d.id)) order by d.due_on), '[]')
       from obligation_dues d join obligations o on o.id = d.obligation_id where d.status = 'open' and o.status = 'active' and d.due_on <= w.ends_on and d.amount - due_paid(d.id) > 0),
    'sales_due', (select coalesce(sum(greatest((sales_month_stats(s.id, month_of(w.ends_on))->>'remaining')::numeric, 0)), 0) from app_users s where s.role = 'sales' and s.active),
    'dues', (select coalesce(sum(greatest(d.amount - due_paid(d.id), 0)), 0) from obligation_dues d join obligations o on o.id = d.obligation_id where d.status = 'open' and o.status = 'active' and d.due_on <= w.ends_on),
    'pending_transfers', (select coalesce(sum(amount), 0) from transfers where status = 'pending'),
    'pending_corrections', (select count(*) from corrections where status = 'pending'),
    'partners', (select jsonb_agg(jsonb_build_object('key', k, 'name', partner_name(k), 'balance', (select coalesce(sum(amount), 0) from partner_entries where partner_key = k))) from unnest(array['abdelrahman', 'mohamed', 'ibrahim', 'youssef']) k));
end $$;

create or replace function week_get(p_start date default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('see_money'); w weeks := week_row(coalesce(p_start, cairo_today())); s jsonb;
begin
  perform dues_refresh();
  s := case when w.status = 'closed' and w.snapshot is not null then w.snapshot else week_summary(w) end;
  return jsonb_build_object('id', w.id, 'starts_on', w.starts_on, 'ends_on', w.ends_on, 'status', w.status, 'distributable', w.distributable, 'note', w.note,
    'closed_by', (select name from app_users where id = w.closed_by), 'closed_at', w.closed_at, 'is_current', w.starts_on = week_start_of(cairo_today()),
    'shares', (select coalesce(jsonb_agg(jsonb_build_object('name', partner_name(e.partner_key), 'amount', e.amount)), '[]') from partner_entries e where e.week_id = w.id and e.kind = 'profit_share'),
    'reserve_request', (select jsonb_build_object('id', r.id, 'amount', r.amount, 'status', r.status) from reserve_requests r where r.week_id = w.id and r.kind <> 'profit' order by id desc limit 1),
    'plan', (select jsonb_build_object('id', r.id, 'status', r.status, 'to_reserve', r.amount,
        'shares', (select jsonb_agg(jsonb_build_object('key', key, 'name', partner_name(key), 'amount', value::numeric) order by array_position(array['abdelrahman', 'mohamed', 'ibrahim', 'youssef'], key)) from jsonb_each_text(r.shares)),
        'votes', (select coalesce(jsonb_object_agg(v.partner_key, v.approve), '{}') from reserve_votes v where v.request_id = r.id),
        'approvals', (select count(*) from reserve_votes v where v.request_id = r.id and v.approve),
        'can_vote', r.status = 'pending' and can(u, 'partner') and not exists (select 1 from reserve_votes v where v.request_id = r.id and v.partner_key = u.partner_key))
      from reserve_requests r where r.week_id = w.id and r.kind = 'profit' order by r.id desc limit 1),
    'debt_now', (select coalesce(sum(supplier_debt(id)), 0) from suppliers),
    'blocked', case when (s->>'supplier_debt')::numeric > 0 then 'debts' end) || jsonb_build_object('summary', s);
end $$;

create or replace function weeks_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('starts_on', w.starts_on, 'ends_on', w.ends_on, 'status', w.status,
      'net', coalesce(w.snapshot->'net', '0'::jsonb), 'sales', coalesce(w.snapshot->'sales', '0'::jsonb), 'closed_at', w.closed_at) order by w.starts_on desc)
    from weeks w), '[]');
end $$;

-- The real count of each custody, against what the books say.
create or replace function week_count(p_start date, p_account bigint, p_actual numeric) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('see_money'); w weeks := week_row(p_start); a cash_accounts;
begin
  if w.status = 'closed' then raise exception 'week_closed'; end if;
  select * into a from cash_accounts where id = p_account and kind = 'operating';
  if not found or not (a.holder_id = u.id or can(u, 'owner')) then raise exception 'not_your_account' using errcode = '42501'; end if;
  if p_actual is null then raise exception 'amount_required'; end if;
  if exists (select 1 from week_counts where week_id = w.id and account_id = p_account and status <> 'counted') then raise exception 'already_decided'; end if;
  insert into week_counts (week_id, account_id, book, actual, by_user) values (w.id, p_account, acc_balance(p_account), p_actual, u.id)
  on conflict (week_id, account_id) do update set book = excluded.book, actual = excluded.actual, by_user = excluded.by_user, at = now();
  return jsonb_build_object('ok', true, 'diff', p_actual - acc_balance(p_account));
end $$;

-- A shortage is charged to the holder's own account; a surplus stays with the company and waits for the reserve vote.
create or replace function week_settle_count(p_count bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); c week_counts; a cash_accounts; diff numeric; mid bigint; k text;
begin
  select * into c from week_counts where id = p_count for update;
  if c.status <> 'counted' then raise exception 'already_decided'; end if;
  select * into a from cash_accounts where id = c.account_id;
  select partner_key into k from app_users where id = a.holder_id;
  diff := c.actual - c.book;
  if diff = 0 then raise exception 'bad_amount'; end if;
  if diff < 0 then
    insert into cash_movements (account_id, amount, kind, ref_type, ref_id, note, by_user) values (a.id, diff, 'shortage', 'week_count', c.id, 'عجز جرد', u.id) returning id into mid;
    insert into partner_entries (partner_key, kind, amount, note, movement_id, week_id, by_user) values (k, 'shortage', diff, 'عجز في ' || a.label, mid, c.week_id, u.id);
    update week_counts set status = 'charged' where id = p_count;
    perform notify(partner_ids(), 'shortage', 'عجز ' || money_txt(-diff) || ' جنيه في ' || a.label, 'اتخصم من حساب ' || partner_name(k) || ' الشخصي', 'week', c.week_id);
  else
    insert into cash_movements (account_id, amount, kind, ref_type, ref_id, note, by_user) values (a.id, diff, 'surplus', 'week_count', c.id, 'فائض جرد', u.id);
    update week_counts set status = 'surplus_kept' where id = p_count;
    perform notify(partner_ids(), 'surplus', 'فائض ' || money_txt(diff) || ' جنيه في ' || a.label, 'فلوس شركة مش لحد؛ راجعوا مصدرها وحوّلوها للاحتياطي بموافقة الأربعة', 'week', c.week_id);
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- Closing: the owner sets what can be shared, gives each partner his share (never more than allowed) and what goes to the reserve.
create or replace function week_close(p_start date, p_distributable numeric, p_shares jsonb, p_to_reserve numeric, p_reserve_account bigint, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); w weeks := week_row(p_start); s jsonb; total numeric := 0; k text; amt numeric;
begin
  if w.status = 'closed' then raise exception 'week_closed'; end if;
  if w.ends_on > cairo_today() then raise exception 'week_not_over'; end if;
  s := week_summary(w);
  select coalesce(sum(value::numeric), 0) into total from jsonb_each_text(coalesce(p_shares, '{}'));
  if total > 0 and (s->>'supplier_debt')::numeric > 0 then raise exception 'debts_first'; end if;
  if total + coalesce(p_to_reserve, 0) > coalesce(p_distributable, 0) then raise exception 'more_than_distributable'; end if;
  update weeks set status = 'closed', snapshot = s, distributable = p_distributable, note = p_note, closed_by = u.id, closed_at = now() where id = w.id;
  if total > 0 then
    perform profit_propose(w.id, p_shares, p_to_reserve, p_reserve_account, p_distributable);
  elsif coalesce(p_to_reserve, 0) > 0 then
    perform reserve_request_create('deposit', p_to_reserve, 'من تقفيل أسبوع ' || to_char(w.starts_on, 'DD/MM') || ' — ' || to_char(w.ends_on, 'DD/MM'), p_reserve_account, w.id);
  end if;
  perform notify(partner_ids(), 'week', 'اتقفل أسبوع ' || to_char(w.starts_on, 'DD/MM') || ' — ' || to_char(w.ends_on, 'DD/MM'),
    'صافي التشغيل ' || money_txt((s->>'net')::numeric) || ' جنيه' || case when total > 0 then '، واقتراح توزيع ' || money_txt(total) || ' مستني موافقة الأربعة' else '' end, 'week', w.id);
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── sales team ─────────────
create or replace function sales_rules() returns jsonb language sql stable security definer set search_path = public as $$
  select '{"shift_start": "11:00", "shift_end": "19:00", "break_minutes": 30, "commission_rate": 0.01, "unlock_share": 0.5,
    "grace_minutes": 10, "major_minutes": 30, "minor_warnings": 2, "major_warnings": 1, "minor_day": 0.25, "major_day": 0.5,
    "commission_steps": [5, 10, 50], "steps_from": 4, "day_divisor": 30}'::jsonb || setting('sales_rules', '{}')
$$;
create or replace function cairo_now() returns timestamp language sql stable as $$ select now() at time zone 'Africa/Cairo' $$;

create or replace function sales_month_stats(p_user uuid, p_month date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb := sales_rules(); m date := month_of(p_month); target numeric; achieved numeric; deals int; base numeric; bonus numeric; ded numeric; paid numeric;
  unlocked boolean; comm numeric; att jsonb; late jsonb; late_day numeric; comm_cut numeric; op_ach numeric; op_deals int; op_paid numeric;
begin
  select coalesce(t.target, 0), coalesce(t.opening_achieved, 0), coalesce(t.opening_deals, 0), coalesce(t.opening_paid, 0) into target, op_ach, op_deals, op_paid
    from (select 1) x left join sales_targets t on t.user_id = p_user and t.month = m;
  select coalesce(sum((inst_money(i.id)->>'paid')::numeric), 0), count(*) into achieved, deals from installations i
    where i.sales_id = p_user and i.collected_at is not null and month_of((i.collected_at at time zone 'Africa/Cairo')::date) = m;
  -- what he had already done this month before the system started counts the same, and so does outside money put on his name
  achieved := achieved + op_ach + (select coalesce(sum(o.amount), 0) from other_income o where o.sales_id = p_user and month_of(o.received_on) = m);
  deals := deals + op_deals;
  select coalesce((select base_salary from sales_profiles where user_id = p_user), 0) into base;
  select coalesce(sum(amount) filter (where kind = 'bonus'), 0), coalesce(sum(amount) filter (where kind = 'deduction'), 0) into bonus, ded
    from sales_adjustments where user_id = p_user and month = m and not cancelled;
  select coalesce(sum(expense_effective(e)), 0) + op_paid into paid from expenses e where e.source = 'salary' and e.link_user = p_user and month_of(e.spent_on) = m;
  -- the commission opens only past half the month's target, then it is on everything collected that month
  unlocked := target > 0 and achieved > target * (r->>'unlock_share')::numeric;
  comm := case when unlocked then round(achieved * (r->>'commission_rate')::numeric, 2) else 0 end;
  select jsonb_build_object('cases', count(*), 'warnings', count(*) filter (where warning), 'days', coalesce(sum(day_fraction) filter (where not waived), 0),
      'commission_pct', least(100, coalesce(sum(commission_pct) filter (where not waived), 0)), 'investigation', bool_or(investigation and not waived),
      'open_meetings', count(*) filter (where meeting_at is null))
    into late from late_cases where user_id = p_user and month_of(day) = m;
  late_day := round(base / (r->>'day_divisor')::numeric * (late->>'days')::numeric, 2);
  comm_cut := round(comm * (late->>'commission_pct')::numeric / 100, 2);
  late := late || jsonb_build_object('day_amount', late_day, 'commission_amount', comm_cut, 'day_rate', round(base / (r->>'day_divisor')::numeric, 2));
  select jsonb_build_object('days', count(*) filter (where status = 'work' and check_in is not null), 'off', count(*) filter (where status = 'off'),
      'late_days', count(*) filter (where late_minutes > 0), 'late_minutes', coalesce(sum(late_minutes), 0), 'break_minutes', coalesce(sum(break_minutes), 0),
      'early_days', count(*) filter (where early_minutes > 0))
    into att from attendance where user_id = p_user and month_of(day) = m;
  return jsonb_build_object('month', m, 'target', target, 'achieved', achieved, 'deals', deals,
    'opening', jsonb_build_object('achieved', op_ach, 'deals', op_deals, 'paid', op_paid),
    'quotes', (select count(*) from quotes q where q.sales_id = p_user and month_of((q.created_at at time zone 'Africa/Cairo')::date) = m),
    'quotes_won', (select count(*) from quotes q where q.sales_id = p_user and q.installation_id is not null and month_of((q.created_at at time zone 'Africa/Cairo')::date) = m),
    'pct', case when target > 0 then round(achieved / target * 100, 1) end,
    'unlock_at', round(target * (r->>'unlock_share')::numeric, 2), 'unlocked', unlocked, 'commission', comm,
    'missed', case when not unlocked then round(achieved * (r->>'commission_rate')::numeric, 2) else 0 end,
    'base', base, 'bonus', bonus, 'deductions', ded, 'late', late, 'salary', base + comm + bonus - ded - late_day - comm_cut, 'paid', paid,
    'remaining', base + comm + bonus - ded - late_day - comm_cut - paid, 'attendance', att);
end $$;

create or replace function att_today(p_user uuid) returns attendance language sql stable security definer set search_path = public as $$
  select * from attendance where user_id = p_user and day = cairo_today()
$$;

-- What a lateness costs, by the rules agreed: counted again from the start of every month.
create or replace function late_apply(p_user uuid, p_day date, p_minutes int) returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb := sales_rules(); c late_cases; lvl text; n int; ln int; warn boolean; frac numeric; pct numeric := 0; steps jsonb := r->'commission_steps';
  from_n int := (r->>'steps_from')::int; who text := (select name from app_users where id = p_user); msg text;
begin
  if p_minutes <= (r->>'grace_minutes')::int or exists (select 1 from late_cases where user_id = p_user and day = p_day) then return null; end if;
  lvl := case when p_minutes >= (r->>'major_minutes')::int then 'major' else 'minor' end;
  select count(*) + 1 into n from late_cases where user_id = p_user and month_of(day) = month_of(p_day);
  select count(*) + 1 into ln from late_cases where user_id = p_user and month_of(day) = month_of(p_day) and level = lvl;
  warn := ln <= case lvl when 'major' then (r->>'major_warnings')::int else (r->>'minor_warnings')::int end;
  frac := case when warn then 0 when lvl = 'major' then (r->>'major_day')::numeric else (r->>'minor_day')::numeric end;
  if n >= from_n then pct := (steps->>least(n - from_n, jsonb_array_length(steps) - 1))::numeric; end if;
  insert into late_cases (user_id, day, minutes, level, nth, level_nth, warning, day_fraction, commission_pct, investigation)
  values (p_user, p_day, p_minutes, lvl, n, ln, warn, frac, pct, n >= from_n + jsonb_array_length(steps) - 1) returning * into c;
  msg := late_text(c);
  perform notify(key_ids(array['owner', 'mohamed']), 'late', who || ' اتأخر ' || p_minutes || ' دقيقة', msg || ' — محتاج 1-to-1 meeting', 'late', c.id);
  perform notify(array[p_user], 'late', 'اتسجل عليك تأخير ' || p_minutes || ' دقيقة', msg, 'late', c.id);
  if c.investigation then
    perform notify(partner_ids(), 'late', 'investigation: ' || who, 'المرة ' || n || ' تأخير الشهر ده — اتحول للإدارة', 'late', c.id);
  end if;
  return jsonb_build_object('id', c.id, 'text', msg, 'warning', c.warning);
end $$;

create or replace function late_text(c late_cases) returns text language sql stable as $$
  select 'المرة ' || c.nth || ' الشهر ده: ' ||
    concat_ws(' + ', case when c.warning then 'تنبيه' end, case when c.day_fraction = 0.25 then 'خصم ربع يوم' when c.day_fraction = 0.5 then 'خصم نص يوم'
      when c.day_fraction > 0 then 'خصم ' || c.day_fraction || ' يوم' end,
      case when c.commission_pct > 0 then 'خصم ' || rtrim(rtrim(c.commission_pct::text, '0'), '.') || '% من الكوميشن' end,
      case when c.investigation then 'investigation للإدارة' end)
$$;

create or replace function late_list(p_user uuid, p_month date) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'day', c.day, 'minutes', c.minutes, 'level', c.level, 'nth', c.nth, 'text', late_text(c),
      'warning', c.warning, 'day_fraction', c.day_fraction, 'commission_pct', c.commission_pct, 'investigation', c.investigation,
      'meeting', case when c.meeting_at is not null then jsonb_build_object('notes', c.meeting_notes, 'by', (select name from app_users where id = c.meeting_by), 'at', c.meeting_at) end,
      'waived', c.waived, 'waive_reason', c.waive_reason,
      'pending', exists (select 1 from remove_requests r where r.kind = 'late' and r.ref_id = c.id and r.status = 'pending')) order by c.day desc), '[]')
  from late_cases c where c.user_id = p_user and month_of(c.day) = month_of(p_month)
$$;

-- The 1-to-1 meeting: closed only by writing what was agreed.
create or replace function late_meeting(p_case bigint, p_notes text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); c late_cases;
begin
  if coalesce(trim(p_notes), '') = '' then raise exception 'reason_required'; end if;
  update late_cases set meeting_notes = trim(p_notes), meeting_by = u.id, meeting_at = now() where id = p_case and meeting_at is null returning * into c;
  if not found then raise exception 'bad_state'; end if;
  perform notify(array[c.user_id], 'late', 'اتسجل الـ 1-to-1 meeting', trim(p_notes), 'late', c.id);
  return jsonb_build_object('ok', true);
end $$;

-- Only the owner can drop what a case costs (a real excuse); the case stays on record.
create or replace function late_waive(p_case bigint, p_reason text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); c late_cases;
begin
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  update late_cases set waived = true, waived_by = u.id, waive_reason = trim(p_reason) where id = p_case and not waived returning * into c;
  if not found then raise exception 'bad_state'; end if;
  perform notify(array[c.user_id], 'late', 'اتلغى خصم التأخير بتاع ' || to_char(c.day, 'DD/MM'), trim(p_reason), 'late', c.id);
  return jsonb_build_object('ok', true);
end $$;

create or replace function att_check_in() returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('is_sales'); r jsonb := sales_rules(); late int; a attendance := att_today(u.id);
begin
  if a.check_in is not null then raise exception 'already_in'; end if;
  if a.status = 'off' then raise exception 'day_off'; end if;
  late := greatest(0, floor(extract(epoch from (cairo_now() - (cairo_today() + (r->>'shift_start')::time))) / 60))::int;
  insert into attendance (user_id, day, check_in, late_minutes) values (u.id, cairo_today(), now(), late)
  on conflict (user_id, day) do update set check_in = now(), late_minutes = late;
  return jsonb_build_object('ok', true, 'late', late, 'case', late_apply(u.id, cairo_today(), late));
end $$;

create or replace function att_check_out() returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('is_sales'); a attendance := att_today(u.id);
begin
  if a.check_in is null or a.check_out is not null then raise exception 'bad_state'; end if;
  update attendance set check_out = now(), break_start = null,
    break_minutes = break_minutes + case when break_start is not null then floor(extract(epoch from now() - break_start) / 60)::int else 0 end,
    early_minutes = greatest(0, ceil(extract(epoch from ((cairo_today() + (sales_rules()->>'shift_end')::time) - cairo_now())) / 60))::int
  where id = a.id returning * into a;
  if a.early_minutes > 0 then
    perform notify(key_ids(array['owner', 'mohamed']), 'late', u.name || ' قفل بدري ' || a.early_minutes || ' دقيقة', 'قفل الساعة ' || to_char(cairo_now(), 'HH24:MI') || ' والشيفت لحد ' || (sales_rules()->>'shift_end'), 'sales', null);
  end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function att_break(p_start boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('is_sales'); a attendance := att_today(u.id); mins int; lim int := (sales_rules()->>'break_minutes')::int;
begin
  if a.check_in is null or a.check_out is not null then raise exception 'bad_state'; end if;
  if p_start then
    if a.break_start is not null then raise exception 'bad_state'; end if;
    update attendance set break_start = now() where id = a.id;
  else
    if a.break_start is null then raise exception 'bad_state'; end if;
    mins := a.break_minutes + floor(extract(epoch from now() - a.break_start) / 60)::int;
    update attendance set break_start = null, break_minutes = mins where id = a.id;
    if mins > lim then perform notify(key_ids(array['mohamed']), 'late', u.name || ' البريك ' || mins || ' دقيقة', 'الحد ' || lim || ' دقيقة', 'sales', null); end if;
  end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function att_set_off(p_user uuid, p_day date, p_off boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager');
begin
  insert into attendance (user_id, day, status) values (p_user, p_day, case when p_off then 'off' else 'work' end)
  on conflict (user_id, day) do update set status = excluded.status;
  return jsonb_build_object('ok', true);
end $$;

-- The day's numbers, typed by the salesperson (or Mohamed): WhatsApp chats and quotes counted at the start and end of the day.
create or replace function daily_save(p_user uuid, p_day date, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me(); who uuid := coalesce(p_user, u.id); d date := coalesce(p_day, cairo_today());
begin
  if who <> u.id then perform must('sales_manager');
  elsif not can(u, 'is_sales') then raise exception 'not_allowed:daily' using errcode = '42501';
  elsif d < cairo_today() - 1 or d > cairo_today() then raise exception 'not_allowed:old_day' using errcode = '42501'; end if;
  insert into sales_daily (user_id, day, chats_start, chats_end, quotes_start, quotes_end, calls, visits, followups, pending, lost, note, updated_by)
  values (who, d, (p->>'chats_start')::int, (p->>'chats_end')::int, (p->>'quotes_start')::int, (p->>'quotes_end')::int, (p->>'calls')::int, (p->>'visits')::int,
    (p->>'followups')::int, (p->>'pending')::int, (p->>'lost')::int, nullif(p->>'note', ''), u.id)
  on conflict (user_id, day) do update set chats_start = excluded.chats_start, chats_end = excluded.chats_end, quotes_start = excluded.quotes_start, quotes_end = excluded.quotes_end,
    calls = excluded.calls, visits = excluded.visits, followups = excluded.followups, pending = excluded.pending, lost = excluded.lost, note = excluded.note,
    updated_by = u.id, updated_at = now();
  return jsonb_build_object('ok', true);
end $$;

create or replace function daily_rows(p_user uuid, f date, t date) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('day', d.day, 'chats', d.chats_end - d.chats_start, 'quotes', d.quotes_end - d.quotes_start,
      'chats_start', d.chats_start, 'chats_end', d.chats_end, 'quotes_start', d.quotes_start, 'quotes_end', d.quotes_end,
      'calls', (select count(*) from calls k where k.sales_id = p_user and (k.started_at at time zone 'Africa/Cairo')::date = d.day), 'visits', d.visits,
      'followups', (select count(*) from calls k where k.sales_id = p_user and k.kind = 'followup' and (k.started_at at time zone 'Africa/Cairo')::date = d.day), 'pending', d.pending, 'lost', d.lost, 'note', d.note,
      'deals', (select count(*) from installations i where i.sales_id = p_user and (i.created_at at time zone 'Africa/Cairo')::date = d.day and i.status <> 'cancelled'),
      'app_quotes', (select count(*) from quotes q where q.sales_id = p_user and (q.created_at at time zone 'Africa/Cairo')::date = d.day)) order by d.day desc), '[]')
  from sales_daily d where d.user_id = p_user and d.day between f and t
$$;

create or replace function att_rows(p_user uuid, f date, t date) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('day', a.day, 'status', a.status, 'in', a.check_in, 'out', a.check_out, 'late', a.late_minutes,
      'break', a.break_minutes, 'on_break', a.break_start is not null, 'early', a.early_minutes) order by a.day desc), '[]')
  from attendance a where a.user_id = p_user and a.day between f and t
$$;

create or replace function sales_me(p_month date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('is_sales'); m date := month_of(coalesce(p_month, cairo_today())); a attendance := att_today(u.id);
begin
  return jsonb_build_object('stats', sales_month_stats(u.id, m), 'rules', sales_rules(), 'shift', shift_json(u.id, cairo_today()),
    'today', jsonb_build_object('day', cairo_today(), 'status', a.status, 'in', a.check_in, 'out', a.check_out, 'late', a.late_minutes, 'break', a.break_minutes,
      'on_break', a.break_start is not null, 'break_since', a.break_start),
    'daily', daily_rows(u.id, cairo_today() - 6, cairo_today()), 'late_cases', late_list(u.id, m),
    'attendance', att_rows(u.id, m, (m + interval '1 month' - interval '1 day')::date));
end $$;

create or replace function sales_team(p_month date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money'); m date := month_of(coalesce(p_month, cairo_today()));
begin
  return jsonb_build_object('month', m, 'can_edit', can(u, 'sales_manager'),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'stats', sales_month_stats(s.id, m),
        'today', (select jsonb_build_object('status', a.status, 'in', a.check_in, 'out', a.check_out, 'late', a.late_minutes, 'on_break', a.break_start is not null)
          from attendance a where a.user_id = s.id and a.day = cairo_today()),
        'today_log', (select jsonb_build_object('chats', d.chats_end - d.chats_start, 'quotes', d.quotes_end - d.quotes_start, 'calls', (select count(*) from calls k where k.sales_id = s.id and (k.started_at at time zone 'Africa/Cairo')::date = cairo_today())) from sales_daily d where d.user_id = s.id and d.day = cairo_today()))
        order by s.name), '[]') from app_users s where s.role = 'sales' and s.active));
end $$;

create or replace function sales_person(p_user uuid, p_month date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money'); m date := month_of(coalesce(p_month, cairo_today())); e date := (month_of(coalesce(p_month, cairo_today())) + interval '1 month' - interval '1 day')::date;
begin
  return jsonb_build_object('id', p_user, 'name', (select name from app_users where id = p_user), 'month', m, 'can_edit', can(u, 'sales_manager'),
    'stats', sales_month_stats(p_user, m), 'daily', daily_rows(p_user, m, e), 'attendance', att_rows(p_user, m, e), 'late_cases', late_list(p_user, m), 'is_owner', can(u, 'owner'),
    'adjustments', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'kind', a.kind, 'amount', a.amount, 'note', a.note, 'by', b.name, 'at', a.at, 'cancelled', a.cancelled, 'cancel_reason', a.cancel_reason,
        'pending', exists (select 1 from remove_requests r where r.kind = 'deduction' and r.ref_id = a.id and r.status = 'pending')) order by a.at desc), '[]')
      from sales_adjustments a join app_users b on b.id = a.by_user where a.user_id = p_user and a.month = m),
    'can_pay', can(u, 'collect') or can(u, 'owner'), 'can_advance', can(u, 'sales_manager'),
    'payments', (select coalesce(jsonb_agg(jsonb_build_object('amount', expense_effective(x), 'account', ac.label, 'by', b.name, 'at', x.at,
        'kind', case when x.category = 'سلف سيلز' then 'advance' else 'pay' end, 'note', x.description) order by x.at desc), '[]')
      from expenses x join cash_accounts ac on ac.id = x.account_id join app_users b on b.id = x.by_user where x.source = 'salary' and x.link_user = p_user and month_of(x.spent_on) = m),
    'base', (select base_salary from sales_profiles where user_id = p_user));
end $$;

create or replace function sales_profile_set(p_user uuid, p_base numeric, p_month date, p_target numeric) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager');
begin
  if not exists (select 1 from app_users where id = p_user and role = 'sales') then raise exception 'not_found'; end if;
  if p_base is not null then insert into sales_profiles (user_id, base_salary) values (p_user, p_base) on conflict (user_id) do update set base_salary = excluded.base_salary; end if;
  if p_target is not null then insert into sales_targets (user_id, month, target) values (p_user, month_of(coalesce(p_month, cairo_today())), p_target)
    on conflict (user_id, month) do update set target = excluded.target; end if;
  return jsonb_build_object('ok', true);
end $$;

-- The system started mid-month: what each salesperson had already collected, closed and been paid this month.
create or replace function sales_opening_set(p_user uuid, p_month date, p_achieved numeric, p_deals int, p_paid numeric) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); m date := month_of(coalesce(p_month, cairo_today()));
begin
  if not exists (select 1 from app_users where id = p_user and role = 'sales') then raise exception 'not_found'; end if;
  if coalesce(p_achieved, 0) < 0 or coalesce(p_deals, 0) < 0 or coalesce(p_paid, 0) < 0 then raise exception 'bad_state'; end if;
  insert into sales_targets (user_id, month, opening_achieved, opening_deals, opening_paid) values (p_user, m, coalesce(p_achieved, 0), coalesce(p_deals, 0), coalesce(p_paid, 0))
  on conflict (user_id, month) do update set opening_achieved = excluded.opening_achieved, opening_deals = excluded.opening_deals, opening_paid = excluded.opening_paid;
  perform notify(partner_ids(), 'sales', 'رصيد افتتاحي لـ ' || (select name from app_users where id = p_user) || ' — ' || to_char(m, 'MM/YYYY'),
    'محقق ' || money_txt(coalesce(p_achieved, 0)) || '، ' || coalesce(p_deals, 0) || ' تركيبة، اتصرفله ' || money_txt(coalesce(p_paid, 0)) || ' — ' || u.name, 'sales', null);
  return jsonb_build_object('ok', true);
end $$;

create or replace function sales_adjust(p_user uuid, p_month date, p_kind text, p_amount numeric, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager');
begin
  if p_kind not in ('deduction', 'bonus') then raise exception 'bad_state'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'amount_required'; end if;
  if coalesce(trim(p_note), '') = '' then raise exception 'reason_required'; end if;
  insert into sales_adjustments (user_id, month, kind, amount, note, by_user) values (p_user, month_of(coalesce(p_month, cairo_today())), p_kind, p_amount, trim(p_note), u.id);
  perform notify(array[p_user], 'salary', case p_kind when 'bonus' then 'مكافأة ' else 'خصم ' end || money_txt(p_amount) || ' جنيه', trim(p_note), 'sales', null);
  return jsonb_build_object('ok', true);
end $$;

-- Paying a salary: whoever actually pays chooses his own account; it becomes an expense for the month it belongs to.
create or replace function sales_pay(p_user uuid, p_month date, p_amount numeric, p_account bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me(); m date := month_of(coalesce(p_month, cairo_today())); n text;
begin
  if not (can(u, 'collect') or can(u, 'owner')) then raise exception 'not_allowed:collect' using errcode = '42501'; end if;
  select name into n from app_users where id = p_user and role = 'sales';
  if n is null then raise exception 'not_found'; end if;
  perform pay_account(u, p_account);
  perform expense_insert(u.id, p_account, p_amount, 'مرتبات سيلز', 'مرتب ' || n || ' — شهر ' || to_char(m, 'MM/YYYY'), m, 'employee', null, p_user, 'salary', true);
  perform notify(array[p_user], 'salary', 'اتصرف لك ' || money_txt(p_amount) || ' جنيه', 'مرتب شهر ' || to_char(m, 'MM/YYYY'), 'sales', null);
  return jsonb_build_object('ok', true);
end $$;

-- An advance to a salesperson: Mohamed from his own custody, or Mana recording which custody it left.
-- It is part of this month's pay, so it comes off what is left of his salary straight away.
create or replace function sales_advance(p_user uuid, p_amount numeric, p_account bigint, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); n text; m date := month_of(cairo_today());
begin
  select name into n from app_users where id = p_user and role = 'sales' and active;
  if n is null then raise exception 'not_found'; end if;
  perform pay_account(u, p_account);
  perform expense_insert(u.id, p_account, p_amount, 'سلف سيلز', 'سلفة ' || n || coalesce(' — ' || nullif(trim(p_note), ''), ''), cairo_today(), 'employee', null, p_user, 'salary', true);
  perform notify(array[p_user], 'salary', 'اتصرفلك سلفة ' || money_txt(p_amount) || ' جنيه', 'هتتخصم من مرتب شهر ' || to_char(m, 'MM/YYYY'), 'sales', null);
  return jsonb_build_object('ok', true, 'remaining', (sales_month_stats(p_user, m)->>'remaining')::numeric);
end $$;

create or replace function pay_accounts() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := me();
begin
  if not (can(u, 'collect') or can(u, 'owner')) then raise exception 'not_allowed:collect' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'label', a.label, 'method', a.method, 'balance', acc_balance(a.id)) order by a.holder_id = u.id desc, a.id)
    from cash_accounts a where a.active and a.kind = 'operating' and (a.holder_id = u.id or can(u, 'owner'))), '[]');
end $$;

-- ───────────── technicians ─────────────
create or replace function tech_wage(p_tech bigint, p_week date) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select daily_wage from tech_week_wages where tech_id = p_tech and week_start = p_week), (select daily_wage from technicians where id = p_tech))
$$;
create or replace function tech_gross(p_tech bigint, p_week date) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum((case when d.status = 'present' then 1 else 0 end + d.overtime - d.deduction) * tech_wage(p_tech, p_week)), 0)
  from tech_days d where d.tech_id = p_tech and d.day between p_week and p_week + 6
$$;
-- What is still owed for a week, carrying everything before it: a negative balance moves to the next week by itself.
create or replace function tech_remaining(p_tech bigint, p_week date) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select opening_balance from technicians where id = p_tech), 0)
       + coalesce((select sum(tech_gross(p_tech, w)) from (select distinct week_start_of(day) w from tech_days where tech_id = p_tech and day <= p_week + 6) x), 0)
       - coalesce((select sum(amount) from tech_money where tech_id = p_tech and week_start <= p_week), 0)
$$;

create or replace function tech_week(p_start date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money'); w date := week_start_of(coalesce(p_start, cairo_today())); can_edit boolean := can(u, 'techs');
begin
  return jsonb_build_object('starts_on', w, 'ends_on', w + 6, 'can_edit', can_edit, 'can_pay', can(u, 'collect') or can(u, 'owner'),
    'closed', exists (select 1 from weeks where starts_on = w and status = 'closed'),
    'days', (select jsonb_agg(to_char(w + g, 'YYYY-MM-DD') order by g) from generate_series(0, 6) g),
    'techs', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'phone', t.phone, 'active', t.active, 'opening', t.opening_balance,
        'wage', tech_wage(t.id, w), 'gross', tech_gross(t.id, w),
        'carried', tech_remaining(t.id, w - 7),
        'advances', (select coalesce(sum(amount), 0) from tech_money where tech_id = t.id and week_start = w and kind = 'advance'),
        'paid', (select coalesce(sum(amount), 0) from tech_money where tech_id = t.id and week_start = w and kind = 'pay'),
        'remaining', tech_remaining(t.id, w),
        'cells', case when can_edit then (select coalesce(jsonb_object_agg(to_char(d.day, 'YYYY-MM-DD'), jsonb_build_object('s', d.status, 'o', d.overtime, 'd', d.deduction, 'n', d.note)), '{}')
          from tech_days d where d.tech_id = t.id and d.day between w and w + 6) end,
        'days', case when can_edit then (select count(*) from tech_days d where d.tech_id = t.id and d.day between w and w + 6 and d.status = 'present') end,
        'unset', case when can_edit then greatest(0, (least(w + 6, cairo_today()) - w + 1) - (select count(*) from tech_days d where d.tech_id = t.id and d.day between w and least(w + 6, cairo_today()) and d.status is not null)) end)
        order by t.active desc, t.name), '[]')
      from technicians t where t.active or exists (select 1 from tech_days d where d.tech_id = t.id and d.day between w and w + 6)));
end $$;

-- One technician: his week day by day with dates, the week's summary, and the weeks before it.
create or replace function tech_detail(p_tech bigint, p_start date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('techs'); t technicians; w date := week_start_of(coalesce(p_start, cairo_today()));
begin
  select * into t from technicians where id = p_tech;
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object('id', t.id, 'name', t.name, 'phone', t.phone, 'daily_wage', t.daily_wage, 'active', t.active, 'opening', t.opening_balance,
    'starts_on', w, 'ends_on', w + 6, 'wage', tech_wage(t.id, w), 'can_pay', can(u, 'collect') or can(u, 'owner'),
    'closed', exists (select 1 from weeks where starts_on = w and status = 'closed'),
    'days', (select jsonb_agg(jsonb_build_object('day', g::date, 'status', d.status, 'overtime', coalesce(d.overtime, 0), 'deduction', coalesce(d.deduction, 0), 'note', d.note,
        'earned', (case when d.status = 'present' then 1 else 0 end + coalesce(d.overtime, 0) - coalesce(d.deduction, 0)) * tech_wage(t.id, w),
        'future', g::date > cairo_today()) order by g)
      from generate_series(w, w + 6, interval '1 day') g left join tech_days d on d.tech_id = t.id and d.day = g::date),
    'summary', (select jsonb_build_object('present', count(*) filter (where status = 'present'), 'absent', count(*) filter (where status = 'absent'),
        'unpaid', count(*) filter (where status = 'unpaid'), 'overtime', coalesce(sum(overtime), 0), 'deduction', coalesce(sum(deduction), 0))
      from tech_days where tech_id = t.id and day between w and w + 6),
    'gross', tech_gross(t.id, w), 'carried', tech_remaining(t.id, w - 7), 'remaining', tech_remaining(t.id, w),
    'money', (select coalesce(jsonb_agg(jsonb_build_object('kind', m.kind, 'amount', m.amount, 'by', b.name, 'at', m.at, 'day', e.spent_on) order by m.at), '[]')
      from tech_money m join app_users b on b.id = m.by_user left join expenses e on e.id = m.expense_id where m.tech_id = t.id and m.week_start = w),
    'history', (select coalesce(jsonb_agg(jsonb_build_object('starts_on', x.w, 'gross', tech_gross(t.id, x.w),
        'advances', (select coalesce(sum(amount), 0) from tech_money where tech_id = t.id and week_start = x.w and kind = 'advance'),
        'paid', (select coalesce(sum(amount), 0) from tech_money where tech_id = t.id and week_start = x.w and kind = 'pay'),
        'remaining', tech_remaining(t.id, x.w), 'days', (select count(*) from tech_days where tech_id = t.id and day between x.w and x.w + 6 and status = 'present')) order by x.w desc), '[]')
      from (select distinct week_start_of(day) w from tech_days where tech_id = t.id and day < w
            union select week_start from tech_money where tech_id = t.id and week_start < w order by 1 desc limit 12) x));
end $$;

create or replace function tech_save(p_id bigint, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('techs'); tid bigint := p_id;
begin
  if coalesce(trim(p->>'name'), '') = '' or (p->>'daily_wage') is null then raise exception 'name_amount_required'; end if;
  if tid is null then
    insert into technicians (name, phone, daily_wage, opening_balance) values (trim(p->>'name'), nullif(p->>'phone', ''), (p->>'daily_wage')::numeric,
      coalesce(nullif(p->>'opening_balance', '')::numeric, 0)) returning id into tid;
  else
    update technicians set name = trim(p->>'name'), phone = nullif(p->>'phone', ''), daily_wage = (p->>'daily_wage')::numeric,
      active = coalesce((p->>'active')::boolean, active) where id = tid;
    -- what we owed him before the system (or he owed us); every change reaches the partners
    if nullif(p->>'opening_balance', '') is not null then
      update technicians set opening_balance = (p->>'opening_balance')::numeric where id = tid and opening_balance <> (p->>'opening_balance')::numeric;
      if found then perform notify(partner_ids(), 'tech', 'رصيد سابق للفني ' || trim(p->>'name'), money_txt((p->>'opening_balance')::numeric) || ' جنيه — ' || u.name, 'tech', tid); end if;
    end if;
  end if;
  return jsonb_build_object('id', tid);
end $$;

create or replace function tech_day_set(p_tech bigint, p_day date, p_status text, p_overtime numeric, p_deduction numeric, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('techs'); w date := week_start_of(p_day);
begin
  if exists (select 1 from weeks where starts_on = w and status = 'closed') and not can(u, 'owner') then raise exception 'week_closed'; end if;
  -- the wage of that week is fixed the first time the week is touched
  insert into tech_week_wages (tech_id, week_start, daily_wage) select p_tech, w, daily_wage from technicians where id = p_tech on conflict do nothing;
  insert into tech_days (tech_id, day, status, overtime, deduction, note, updated_by)
  values (p_tech, p_day, nullif(p_status, ''), coalesce(p_overtime, 0), coalesce(p_deduction, 0), nullif(trim(p_note), ''), u.id)
  on conflict (tech_id, day) do update set status = excluded.status, overtime = excluded.overtime, deduction = excluded.deduction, note = excluded.note, updated_by = u.id, updated_at = now();
  return jsonb_build_object('ok', true, 'gross', tech_gross(p_tech, w));
end $$;

-- An advance is real money the technician received that day; it comes out of the payer's custody at once and off his week.
create or replace function tech_money_add(p_tech bigint, p_kind text, p_day date, p_amount numeric, p_account bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := me(); t technicians; w date := week_start_of(coalesce(p_day, cairo_today())); eid bigint;
begin
  if not (can(u, 'collect') or can(u, 'owner')) then raise exception 'not_allowed:collect' using errcode = '42501'; end if;
  select * into t from technicians where id = p_tech;
  if not found then raise exception 'not_found'; end if;
  if p_kind not in ('advance', 'pay') then raise exception 'bad_state'; end if;
  perform pay_account(u, p_account);
  eid := expense_insert(u.id, p_account, p_amount, case p_kind when 'advance' then 'سلف فنيين' else 'يوميات فنيين' end,
    case p_kind when 'advance' then 'سلفة ' else 'قبض أسبوع ' || to_char(w, 'DD/MM') || ' — ' end || t.name,
    case p_kind when 'advance' then coalesce(p_day, cairo_today()) else w + 6 end, 'technician', t.id, null, case p_kind when 'advance' then 'tech_advance' else 'tech_pay' end, true);
  insert into tech_money (tech_id, week_start, kind, amount, expense_id, by_user) values (p_tech, w, p_kind, p_amount, eid, u.id);
  return jsonb_build_object('ok', true, 'remaining', tech_remaining(p_tech, w));
end $$;

create or replace function collections_recent(p_from date default null, p_to date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money'); f date := coalesce(p_from, cairo_today() - 13); t date := coalesce(p_to, cairo_today());
begin
  return jsonb_build_object('total', (select coalesce(sum(case when c.kind = 'refund' then -c.amount else c.amount end), 0) from collections c where (c.at at time zone 'Africa/Cairo')::date between f and t)
      + (select coalesce(sum(amount), 0) from other_income where received_on between f and t),
    'items', (select coalesce(jsonb_agg(x order by x->>'at' desc), '[]') from (
      select jsonb_build_object('id', c.id, 'kind', c.kind, 'amount', case when c.kind = 'refund' then -c.amount else c.amount end, 'at', c.at,
        'by', b.name, 'account', a.label, 'code', i.code, 'customer', i.customer_name, 'installation_id', i.id) x
      from collections c join installations i on i.id = c.installation_id join app_users b on b.id = c.by_user join cash_accounts a on a.id = c.account_id
      where (c.at at time zone 'Africa/Cairo')::date between f and t
      union all
      select jsonb_build_object('id', o.id, 'kind', 'other', 'other_kind', income_kind_name(o.kind), 'amount', o.amount, 'at', o.at, 'by', b.name, 'account', a.label,
        'customer', o.source, 'note', o.note, 'movement_id', o.movement_id, 'sales_id', o.sales_id, 'sales', (select name from app_users where id = o.sales_id))
      from other_income o join app_users b on b.id = o.by_user join cash_accounts a on a.id = o.account_id where o.received_on between f and t) q));
end $$;

-- ───────────── quotes made inside the app ─────────────
-- Recorded the moment the PDF is downloaded or sent; it counts on the salesperson's page.
create or replace function quote_log(p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sell'); q quotes; v_sig text := md5(coalesce(p->>'kind', '') || '|' || coalesce(p->>'customer', '') || '|' || coalesce(p->>'phone', '') || '|' || coalesce(p->>'total', '') || '|' || coalesce((p->'items')::text, ''));
begin
  if coalesce(p->>'kind', '') not in ('simple', '3d') then raise exception 'bad_state'; end if;
  select * into q from quotes where sales_id = u.id and quotes.sig = v_sig and created_at > now() - interval '12 hours';
  if found then return jsonb_build_object('id', q.id, 'code', q.code, 'again', true); end if;
  insert into quotes (kind, sales_id, customer_name, customer_phone, total, items, sig)
  values (p->>'kind', u.id, nullif(trim(p->>'customer'), ''), nullif(norm_phone(p->>'phone'), ''), coalesce((p->>'total')::numeric, 0), coalesce(p->'items', '[]'), v_sig)
  returning * into q;
  return jsonb_build_object('id', q.id, 'code', q.code, 'again', false, 'revision', q.revision);
end $$;

-- The quotes page: whose quotes, which tool, with or without a phone number, and which days.
-- p: { q, sales, kind ('simple'|'3d'), phone ('yes'|'no'), from, to }. Counts follow the person, the days and the search.
create or replace function quotes_page(p jsonb) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sell'); allp boolean := can(u, 'manage'); s text := lower(coalesce(trim(p->>'q'), ''));
  f date := coalesce(nullif(p->>'from', '')::date, cairo_today() - 6); t date := coalesce(nullif(p->>'to', '')::date, cairo_today());
  who uuid := case when allp then nullif(p->>'sales', '')::uuid else u.id end; k text := nullif(p->>'kind', ''); ph text := nullif(p->>'phone', '');
begin
  return (with base as (
      select q.* from quotes q where (who is null or q.sales_id = who)
        and (q.created_at at time zone 'Africa/Cairo')::date between f and t
        and (s = '' or lower(coalesce(q.customer_name, '') || coalesce(q.customer_phone, '') || q.code) like '%' || s || '%')),
    shown as (select * from base b where (k is null or b.kind = k) and (ph is null or (ph = 'yes') = (b.customer_id is not null)) order by b.created_at desc limit 300)
    select jsonb_build_object('from', f, 'to', t, 'all', allp,
      'people', case when allp then (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name) order by a.role <> 'sales', a.name), '[]')
          from app_users a where a.active and (a.role = 'sales' or exists (select 1 from quotes q where q.sales_id = a.id))) end,
      'counts', (select jsonb_build_object('all', count(*), 'with_phone', count(*) filter (where customer_id is not null), 'no_phone', count(*) filter (where customer_id is null),
          'simple', count(*) filter (where kind = 'simple'), 'd3', count(*) filter (where kind = '3d'), 'jobs', count(*) filter (where installation_id is not null),
          'called', count(*) filter (where customer_id is not null and (called_at is not null or revision))) from base),
      'items', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'code', x.code, 'kind', x.kind, 'customer', x.customer_name, 'phone', x.customer_phone, 'total', x.total,
          'items', x.items, 'sales', b.name, 'at', x.created_at, 'day', (x.created_at at time zone 'Africa/Cairo')::date,
          'installation_id', x.installation_id, 'installation', i.code, 'installation_status', i.status,
          'has_phone', x.customer_id is not null, 'called', x.called_at is not null or x.revision, 'revision', x.revision, 'customer_id', x.customer_id, 'customer_status', c.status) order by x.created_at desc), '[]')
        from shown x join app_users b on b.id = x.sales_id left join installations i on i.id = x.installation_id left join customers c on c.id = x.customer_id)));
end $$;

create or replace function quotes_list(p_q text default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sell'); s text := lower(coalesce(trim(p_q), ''));
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'code', q.code, 'kind', q.kind, 'customer', q.customer_name, 'phone', q.customer_phone, 'total', q.total,
      'items', q.items, 'sales', b.name, 'at', q.created_at, 'installation_id', q.installation_id, 'installation', i.code, 'installation_status', i.status) order by q.created_at desc)
    from (select * from quotes where (can(u, 'manage') or sales_id = u.id)
            and (s = '' or lower(coalesce(customer_name, '') || coalesce(customer_phone, '') || code) like '%' || s || '%') order by created_at desc limit 200) q
    join app_users b on b.id = q.sales_id left join installations i on i.id = q.installation_id), '[]');
end $$;

create or replace function quote_link(p_quote bigint, p_installation bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sell'); q quotes; i installations;
begin
  select * into q from quotes where id = p_quote;
  select * into i from installations where id = p_installation;
  if q.id is null or i.id is null or not (can(u, 'manage') or (q.sales_id = u.id and i.sales_id = u.id)) then raise exception 'not_found'; end if;
  update quotes set installation_id = p_installation where id = p_quote;
  update installations set quote_ref = q.code, quote_sent = true where id = p_installation and coalesce(quote_ref, '') = '';
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── reminders, run when anyone opens the app (and daily by the server if pg_cron is on) ─────────────
create or replace function reminders_run() returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me(); mins int := coalesce((setting('reminders', '{}')->>'transfer_minutes')::int, 60); t record; n int := 0; last date;
begin
  perform crm_sweep();
  for t in select tr.*, a2.holder_id rcv from transfers tr join cash_accounts a2 on a2.id = tr.to_account
    where tr.status = 'pending' and now() - coalesce(tr.reminded_at, tr.created_at) > make_interval(mins => mins) loop
    perform notify(array[t.rcv], 'transfer_in', 'لسه مستني تأكيدك: تحويل ' || money_txt(t.amount) || ' جنيه', 'اضغط «استلمت» لو وصلك', 'transfer', t.id);
    perform notify(array[t.by_user], 'transfer_out', 'التحويل لسه ما اتأكدش', money_txt(t.amount) || ' جنيه', 'transfer', t.id);
    update transfers set reminded_at = now() where id = t.id; n := n + 1;
  end loop;
  last := nullif(setting('reminders_day', '""') #>> '{}', '')::date;
  if last is distinct from cairo_today() then
    insert into settings (key, value) values ('reminders_day', to_jsonb(cairo_today()::text)) on conflict (key) do update set value = excluded.value;
    perform remind_open_tickets();
    perform dues_refresh();
    perform notify(mgmt_ids(), 'obligation', 'التزام مستحق: ' || o.name, money_txt(d.amount - due_paid(d.id)) || ' جنيه — ' || to_char(d.due_on, 'DD/MM'), 'obligation', d.id)
      from obligation_dues d join obligations o on o.id = d.obligation_id where d.status = 'open' and o.status = 'active' and d.due_on <= cairo_today();
  end if;
  -- The first of the month: last month's report is ready. In the afternoon, once.
  if extract(day from cairo_today()) = 1 and extract(hour from now() at time zone 'Africa/Cairo') between 12 and 20
    and coalesce(setting('report_told', '""') #>> '{}', '') <> to_char(cairo_today(), 'YYYY-MM') then
    perform notify(key_ids(array['owner']), 'report', 'ريبورت شهر ' || (array['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'])[extract(month from cairo_today() - 1)::int] || ' جاهز',
      'صدّره PDF أو انسخه وابعته لـ Claude، ونراجع الشهر سوا.', 'report', null);
    insert into settings (key, value) values ('report_told', to_jsonb(to_char(cairo_today(), 'YYYY-MM'))) on conflict (key) do update set value = excluded.value;
  end if;
  -- A week without a backup: remind the owner once, in the afternoon, not at night.
  if extract(hour from now() at time zone 'Africa/Cairo') between 12 and 20
    and coalesce((setting('backup')->>'at')::timestamptz, '-infinity') < now() - interval '7 days'
    and coalesce((setting('backup')->>'reminded')::timestamptz, '-infinity') < now() - interval '7 days' then
    perform notify(key_ids(array['owner']), 'backup', 'خد نسخة احتياطية من السيستم', 'بقالك أكتر من أسبوع من غير نسخة. من «المزيد» ← «نسخة احتياطية».', 'backup', null);
    insert into settings (key, value) values ('backup', setting('backup') || jsonb_build_object('reminded', now()))
      on conflict (key) do update set value = excluded.value;
  end if;
  return jsonb_build_object('transfers', n);
end $$;

-- Every new table keeps history and refuses deletes, like the first ones.
do $$ declare t text; begin
  foreach t in array array['expenses', 'transfers', 'reserve_requests', 'reserve_votes', 'corrections', 'partner_entries', 'obligations', 'suppliers', 'products',
    'purchase_invoices', 'supplier_pay_requests', 'supplier_payments', 'stock_moves', 'weeks', 'week_counts', 'sales_adjustments', 'technicians', 'tech_days', 'tech_money', 'attendance', 'sales_targets', 'sales_profiles', 'quotes', 'late_cases', 'other_income', 'company_openings'] loop
    execute format('create trigger audit_%1$s after insert or update or delete on %1$I for each row execute function audit_trigger()', t);
  end loop;
  foreach t in array array['expenses', 'transfers', 'reserve_requests', 'reserve_votes', 'corrections', 'partner_entries', 'suppliers', 'purchase_invoices', 'purchase_lines',
    'supplier_pay_requests', 'supplier_payments', 'stock_moves', 'weeks', 'week_counts', 'sales_adjustments', 'tech_money', 'attendance', 'sales_daily', 'quotes', 'late_cases', 'other_income'] loop
    execute format('create trigger keep_%1$s before delete on %1$I for each row execute function no_delete()', t);
  end loop;
end $$;


-- ===== 27_crm.sql =====
-- ───────────── customers, calls and follow-ups: a small CRM fed by the quotes ─────────────
-- Every quote with a phone number makes (or reopens) a customer card for the salesperson who made it.
-- Every quote must be called, every call must be answered for in the app, and the system plans the next call.

do $$ declare t text; begin
  foreach t in array array['customers', 'calls', 'crm_misses', 'quote_exceptions'] loop
    execute format('create trigger audit_%1$s after insert or update or delete on %1$I for each row execute function audit_trigger()', t);
    execute format('create trigger keep_%1$s before delete on %1$I for each row execute function no_delete()', t);
  end loop;
end $$;

-- ───────────── the rules, changeable from the settings like the lateness rules ─────────────
create or replace function crm_rules() returns jsonb language sql stable security definer set search_path = public as $$
  select '{"first_call_minutes": 60, "grace_minutes": 30, "block_at": 5, "no_answer_max": 5,
    "no_answer_steps": [{"h": 2}, {"d": 1}, {"d": 2}, {"d": 3}], "thinking_days": [1, 3, 7, 14, 30], "asked_max_days": 60}'::jsonb || setting('crm_rules', '{}')
$$;

-- The first moment at or after p_ts inside this salesperson's shift (skipping his days off).
create or replace function crm_open_at(p_ts timestamptz, p_user uuid) returns timestamptz language plpgsql stable security definer set search_path = public as $$
declare r jsonb := sales_rules(); s time := (r->>'shift_start')::time; e time := (r->>'shift_end')::time;
  l timestamp := p_ts at time zone 'Africa/Cairo'; d date := l::date; tm time := l::time; i int := 0;
begin
  if tm < s then tm := s; elsif tm >= e then d := d + 1; tm := s; end if;
  while i < 21 and exists (select 1 from attendance a where a.user_id = p_user and a.day = d and a.status = 'off') loop d := d + 1; tm := s; i := i + 1; end loop;
  return (d + tm) at time zone 'Africa/Cairo';
end $$;

-- p_minutes of shift time after p_from. If they don't fit before the shift ends, they all count from the next shift's start.
create or replace function crm_deadline(p_from timestamptz, p_minutes int, p_user uuid) returns timestamptz language plpgsql stable security definer set search_path = public as $$
declare r jsonb := sales_rules(); s time := (r->>'shift_start')::time; e time := (r->>'shift_end')::time; o timestamptz := crm_open_at(p_from, p_user); l timestamp;
begin
  l := o at time zone 'Africa/Cairo';
  if l + make_interval(mins => p_minutes) > l::date + e then o := crm_open_at(((l::date + 1) + s) at time zone 'Africa/Cairo', p_user); end if;
  return o + make_interval(mins => p_minutes);
end $$;

-- The next try after the n-th unanswered call: a couple of hours, then on following days at the other end of the shift.
create or replace function crm_plan_no_answer(n int, p_from timestamptz, p_user uuid) returns timestamptz language plpgsql stable security definer set search_path = public as $$
declare st jsonb := crm_rules()->'no_answer_steps'->(n - 1); r jsonb := sales_rules(); s time := (r->>'shift_start')::time; e time := (r->>'shift_end')::time;
  l timestamp := p_from at time zone 'Africa/Cairo'; other time;
begin
  if st is null then return null; end if;
  if st ? 'h' then return crm_open_at(p_from + make_interval(hours => (st->>'h')::int), p_user); end if;
  other := case when l::time < s + (e - s) / 2 then e - interval '2 hours' else s + interval '1 hour' end;
  return crm_open_at(((l::date + (st->>'d')::int) + other) at time zone 'Africa/Cairo', p_user);
end $$;

-- The next call after the k-th "still thinking": 1, 3, 7, 14, then 30 days, at the same time of day.
create or replace function crm_plan_thinking(k int, p_from timestamptz, p_user uuid) returns timestamptz language plpgsql stable security definer set search_path = public as $$
declare dd jsonb := crm_rules()->'thinking_days'->(k - 1); l timestamp := p_from at time zone 'Africa/Cairo'; r jsonb := sales_rules();
  tm time := least(greatest(l::time, (r->>'shift_start')::time), (r->>'shift_end')::time - interval '1 hour');   -- a call made after hours plans inside the shift
begin
  if dd is null then return null; end if;
  return crm_open_at(((l::date + (dd #>> '{}')::int) + tm) at time zone 'Africa/Cairo', p_user);
end $$;

-- ───────────── a quote makes the customer card ─────────────
create or replace function crm_on_quote() returns trigger language plpgsql security definer set search_path = public as $$
declare c customers; rev boolean := false; closed text[] := array['agreed', 'not_interested', 'no_answer', 'out_of_area', 'cancelled'];
begin
  if coalesce(new.customer_phone, '') !~ '^\d{7,}$' then
    -- a quote with no phone can never be followed up: Mana and Mohamed hear about it straight away
    if exists (select 1 from app_users where id = new.sales_id and role = 'sales') then
      perform notify(key_ids(array['owner', 'mohamed']), 'quote_no_phone', 'كوتيشن من غير رقم — ' || (select name from app_users where id = new.sales_id),
        coalesce(nullif(trim(new.customer_name), ''), 'من غير اسم') || ' — ' || to_char(coalesce(new.total, 0), 'FM999,999,990') || ' ج.م', 'quotes', null);
    end if;
    return new;
  end if;
  -- the same customer again: if the salesperson is already working on him (still in play or agreed, and a call in the last
  -- 30 days whether he answered or not, a call planned, or a first call still waiting), this quote is a revision. It joins
  -- his card as it stands, with no second call (Mana, Dec 2026). After a refusal, out of area, no answer in the end, or a
  -- month with nothing, a new quote reopens him as before.
  select * into c from customers where sales_id = new.sales_id and phone = new.customer_phone for update;
  if c.id is not null then
    rev := (c.status in ('new', 'thinking', 'agreed') and (c.next_at is not null
        or exists (select 1 from calls k where k.customer_id = c.id and k.started_at > now() - interval '30 days')))
      or exists (select 1 from quotes q where q.customer_id = c.id and q.call_due is not null and q.called_at is null);
  end if;
  insert into customers (sales_id, name, phone) values (new.sales_id, new.customer_name, new.customer_phone)
  on conflict (sales_id, phone) do update set name = coalesce(excluded.name, customers.name),
    status = case when not rev and customers.status = any(closed) then 'new' else customers.status end,
    no_answer = case when not rev and customers.status = any(closed) then 0 else customers.no_answer end,
    thinking = case when not rev and customers.status = any(closed) then 0 else customers.thinking end,
    close_note = case when not rev and customers.status = any(closed) then null else customers.close_note end
  returning * into c;
  new.customer_id := c.id;
  new.revision := rev;
  if rev or not exists (select 1 from app_users where id = new.sales_id and role = 'sales') then return new; end if;
  new.call_due := crm_deadline(coalesce(new.created_at, now()), (crm_rules()->>'first_call_minutes')::int, new.sales_id);
  return new;
end $$;
create trigger crm_quote_in before insert on quotes for each row execute function crm_on_quote();

create or replace function crm_after_quote() returns trigger language plpgsql security definer set search_path = public as $$
begin perform crm_block_check(new.sales_id); return new; end $$;
create trigger crm_quote_after after insert on quotes for each row execute function crm_after_quote();

-- ───────────── customers waiting for a first call ─────────────
-- counted per customer: two quotes to one customer waiting for the same call count once
create or replace function crm_open_quotes(p_user uuid) returns int language sql stable security definer set search_path = public as $$
  select count(distinct customer_id)::int from quotes where sales_id = p_user and call_due is not null and called_at is null
$$;

-- What is waiting for a salesperson: customers he has not called yet, today's question and his tasks. None of it stops a
-- quote (Mana, Dec 2026): it is shown to him in its own place. 'blocked' stays in the answer, always false, for older screens.
create or replace function crm_gate(p_user uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare n int := crm_open_quotes(p_user); lim int := (crm_rules()->>'block_at')::int; u app_users; oq int := 0; ot int := 0; tk int := 0;
begin
  select * into u from app_users where id = p_user;
  if u.role = 'sales' then
    -- the daily questions live with the coaching pages, which a fresh setup may not have yet
    if to_regclass('public.mgr_daily_q') is not null then
      execute 'select count(*) from mgr_daily_q where rep_id = $1 and day <= cairo_today() and answered_at is null' into oq using p_user;
    end if;
    select count(*) into ot from mgr_rep_tasks where rep_id = p_user and status = 'open' and due < cairo_today();
    select count(*) into tk from mgr_rep_tasks where rep_id = p_user and status = 'open' and due >= cairo_today();
  end if;
  return jsonb_build_object('open', n, 'limit', lim, 'sales', u.role = 'sales', 'blocked', false, 'reason', null,
    'daily_q', oq, 'daily_t', ot, 'tasks_open', tk, 'exception', null);
end $$;

-- Calls no longer lock the quotes. Kept, doing nothing, so every place that calls it stays as it is.
create or replace function crm_block_check(p_user uuid) returns void language plpgsql security definer set search_path = public as $$
begin return; end $$;

create or replace function crm_quote_gate() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sell');
begin return crm_gate(u.id); end $$;

create or replace function quote_exception_request(p_reason text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('is_sales'); g jsonb := crm_gate(u.id); ex quote_exceptions;
begin
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'empty'; end if;
  if not (g->>'blocked')::boolean then raise exception 'bad_state'; end if;
  if g->'exception'->>'status' = 'pending' then return jsonb_build_object('id', (g->'exception'->>'id')::bigint, 'again', true); end if;
  insert into quote_exceptions (sales_id, reason, open_quotes) values (u.id, trim(p_reason), (g->>'open')::int) returning * into ex;
  perform notify(key_ids(array['owner', 'mohamed']), 'crm_exception', 'طلب استثناء كوتيشنز من ' || u.name, ex.open_quotes || ' كوتيشنز من غير اتصال — ' || ex.reason, 'crm', ex.id);
  return jsonb_build_object('id', ex.id, 'again', false);
end $$;

-- Mana and Mohamed both have to say yes. One no is enough to refuse.
create or replace function quote_exception_decide(p_id bigint, p_ok boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); ex quote_exceptions; o timestamptz; r jsonb := sales_rules(); nm text;
begin
  select * into ex from quote_exceptions where id = p_id for update;
  if ex.id is null then raise exception 'not_found'; end if;
  if ex.status <> 'pending' then raise exception 'bad_state'; end if;
  if u.role = 'owner' then update quote_exceptions set owner_ok = p_ok, owner_by = u.id where id = p_id;
  else update quote_exceptions set manager_ok = p_ok, manager_by = u.id where id = p_id; end if;
  select * into ex from quote_exceptions where id = p_id;
  select name into nm from app_users where id = ex.sales_id;
  if not p_ok then
    update quote_exceptions set status = 'rejected' where id = p_id;
    perform notify(array[ex.sales_id], 'crm_exception', 'الاستثناء اترفض', 'كلّم العملاء الأول وبعدين الكوتيشنز هتتفتح', 'crm_me', null);
    perform notify(array_remove(key_ids(array['owner', 'mohamed']), u.id), 'crm_exception', u.name || ' رفض استثناء ' || nm, ex.reason, 'crm', ex.id);
  elsif ex.owner_ok and ex.manager_ok then
    o := crm_open_at(now(), ex.sales_id);
    update quote_exceptions set status = 'approved', until = ((o at time zone 'Africa/Cairo')::date + shift_end_on(ex.sales_id, (o at time zone 'Africa/Cairo')::date)) at time zone 'Africa/Cairo' where id = p_id returning * into ex;
    perform notify(array[ex.sales_id], 'crm_exception', 'اتوافق على الاستثناء', 'تقدر تعمل كوتيشنز لحد ' || to_char(ex.until at time zone 'Africa/Cairo', 'HH24:MI') || '، وبرضه لازم تكلّم العملاء', 'crm_me', null);
    perform notify(key_ids(array['owner', 'mohamed']), 'crm_exception', 'استثناء ' || nm || ' اتفتح', 'لحد ' || to_char(ex.until at time zone 'Africa/Cairo', 'HH24:MI'), 'crm', ex.id);
  else
    perform notify(array_remove(key_ids(array['owner', 'mohamed']), u.id), 'crm_exception', u.name || ' وافق على استثناء ' || nm, 'مستني موافقتك', 'crm', ex.id);
  end if;
  return jsonb_build_object('status', ex.status);
end $$;

-- ───────────── the reminders: run every few minutes by the server, and when anyone opens the app ─────────────
-- Where a call left from an earlier day lands today: the same time of day, or within the hour if that time has passed.
create or replace function crm_roll_to(p_due timestamptz, p_user uuid) returns timestamptz language plpgsql stable security definer set search_path = public as $$
declare t timestamptz := crm_open_at((cairo_today() + (p_due at time zone 'Africa/Cairo')::time) at time zone 'Africa/Cairo', p_user);
begin
  if t <= now() then t := crm_deadline(now(), (crm_rules()->>'first_call_minutes')::int, p_user); end if;
  return t;
end $$;

create or replace function crm_sweep() returns int language plpgsql security definer set search_path = public as $$
declare r jsonb := crm_rules(); q record; c record; n int := 0; mgr uuid[] := key_ids(array['mohamed']);
  d0 timestamptz := (cairo_today()::timestamp) at time zone 'Africa/Cairo';
begin
  -- A new day is a new day: a call missed on an earlier day moves to the same time today (his next working day if today is
  -- his day off) and is a coming call again, reminded and checked afresh. That it was missed stays on record.
  for q in select qq.id, qq.sales_id, qq.customer_id, qq.call_due, qq.call_flagged from quotes qq
    where qq.call_due < d0 and qq.called_at is null and qq.customer_id is not null for update loop
    if not q.call_flagged then   -- missed while nobody was looking: on record on the day it was missed, with no alerts now
      insert into crm_misses (sales_id, customer_id, quote_id, kind, due_at, at) values (q.sales_id, q.customer_id, q.id, 'first_call', q.call_due, q.call_due);
    end if;
    update quotes set call_flagged = false,
      call_due = crm_roll_to(q.call_due, q.sales_id) where id = q.id;
    n := n + 1;
  end loop;
  -- a follow-up still inside its grace (due at the end of yesterday's shift) waits for the check below, then moves
  for c in select cu.id, cu.sales_id, cu.next_at, cu.next_flagged from customers cu
    where cu.next_at < d0 and (cu.next_flagged or now() > crm_deadline(cu.next_at, (r->>'grace_minutes')::int, cu.sales_id)) for update loop
    if not c.next_flagged then
      insert into crm_misses (sales_id, customer_id, kind, due_at, at) values (c.sales_id, c.id, 'followup', c.next_at, crm_deadline(c.next_at, (r->>'grace_minutes')::int, c.sales_id));
    end if;
    update customers set next_reminded = false, next_flagged = false,
      next_at = crm_roll_to(c.next_at, c.sales_id) where id = c.id;
    n := n + 1;
  end loop;
  for q in select qq.*, cu.name cname, s.name sname from quotes qq join customers cu on cu.id = qq.customer_id join app_users s on s.id = qq.sales_id
    where qq.call_due is not null and qq.called_at is null and not qq.call_flagged and now() > qq.call_due loop
    update quotes set call_flagged = true where id = q.id;
    insert into crm_misses (sales_id, customer_id, quote_id, kind, due_at) values (q.sales_id, q.customer_id, q.id, 'first_call', q.call_due);
    perform notify(array[q.sales_id], 'crm_late', 'لسه ما كلّمتش ' || coalesce(q.cname, q.customer_phone), 'كوتيشن ' || money_txt(q.total) || ' جنيه — المعاد عدّى', 'customer', q.customer_id);
    perform notify(mgr, 'crm_late', 'كوتيشن من غير اتصال — ' || q.sname, coalesce(q.cname, q.customer_phone) || ' — ' || money_txt(q.total) || ' جنيه', 'customer', q.customer_id);
    n := n + 1;
  end loop;
  for c in select cu.*, s.name sname from customers cu join app_users s on s.id = cu.sales_id
    where cu.next_at is not null and cu.next_at <= now() and (not cu.next_reminded or not cu.next_flagged) loop
    if not c.next_reminded then
      update customers set next_reminded = true where id = c.id;
      perform notify(array[c.sales_id], 'crm_due', 'دلوقتي معاد تكلّم ' || coalesce(c.name, c.phone),
        case when c.next_kind = 'asked' then 'العميل طلب المعاد ده' when c.no_answer > 0 then 'محاولة ' || (c.no_answer + 1) || ' — ما ردش آخر مرة' else 'متابعة — بيفكر' end, 'customer', c.id);
      n := n + 1;
    end if;
    if not c.next_flagged and now() > crm_deadline(c.next_at, (r->>'grace_minutes')::int, c.sales_id) then
      update customers set next_flagged = true where id = c.id;
      insert into crm_misses (sales_id, customer_id, kind, due_at) values (c.sales_id, c.id, 'followup', c.next_at);
      perform notify(array[c.sales_id], 'crm_late', 'فوّت معاد ' || coalesce(c.name, c.phone), 'كلّمه دلوقتي', 'customer', c.id);
      perform notify(mgr, 'crm_late', 'متابعة فاتت — ' || c.sname, coalesce(c.name, c.phone) || ' — كان المفروض ' || to_char(c.next_at at time zone 'Africa/Cairo', 'DD/MM HH24:MI'), 'customer', c.id);
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

-- ───────────── one call, answered for ─────────────
-- p: customer, started (when the call button was pressed), seconds, guess, outcome, result, note, next ('auto' | 'asked'), next_at
create or replace function crm_call_log(p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sell'); r jsonb := crm_rules(); c customers; st timestamptz; secs int; oc text := p->>'outcome'; res text := nullif(p->>'result', '');
  v_note text := nullif(trim(coalesce(p->>'note', '')), ''); due timestamptz; k text; v_late boolean := false; nx timestamptz; nk text; na int; th int; v_status text; cn text;
  cid bigint; voided int := 0; sname text;
begin
  select * into c from customers where id = (p->>'customer')::bigint for update;
  if c.id is null or not (c.sales_id = u.id or can(u, 'sales_manager')) then raise exception 'not_found'; end if;
  if oc not in ('answered', 'no_answer', 'busy', 'off') then raise exception 'bad_state'; end if;
  st := coalesce(nullif(p->>'started', '')::timestamptz, now());
  if st > now() + interval '2 minutes' or st < now() - interval '24 hours' then st := now(); end if;
  secs := least(greatest(coalesce((p->>'seconds')::int, 0), 0), 7200);
  -- what this call answered
  select min(call_due) into due from quotes where customer_id = c.id and called_at is null and call_due is not null and created_at <= st + interval '1 minute';
  if due is not null then k := 'first'; v_late := st > due;
  elsif c.next_at is not null then k := 'followup'; due := c.next_at; v_late := st > crm_deadline(c.next_at, (r->>'grace_minutes')::int, c.sales_id);
  else k := 'extra'; end if;
  na := c.no_answer; th := c.thinking; v_status := c.status; cn := c.close_note;
  if oc = 'answered' then
    if res is null or res not in ('thinking', 'agreed', 'not_interested', 'out_of_area') then raise exception 'result_required'; end if;
    if v_note is null or length(v_note) < 2 then raise exception 'note_required'; end if;
    na := 0;
    if res = 'thinking' then
      if p->>'next' = 'asked' then
        nx := nullif(p->>'next_at', '')::timestamptz;
        if nx is null or nx < now() or nx > now() + make_interval(days => (r->>'asked_max_days')::int) then raise exception 'bad_time'; end if;
        nx := crm_open_at(nx, c.sales_id); nk := 'asked';
      else
        nx := crm_plan_thinking(th + 1, st, c.sales_id); nk := 'auto';
        if nx is null then raise exception 'thinking_limit'; end if;
      end if;
      th := th + 1; v_status := 'thinking'; cn := null;
    elsif res = 'agreed' then v_status := 'agreed'; th := 0; cn := v_note;
    -- refused, or outside the area we work in: the customer leaves the call list for good (a new quote brings him back)
    elsif res = 'out_of_area' then v_status := 'out_of_area'; th := 0; cn := v_note;
    else v_status := 'not_interested'; th := 0; cn := v_note; end if;
  else
    res := null; na := na + 1;
    if na >= (r->>'no_answer_max')::int then v_status := 'no_answer'; cn := 'ما ردش ' || na || ' مرات';
    else nx := crm_plan_no_answer(na, st, c.sales_id); nk := 'auto'; end if;
  end if;
  insert into calls (customer_id, sales_id, started_at, seconds, seconds_guess, outcome, result, note, kind, due_at, late, next_at, next_kind)
  values (c.id, u.id, st, secs, coalesce((p->>'guess')::boolean, false), oc, res, v_note, k, due, v_late, nx, nk) returning id into cid;
  update quotes set called_at = st where customer_id = c.id and called_at is null and created_at <= st + interval '1 minute';
  update customers set status = v_status, next_at = nx, next_kind = nk, next_reminded = false, next_flagged = false, no_answer = na, thinking = th,
    close_note = cn, last_call_at = st, priority = case when p->>'priority' in ('hot', 'warm', 'normal') then p->>'priority' else priority end where id = c.id;
  -- the check ran while he was already on the phone: that miss doesn't count
  update crm_misses set void = true where customer_id = c.id and not void and at > st;
  get diagnostics voided = row_count;
  if voided > 0 then
    select name into sname from app_users where id = c.sales_id;
    perform notify(key_ids(array['mohamed']), 'crm_ok', 'المكالمة اتعملت فعلًا — ' || sname, coalesce(c.name, c.phone) || ' — الساعة ' || to_char(st at time zone 'Africa/Cairo', 'HH24:MI'), 'customer', c.id);
  end if;
  perform crm_block_check(c.sales_id);
  return jsonb_build_object('id', cid, 'status', v_status, 'next_at', nx, 'no_answer', na, 'wa_hint', oc <> 'answered' and na >= 2 and nx is not null);
end $$;

-- ───────────── where the customer stands, set by the salesperson without a call ─────────────
-- later: waiting for a reply (sent to the engineer…) → call the next working day; asked: a day and time; out_of_area and
-- refused close the card. The quote stops waiting for a first call; the calls and quotes stay on record.
create or replace function crm_set_status(p_id bigint, p_kind text, p_at timestamptz default null, p_note text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sell'); c customers; r jsonb := crm_rules(); nx timestamptz; why text := nullif(trim(coalesce(p_note, '')), '');
begin
  select * into c from customers where id = p_id for update;
  if c.id is null or not (c.sales_id = u.id or can(u, 'sales_manager')) then raise exception 'not_found'; end if;
  if p_kind = 'later' then
    nx := crm_open_at(((cairo_today() + 1)::timestamp) at time zone 'Africa/Cairo', c.sales_id);
    update customers set status = 'thinking', next_at = nx, next_kind = 'asked', next_reminded = false, next_flagged = false, no_answer = 0,
      close_note = coalesce(why, 'مستني رد العميل') where id = c.id;
  elsif p_kind = 'asked' then
    if p_at is null or p_at < now() or p_at > now() + make_interval(days => (r->>'asked_max_days')::int) then raise exception 'bad_time'; end if;
    nx := crm_open_at(p_at, c.sales_id);
    update customers set status = 'thinking', next_at = nx, next_kind = 'asked', next_reminded = false, next_flagged = false, no_answer = 0,
      close_note = coalesce(why, 'العميل حدد معاد') where id = c.id;
  elsif p_kind in ('out_of_area', 'refused') then
    update customers set status = case p_kind when 'out_of_area' then 'out_of_area' else 'not_interested' end, next_at = null, next_kind = null,
      next_reminded = false, next_flagged = false, no_answer = 0, thinking = 0,
      close_note = coalesce(why, case p_kind when 'out_of_area' then 'خارج النطاق' else 'رفض' end) where id = c.id;
  else raise exception 'bad_state'; end if;
  update quotes set call_due = null where customer_id = c.id and called_at is null and call_due is not null;
  perform crm_block_check(c.sales_id);
  return jsonb_build_object('ok', true, 'next_at', nx);
end $$;

-- ───────────── Mohamed takes a customer off the call list ─────────────
-- The calls and quotes stay on record (they still count in the report); only the coming calls are dropped, and
-- uncalled quotes no longer count against the salesperson.
create or replace function crm_cancel(p_id bigint, p_reason text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); c customers; why text := nullif(trim(coalesce(p_reason, '')), '');
begin
  select * into c from customers where id = p_id for update;
  if c.id is null then raise exception 'not_found'; end if;
  update crm_misses m set cleared_by = u.id, cleared_at = now(), cleared_how = 'cancelled' where m.customer_id = c.id and crm_miss_open(m);
  update customers set status = 'cancelled', next_at = null, next_kind = null, next_reminded = false, next_flagged = false, no_answer = 0, thinking = 0,
    close_note = 'شاله ' || u.name || ' من المكالمات' || coalesce(': ' || why, '') where id = c.id;
  update quotes set call_due = null where customer_id = c.id and called_at is null and call_due is not null;
  perform crm_block_check(c.sales_id);
  if c.sales_id <> u.id then
    perform notify(array[c.sales_id], 'crm_open', u.name || ' شال ' || coalesce(c.name, c.phone) || ' من مكالماتك', coalesce(why, 'مش محتاج تكلّمه تاني'), 'customer', c.id);
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── what the salesperson (or the managers) see ─────────────
-- ───────────── the bell ─────────────
-- Mohamed reminds a salesperson of a late call or task. The reminder takes it off his list for the day;
-- tomorrow it is back if it is still late. (The tasks table lives with the coaching pages; made here too so the bell can count it.)
create table if not exists mgr_rep_tasks (
  id bigserial primary key,
  rep_id uuid not null references app_users(id),
  meeting_id bigint,
  source text not null default 'meeting',
  title text not null,
  detail text,
  due date not null,
  status text not null default 'open' check (status in ('open', 'done')),
  done_note text,
  done_at timestamptz,
  created_at timestamptz not null default now()
);
create table if not exists crm_nudges (
  id bigint generated always as identity primary key,
  customer_id bigint references customers(id) on delete cascade,
  task_id bigint,
  rep_id uuid not null references app_users(id),
  by_user uuid not null references app_users(id),
  day date not null default cairo_today(),
  at timestamptz not null default now(),
  check ((customer_id is null) <> (task_id is null))
);
create unique index if not exists crm_nudges_customer_day on crm_nudges (customer_id, day) where customer_id is not null;
create unique index if not exists crm_nudges_task_day on crm_nudges (task_id, day) where task_id is not null;
alter table crm_nudges enable row level security;

-- Late now: the first call after a quote is past its time, or the follow-up time has come.
create or replace function crm_late(c customers) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(c.next_at <= now(), false) or exists (select 1 from quotes q where q.customer_id = c.id and q.call_due < now() and q.called_at is null)
$$;
create or replace function crm_nudge_of(p_customer bigint, p_task bigint) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('at', n.at, 'by', b.name) from crm_nudges n join app_users b on b.id = n.by_user
  where n.day = cairo_today() and (n.customer_id = p_customer or n.task_id = p_task) order by n.at desc limit 1
$$;
-- What is late at the salespeople and nobody reminded them of today: the number on Mohamed's home.
create or replace function crm_to_nudge(u app_users) returns int language sql stable security definer set search_path = public as $$
  select ((select count(*) from customers c join app_users a on a.id = c.sales_id and a.active
      where c.sales_id <> u.id and crm_late(c) and not exists (select 1 from crm_nudges n where n.customer_id = c.id and n.day = cairo_today()))
    + (select count(*) from mgr_rep_tasks k join app_users a on a.id = k.rep_id and a.active
      where k.status = 'open' and k.due < cairo_today() and k.rep_id <> u.id and not exists (select 1 from crm_nudges n where n.task_id = k.id and n.day = cairo_today())))::int
$$;

-- A missed time is still open while nobody has called the customer since, Mana or Mohamed have not dealt with it, and he
-- is still on the calls. Called later, moved, or closed: it stays on record but is no longer waiting.
create or replace function crm_miss_open(m crm_misses) returns boolean language sql stable security definer set search_path = public as $$
  select not m.void and m.cleared_at is null
    and not exists (select 1 from calls k where k.customer_id = m.customer_id and k.started_at >= m.due_at)
    and exists (select 1 from customers c where c.id = m.customer_id and c.status not in ('agreed', 'not_interested', 'out_of_area', 'cancelled', 'no_answer'))
$$;
-- One missed time and what came after it: the first call since, or who moved it, or still waiting.
create or replace function crm_miss_json(m crm_misses) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', m.id, 'kind', m.kind, 'due_at', m.due_at, 'at', m.at, 'open', crm_miss_open(m),
    'called_at', (select min(k.started_at) from calls k where k.customer_id = m.customer_id and k.started_at >= m.due_at),
    'cleared', case when m.cleared_at is not null then jsonb_build_object('at', m.cleared_at, 'how', m.cleared_how, 'by', (select name from app_users where id = m.cleared_by)) end)
$$;

create or replace function crm_row(c customers) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', c.id, 'name', c.name, 'phone', c.phone, 'status', c.status, 'priority', c.priority, 'next_at', c.next_at, 'next_kind', c.next_kind,
    'no_answer', c.no_answer, 'thinking', c.thinking, 'last_call_at', c.last_call_at, 'close_note', c.close_note,
    'sales', (select name from app_users where id = c.sales_id), 'sales_id', c.sales_id,
    'overdue', c.next_at is not null and c.next_at <= now(), 'missed', c.next_flagged,
    'open_quotes', (select count(*) from quotes q where q.customer_id = c.id and q.call_due is not null and q.called_at is null),
    'call_due', (select min(q.call_due) from quotes q where q.customer_id = c.id and q.call_due is not null and q.called_at is null),
    'total', (select q.total from quotes q where q.customer_id = c.id order by q.created_at desc limit 1),
    'late', crm_late(c), 'nudge', crm_nudge_of(c.id, null),
    'missed_from', (select max(m.due_at) from crm_misses m where m.customer_id = c.id and m.due_at < (cairo_today()::timestamp) at time zone 'Africa/Cairo' and crm_miss_open(m)))
$$;

create or replace function crm_home(p_user uuid default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sell'); who uuid := p_user; eod timestamptz := ((cairo_today() + 1)::timestamp) at time zone 'Africa/Cairo';
begin
  if who is null and not can(u, 'see_money') then who := u.id; end if;
  if who is distinct from u.id then perform must('see_money'); end if;
  perform crm_sweep();
  return jsonb_build_object(
    'must_call', (select coalesce(jsonb_agg(crm_row(c) order by (select min(q.call_due) from quotes q where q.customer_id = c.id and q.call_due is not null and q.called_at is null)), '[]')
      from customers c where (who is null or c.sales_id = who)
        and exists (select 1 from quotes q where q.customer_id = c.id and q.call_due is not null and q.called_at is null)),
    'due', (select coalesce(jsonb_agg(crm_row(c) order by c.next_at), '[]') from customers c where (who is null or c.sales_id = who) and c.next_at < eod
        and not exists (select 1 from quotes q where q.customer_id = c.id and q.call_due is not null and q.called_at is null)),
    'later', (select coalesce(jsonb_agg(crm_row(c) order by c.next_at), '[]') from (select * from customers c where (who is null or c.sales_id = who) and c.next_at >= eod
        and not exists (select 1 from quotes q where q.customer_id = c.id and q.call_due is not null and q.called_at is null) order by c.next_at limit 60) c),
    'today', (select jsonb_build_object('calls', count(*), 'answered', count(*) filter (where outcome = 'answered')) from calls
      where (who is null or sales_id = who) and (started_at at time zone 'Africa/Cairo')::date = cairo_today()),
    'gate', case when who is null then null else crm_gate(who) end, 'rules', crm_rules(), 'all', who is null,
    -- the salespeople's late tasks, for the bell on Mohamed's list
    'late_tasks', case when who is null and can(u, 'sales_manager') then (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'title', k.title, 'due', k.due,
        'rep', a.name, 'rep_id', k.rep_id, 'nudge', crm_nudge_of(null, k.id)) order by k.due, k.id), '[]')
      from mgr_rep_tasks k join app_users a on a.id = k.rep_id and a.active where k.status = 'open' and k.due < cairo_today()) end);
end $$;

-- The bell on late calls: one notification per salesperson, and the calls leave the list for today.
create or replace function crm_nudge(p_ids jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); r record; n int := 0; reps int := 0;
begin
  for r in
    select c.sales_id rep, array_agg(c.id order by c.id) ids, array_agg(coalesce(nullif(trim(c.name), ''), c.phone) order by c.id) names,
      min(c.id) one, bool_or(q.due is not null) first_call, min(q.total) total, min(c.next_at) next_at
    from customers c join app_users a on a.id = c.sales_id and a.active
    left join lateral (select min(x.call_due) due, (array_agg(x.total order by x.created_at desc))[1] total from quotes x
      where x.customer_id = c.id and x.call_due is not null and x.called_at is null) q on true
    where c.id in (select (jsonb_array_elements_text(coalesce(p_ids, '[]')))::bigint) and c.sales_id <> u.id and crm_late(c)
      and not exists (select 1 from crm_nudges y where y.customer_id = c.id and y.day = cairo_today())
    group by c.sales_id
  loop
    insert into crm_nudges (customer_id, rep_id, by_user) select unnest(r.ids), r.rep, u.id on conflict do nothing;
    if cardinality(r.ids) = 1 then
      perform notify(array[r.rep], 'crm_nudge', u.name || ' بيفكّرك تكلّم ' || r.names[1],
        case when r.first_call then 'كوتيشن' || coalesce(' ' || money_txt(r.total) || ' جنيه', '') || ' ولسه ما اتصلتش بيه'
          else 'المتابعة كان معادها ' || to_char(r.next_at at time zone 'Africa/Cairo', 'DD/MM HH24:MI') end, 'customer', r.one);
    else
      perform notify(array[r.rep], 'crm_nudge', u.name || ' بيفكّرك بـ ' || cardinality(r.ids) || ' مكالمات متأخرة',
        array_to_string(r.names[1:4], '، ') || case when cardinality(r.ids) > 4 then ' و' || (cardinality(r.ids) - 4) || ' كمان' else '' end, 'crm_me', null);
    end if;
    -- his own alerts about these calls are dealt with
    update notifications set read_at = now() where user_id = u.id and read_at is null and ref_type = 'customer' and ref_id = any(r.ids) and kind in ('crm_late', 'crm_due');
    n := n + cardinality(r.ids); reps := reps + 1;
  end loop;
  if n = 0 then raise exception 'nothing_late'; end if;
  return jsonb_build_object('ok', true, 'sent', n, 'reps', reps);
end $$;

-- Mana or Mohamed take late calls off the missed list: each is a coming call again, due within the hour of his shift,
-- reminded and checked afresh. That it was missed stays on record, marked as moved by them.
create or replace function crm_make_upcoming(p_ids jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); c record; n int := 0; d timestamptz; l timestamp;
begin
  for c in select cu.* from customers cu where cu.id in (select (jsonb_array_elements_text(coalesce(p_ids, '[]')))::bigint) and crm_late(cu) for update loop
    d := crm_deadline(now(), (crm_rules()->>'first_call_minutes')::int, c.sales_id); l := d at time zone 'Africa/Cairo';
    update quotes set call_due = d, call_flagged = false where customer_id = c.id and called_at is null and call_due is not null and call_due <= now();
    if c.next_at <= now() then update customers set next_at = d, next_reminded = false, next_flagged = false where id = c.id; end if;
    update crm_misses m set cleared_by = u.id, cleared_at = now(), cleared_how = 'upcoming' where m.customer_id = c.id and crm_miss_open(m);
    if c.sales_id <> u.id then
      perform notify(array[c.sales_id], 'crm_due', u.name || ' خلّى مكالمة ' || coalesce(nullif(trim(c.name), ''), c.phone) || ' جاية',
        'كلّمه قبل ' || case when l::date = cairo_today() then 'الساعة ' || to_char(l, 'HH24:MI') else to_char(l, 'DD/MM') || ' الساعة ' || to_char(l, 'HH24:MI') end, 'customer', c.id);
    end if;
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'nothing_late'; end if;
  return jsonb_build_object('ok', true, 'moved', n);
end $$;

create or replace function crm_customers(p_q text default null, p_status text default null, p_user uuid default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sell'); who uuid := p_user; s text := lower(coalesce(trim(p_q), '')); sp text := norm_phone(p_q);
begin
  if who is null and not can(u, 'see_money') then who := u.id; end if;
  if who is distinct from u.id then perform must('see_money'); end if;
  return (select coalesce(jsonb_agg(crm_row(c) order by case c.priority when 'hot' then 0 when 'warm' then 1 else 2 end, c.created_at desc), '[]') from (select * from customers c where (who is null or c.sales_id = who)
      and (p_status is null or c.status = p_status or c.priority = p_status)
      and (s = '' or lower(coalesce(c.name, '')) like '%' || s || '%' or (sp <> '' and c.phone like '%' || sp || '%'))
      order by c.created_at desc limit 200) c);
end $$;

create or replace function crm_customer(p_id bigint) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sell'); c customers;
begin
  select * into c from customers where id = p_id;
  if c.id is null or not (c.sales_id = u.id or can(u, 'see_money')) then raise exception 'not_found'; end if;
  return crm_row(c) || jsonb_build_object('rules', crm_rules(), 'can_call', c.sales_id = u.id or can(u, 'sales_manager'),
    'quotes', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'code', q.code, 'kind', q.kind, 'total', q.total, 'items', q.items, 'at', q.created_at,
        'call_due', q.call_due, 'called_at', q.called_at, 'revision', q.revision, 'late', q.call_flagged, 'installation_id', q.installation_id, 'installation', i.code) order by q.created_at desc), '[]')
      from quotes q left join installations i on i.id = q.installation_id where q.customer_id = c.id),
    'calls', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'at', k.started_at, 'seconds', k.seconds, 'guess', k.seconds_guess, 'outcome', k.outcome, 'result', k.result,
        'note', k.note, 'kind', k.kind, 'late', k.late, 'next_at', k.next_at, 'next_kind', k.next_kind, 'by', b.name) order by k.started_at desc), '[]')
      from calls k join app_users b on b.id = k.sales_id where k.customer_id = c.id),
    'misses', (select coalesce(jsonb_agg(crm_miss_json(m) order by m.at desc), '[]') from crm_misses m where m.customer_id = c.id and not m.void));
end $$;

-- ───────────── Mohamed's report ─────────────
create or replace function crm_person_stats(p_user uuid, f date, t date) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'quotes', (select count(*) from quotes q where q.sales_id = p_user and (q.created_at at time zone 'Africa/Cairo')::date between f and t),
    'no_phone', (select count(*) from quotes q where q.sales_id = p_user and q.customer_id is null and (q.created_at at time zone 'Africa/Cairo')::date between f and t),
    'with_phone', (select count(*) from quotes q where q.sales_id = p_user and q.customer_id is not null and (q.created_at at time zone 'Africa/Cairo')::date between f and t),
    'called', (select count(*) from quotes q where q.sales_id = p_user and q.customer_id is not null and (q.called_at is not null or q.revision) and (q.created_at at time zone 'Africa/Cairo')::date between f and t),
    'standing', (select coalesce(jsonb_object_agg(st, n), '{}') from (select c.status st, count(*) n from customers c where c.sales_id = p_user
        and exists (select 1 from quotes q where q.customer_id = c.id and (q.created_at at time zone 'Africa/Cairo')::date between f and t) group by c.status) x),
    'not_called', (select count(*) from quotes q where q.sales_id = p_user and q.call_due is not null and q.called_at is null and (q.created_at at time zone 'Africa/Cairo')::date between f and t),
    'late_first', (select count(*) from crm_misses m where m.sales_id = p_user and m.kind = 'first_call' and not m.void and (m.at at time zone 'Africa/Cairo')::date between f and t),
    'missed_followups', (select count(*) from crm_misses m where m.sales_id = p_user and m.kind = 'followup' and not m.void and (m.at at time zone 'Africa/Cairo')::date between f and t),
    'missed_open', (select count(*) from crm_misses m where m.sales_id = p_user and (m.at at time zone 'Africa/Cairo')::date between f and t and crm_miss_open(m)),
    'open_now', crm_open_quotes(p_user), 'blocked', exists (select 1 from crm_blocks b where b.user_id = p_user)) ||
  (select jsonb_build_object('calls', count(*), 'answered', count(*) filter (where outcome = 'answered'), 'no_answer', count(*) filter (where outcome <> 'answered'),
      'thinking', count(*) filter (where result = 'thinking'), 'agreed', count(*) filter (where result = 'agreed'), 'not_interested', count(*) filter (where result = 'not_interested'), 'out_of_area', count(*) filter (where result = 'out_of_area'),
      'late_calls', count(*) filter (where late), 'avg_seconds', coalesce(round(avg(seconds) filter (where outcome = 'answered')), 0))
    from calls k where k.sales_id = p_user and (k.started_at at time zone 'Africa/Cairo')::date between f and t)
$$;

create or replace function crm_report(p_from date default null, p_to date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money'); f date := coalesce(p_from, cairo_today()); t date := coalesce(p_to, cairo_today());
begin
  return jsonb_build_object('from', f, 'to', t, 'can_decide', can(u, 'sales_manager'), 'rules', crm_rules(),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'stats', crm_person_stats(s.id, f, t)) order by s.name), '[]')
      from app_users s where s.role = 'sales' and s.active),
    'exceptions', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'sales', s.name, 'reason', e.reason, 'open', e.open_quotes, 'at', e.at,
        'owner_ok', e.owner_ok, 'manager_ok', e.manager_ok, 'mine', case when u.role = 'owner' then e.owner_ok else e.manager_ok end) order by e.at), '[]')
      from quote_exceptions e join app_users s on s.id = e.sales_id where e.status = 'pending'));
end $$;

create or replace function crm_calls(p_user uuid, p_from date default null, p_to date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money'); f date := coalesce(p_from, cairo_today()); t date := coalesce(p_to, cairo_today());
begin
  return jsonb_build_object('name', (select name from app_users where id = p_user), 'stats', crm_person_stats(p_user, f, t),
    'calls', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'customer_id', c.id, 'customer', coalesce(c.name, c.phone), 'phone', c.phone, 'at', k.started_at, 'seconds', k.seconds,
        'guess', k.seconds_guess, 'outcome', k.outcome, 'result', k.result, 'note', k.note, 'kind', k.kind, 'late', k.late, 'next_at', k.next_at) order by k.started_at desc), '[]')
      from (select * from calls where sales_id = p_user and (started_at at time zone 'Africa/Cairo')::date between f and t order by started_at desc limit 300) k join customers c on c.id = k.customer_id),
    'misses', (select coalesce(jsonb_agg(crm_miss_json(m) || jsonb_build_object('customer_id', c.id, 'customer', coalesce(c.name, c.phone)) order by m.at desc), '[]')
      from crm_misses m join customers c on c.id = m.customer_id where m.sales_id = p_user and not m.void and (m.at at time zone 'Africa/Cairo')::date between f and t));
end $$;

-- What the home screen and the bottom bar need: how many customers are waiting, and decisions waiting for Mana or Mohamed.
create or replace function crm_counts(u app_users) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'must_call', (select count(distinct q.customer_id) from quotes q where q.sales_id = u.id and q.call_due is not null and q.called_at is null),
    'due', (select count(*) from customers c where c.sales_id = u.id and c.next_at <= now()),
    'missed_today', case when can(u, 'see_money') then (select count(*) from crm_misses m where (m.at at time zone 'Africa/Cairo')::date = cairo_today() and crm_miss_open(m)) end,
    'decide', case when can(u, 'sales_manager') then (select count(*) from quote_exceptions e where e.status = 'pending'
      and (case when u.role = 'owner' then e.owner_ok else e.manager_ok end) is null) end,
    'gate', case when u.role = 'sales' then crm_gate(u.id) end,
    'removals', case when u.role = 'owner' then (select count(*) from remove_requests where status = 'pending') end,
    'to_nudge', case when can(u, 'sales_manager') then crm_to_nudge(u) end)
$$;

-- The quotes made before this started get a card each, but nobody is held late for them.
insert into customers (sales_id, name, phone, created_at)
select distinct on (q.sales_id, q.customer_phone) q.sales_id, q.customer_name, q.customer_phone, q.created_at
from quotes q where coalesce(q.customer_phone, '') ~ '^\d{7,}$' order by q.sales_id, q.customer_phone, q.created_at desc
on conflict (sales_id, phone) do nothing;
update quotes q set customer_id = c.id from customers c where q.customer_id is null and c.sales_id = q.sales_id and c.phone = q.customer_phone;


-- ===== 28_push.sql =====
-- ───────────── phone notifications ─────────────
-- Each phone that turns notifications on leaves its address here. On the real server every new row in
-- notifications is pushed to the person's phones (96_live_push.sql); here we only keep the addresses.
create or replace function push_subscribe(p_endpoint text, p_p256dh text, p_auth text, p_device text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := me();
begin
  if u.id is null or not u.active then raise exception 'not_allowed'; end if;
  if coalesce(p_endpoint, '') !~ '^https://' or coalesce(p_p256dh, '') = '' or coalesce(p_auth, '') = '' then raise exception 'bad_state'; end if;
  insert into push_subscriptions (user_id, endpoint, p256dh, auth, device) values (u.id, p_endpoint, p_p256dh, p_auth, left(p_device, 80))
  on conflict (endpoint) do update set user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth, device = excluded.device;
  return jsonb_build_object('ok', true);
end $$;

create or replace function push_unsubscribe(p_endpoint text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me();
begin
  delete from push_subscriptions where endpoint = p_endpoint and user_id = u.id;
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── a message from Mana to anyone in the company ─────────────
create or replace function notify_send(p_users jsonb, p_title text, p_body text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); who uuid[]; a announcements;
  pick uuid[] := (select coalesce(array_agg(x::uuid), '{}') from jsonb_array_elements_text(case when jsonb_typeof(p_users) = 'array' then p_users else '[]' end) x);
begin
  if length(trim(coalesce(p_body, ''))) < 2 then raise exception 'empty'; end if;
  select coalesce(array_agg(id), '{}') into who from app_users
    where active and id <> u.id and (cardinality(pick) = 0 or id = any(pick));
  if cardinality(who) = 0 then raise exception 'bad_state'; end if;
  insert into announcements (by_user, title, body, recipients) values (u.id, coalesce(nullif(trim(p_title), ''), 'رسالة من ' || u.name), trim(p_body), who) returning * into a;
  perform notify(who, 'announce', a.title, a.body, 'announce', a.id);
  return jsonb_build_object('id', a.id, 'sent', cardinality(who));
end $$;

create or replace function announcements_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('owner');
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'title', a.title, 'body', a.body, 'at', a.at, 'to', cardinality(a.recipients),
      'names', (select jsonb_agg(p.name order by p.name) from app_users p where p.id = any(a.recipients)),
      'read', (select count(*) from notifications n where n.ref_type = 'announce' and n.ref_id = a.id and n.read_at is not null),
      'unread_names', (select jsonb_agg(p.name order by p.name) from notifications n join app_users p on p.id = n.user_id
        where n.ref_type = 'announce' and n.ref_id = a.id and n.read_at is null)) order by a.at desc), '[]')
    from (select * from announcements order by at desc limit 30) a);
end $$;

-- ───────────── how important a customer is ─────────────
create or replace function crm_set_priority(p_id bigint, p_priority text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sell'); c customers;
begin
  select * into c from customers where id = p_id;
  if c.id is null or not (c.sales_id = u.id or can(u, 'sales_manager')) then raise exception 'not_found'; end if;
  if p_priority not in ('hot', 'warm', 'normal') then raise exception 'bad_state'; end if;
  update customers set priority = p_priority where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

do $$ declare t text; begin
  foreach t in array array['announcements'] loop
    execute format('create trigger audit_%1$s after insert or update or delete on %1$I for each row execute function audit_trigger()', t);
    execute format('create trigger keep_%1$s before delete on %1$I for each row execute function no_delete()', t);
  end loop;
end $$;


-- ===== 29_admin.sql =====
-- ───────────── removing a lateness or a deduction ─────────────
-- Mohamed asks with a reason; Mana gets a notification and decides. When Mana does it himself it takes effect at once.
create or replace function remove_target(p_kind text, p_id bigint) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l late_cases; a sales_adjustments;
begin
  if p_kind = 'late' then
    select * into l from late_cases where id = p_id;
    if l.id is null then return null; end if;
    return jsonb_build_object('sales_id', l.user_id, 'done', l.waived, 'what', 'تأخير ' || to_char(l.day, 'DD/MM') || ' (' || l.minutes || ' دقيقة)');
  elsif p_kind = 'deduction' then
    select * into a from sales_adjustments where id = p_id and kind = 'deduction';
    if a.id is null then return null; end if;
    return jsonb_build_object('sales_id', a.user_id, 'done', a.cancelled, 'what', 'خصم ' || money_txt(a.amount) || ' جنيه — ' || coalesce(a.note, ''));
  end if;
  return null;
end $$;

create or replace function remove_apply(r remove_requests, p_by uuid) returns void language plpgsql security definer set search_path = public as $$
declare tg jsonb := remove_target(r.kind, r.ref_id);
begin
  if r.kind = 'late' then
    update late_cases set waived = true, waived_by = p_by, waive_reason = r.reason where id = r.ref_id and not waived;
  else
    update sales_adjustments set cancelled = true, cancelled_by = p_by, cancel_reason = r.reason where id = r.ref_id and not cancelled;
  end if;
  perform notify(array[r.sales_id], 'salary', 'اتشال ' || (tg->>'what'), r.reason, 'sales', null);
end $$;

create or replace function remove_request(p_kind text, p_id bigint, p_reason text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); tg jsonb := remove_target(p_kind, p_id); r remove_requests; nm text;
begin
  if tg is null then raise exception 'not_found'; end if;
  if (tg->>'done')::boolean then raise exception 'bad_state'; end if;
  if length(trim(coalesce(p_reason, ''))) < 2 then raise exception 'reason_required'; end if;
  select * into r from remove_requests where kind = p_kind and ref_id = p_id and status = 'pending';
  if found then
    if u.role <> 'owner' then return jsonb_build_object('id', r.id, 'status', 'pending', 'again', true); end if;
    update remove_requests set status = 'approved', decided_by = u.id, decided_at = now() where id = r.id returning * into r;
  else
    insert into remove_requests (kind, ref_id, sales_id, reason, by_user, status, decided_by, decided_at)
    values (p_kind, p_id, (tg->>'sales_id')::uuid, trim(p_reason), u.id, case when u.role = 'owner' then 'approved' else 'pending' end,
      case when u.role = 'owner' then u.id end, case when u.role = 'owner' then now() end) returning * into r;
  end if;
  if r.status = 'approved' then perform remove_apply(r, u.id); return jsonb_build_object('id', r.id, 'status', 'approved'); end if;
  select name into nm from app_users where id = r.sales_id;
  perform notify(key_ids(array['owner']), 'remove', u.name || ' طالب يشيل ' || (tg->>'what') || ' لـ ' || nm, r.reason, 'remove', r.id);
  return jsonb_build_object('id', r.id, 'status', 'pending');
end $$;

create or replace function remove_decide(p_id bigint, p_ok boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); r remove_requests; tg jsonb;
begin
  update remove_requests set status = case when p_ok then 'approved' else 'rejected' end, decided_by = u.id, decided_at = now()
    where id = p_id and status = 'pending' returning * into r;
  if not found then raise exception 'bad_state'; end if;
  tg := remove_target(r.kind, r.ref_id);
  if p_ok then perform remove_apply(r, u.id); end if;
  perform notify(array[r.by_user], 'remove', case when p_ok then 'مانا وافق: اتشال ' else 'مانا رفض شيل ' end || (tg->>'what'), r.reason, 'remove', r.id);
  return jsonb_build_object('status', r.status);
end $$;

create or replace function remove_requests_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('see_money');
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'what', remove_target(r.kind, r.ref_id)->>'what', 'sales', s.name, 'sales_id', r.sales_id,
      'reason', r.reason, 'by', b.name, 'at', r.at) order by r.at), '[]')
    from remove_requests r join app_users s on s.id = r.sales_id join app_users b on b.id = r.by_user where r.status = 'pending');
end $$;

-- ───────────── Mana deletes something for good, for everyone ─────────────
-- The no-delete guard steps aside only inside owner_delete; the history log still records what was removed.
create or replace function no_delete() returns trigger language plpgsql as $$
begin
  if current_setting('seven.owner_delete', true) = 'on' then return old; end if;
  raise exception 'delete_not_allowed';
end $$;

create or replace function owner_delete(p_kind text, p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); who uuid; tickets bigint[]; cid bigint;
begin
  perform set_config('seven.owner_delete', 'on', true);
  if p_kind = 'installation' then
    if not exists (select 1 from installations where id = p_id) then raise exception 'not_found'; end if;
    if exists (select 1 from collections where installation_id = p_id) or exists (select 1 from cash_movements where ref_type = 'installation' and ref_id = p_id)
      or exists (select 1 from loyalty_entries where installation_id = p_id) then raise exception 'has_money'; end if;
    select coalesce(array_agg(id), '{}') into tickets from service_tickets where installation_id = p_id;
    delete from notifications where (ref_type = 'installation' and ref_id = p_id) or (ref_type = 'ticket' and ref_id = any(tickets));
    delete from ticket_notes where ticket_id = any(tickets);
    delete from service_tickets where installation_id = p_id;
    delete from warranties where installation_id = p_id;
    delete from discounts where installation_id = p_id;
    delete from installation_events where installation_id = p_id;
    delete from installation_comments where installation_id = p_id;
    delete from installation_items where installation_id = p_id;
    delete from stock_moves where ref_type = 'installation' and ref_id = p_id;
    update quotes set installation_id = null where installation_id = p_id;
    delete from installations where id = p_id;
  elsif p_kind = 'quote' then
    select sales_id into who from quotes where id = p_id;
    if who is null then raise exception 'not_found'; end if;
    delete from crm_misses where quote_id = p_id;
    delete from quotes where id = p_id;
    perform crm_block_check(who);
  elsif p_kind = 'customer' then
    select sales_id into who from customers where id = p_id;
    if who is null then raise exception 'not_found'; end if;
    delete from notifications where ref_type = 'customer' and ref_id = p_id;
    delete from crm_misses where customer_id = p_id;
    delete from calls where customer_id = p_id;
    delete from quotes where customer_id = p_id;
    delete from customers where id = p_id;
    perform crm_block_check(who);
  elsif p_kind = 'call' then                -- one call; the customer's card keeps where it stands
    select customer_id into cid from calls where id = p_id;
    if cid is null then raise exception 'not_found'; end if;
    delete from calls where id = p_id;
    update customers set last_call_at = (select max(started_at) from calls where customer_id = cid) where id = cid;
  elsif p_kind = 'announcement' then
    if not exists (select 1 from announcements where id = p_id) then raise exception 'not_found'; end if;
    delete from notifications where ref_type = 'announce' and ref_id = p_id;
    delete from announcements where id = p_id;
  elsif p_kind = 'notification' then        -- one notification, from whoever's list it is in
    if not exists (select 1 from notifications where id = p_id) then raise exception 'not_found'; end if;
    delete from notifications where id = p_id;
  elsif p_kind = 'notification_all' then    -- the same notification, from everyone it went to
    if not exists (select 1 from notifications where id = p_id) then raise exception 'not_found'; end if;
    delete from notifications x using notifications n where n.id = p_id and x.kind = n.kind and x.title = n.title and x.body is not distinct from n.body
      and x.ref_type is not distinct from n.ref_type and x.ref_id is not distinct from n.ref_id and abs(extract(epoch from x.at - n.at)) < 120;
  else raise exception 'bad_state'; end if;
  return jsonb_build_object('ok', true);
end $$;

do $$ declare t text; begin
  foreach t in array array['remove_requests'] loop
    execute format('create trigger audit_%1$s after insert or update or delete on %1$I for each row execute function audit_trigger()', t);
    execute format('create trigger keep_%1$s before delete on %1$I for each row execute function no_delete()', t);
  end loop;
end $$;

-- A full copy of the company's data for the owner to keep. Everything except the phone-push keys.
-- tools/restore.mjs turns the file back into the database if anything is ever lost.
create or replace function backup_export() returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); t text; r jsonb; tabs jsonb := '{}'; n int := 0;
begin
  for t in select tablename from pg_tables where schemaname = 'public' and tablename not in ('push_config', 'push_subscriptions') order by tablename loop
    execute format('select coalesce(jsonb_agg(to_jsonb(x)), ''[]'') from public.%I x', t) into r;
    tabs := tabs || jsonb_build_object(t, r); n := n + jsonb_array_length(r);
  end loop;
  insert into settings (key, value, updated_by) values ('backup', jsonb_build_object('at', now(), 'by', u.name, 'rows', n), u.id)
    on conflict (key) do update set value = excluded.value, updated_by = u.id, updated_at = now();
  return jsonb_build_object('app', 'seven-air', 'version', 1, 'at', now(), 'by', u.name, 'rows', n, 'tables', tabs);
end $$;

-- Puts a backup file back. Only the database administrator can run it (no one signs in to the app and calls it):
--   select backup_restore('<the file>'::jsonb);   (tools/restore.mjs writes that line from the file)
-- Each table in the file goes back to the file's rows: rows added after the backup go, changed rows come back.
-- The history (audit_log) keeps everything. Business triggers are off while it runs, so nothing is re-notified or re-counted.
create or replace function backup_restore(b jsonb) returns jsonb language plpgsql set search_path = public as $$
declare tabs text[]; done text[] := '{}'; t text; progress boolean; cols text; upd text; pk text; n int := 0; i int; seq record;
begin
  if b->>'app' is distinct from 'seven-air' or jsonb_typeof(b->'tables') <> 'object' then raise exception 'not_a_backup'; end if;
  select array_agg(k order by k) into tabs from jsonb_object_keys(b->'tables') k where exists (select 1 from pg_tables where schemaname = 'public' and tablename = k);
  loop   -- parents before children
    progress := false;
    foreach t in array tabs loop
      continue when t = any(done);
      if not exists (select 1 from pg_constraint c join pg_class p on p.oid = c.confrelid join pg_namespace pn on pn.oid = p.relnamespace
          where c.contype = 'f' and c.conrelid = ('public.' || quote_ident(t))::regclass and c.confrelid <> c.conrelid
            and pn.nspname = 'public' and p.relname = any(tabs) and not p.relname = any(done)) then
        done := done || t; progress := true;
      end if;
    end loop;
    exit when not progress;
  end loop;
  if cardinality(done) < cardinality(tabs) then raise exception 'table_order'; end if;
  perform set_config('seven.owner_delete', 'on', true);
  foreach t in array done loop execute format('alter table public.%I disable trigger user', t); end loop;
  delete from push_subscriptions where user_id not in (select (x->>'id')::uuid from jsonb_array_elements(b->'tables'->'app_users') x);
  for i in reverse cardinality(done)..1 loop   -- children first
    t := done[i];
    continue when t = 'audit_log';
    select string_agg(quote_ident(a.attname), ', ' order by array_position(x.indkey::int2[], a.attnum)) into pk
      from pg_index x join pg_attribute a on a.attrelid = x.indrelid and a.attnum = any(x.indkey) where x.indrelid = ('public.' || quote_ident(t))::regclass and x.indisprimary;
    if pk is null then execute format('delete from public.%I', t);
    else execute format('delete from public.%I where (%s) not in (select %s from jsonb_populate_recordset(null::public.%I, $1))', t, pk, pk, t) using b->'tables'->t;
    end if;
  end loop;
  foreach t in array done loop
    select string_agg(quote_ident(a.attname), ', ' order by array_position(x.indkey::int2[], a.attnum)) into pk
      from pg_index x join pg_attribute a on a.attrelid = x.indrelid and a.attnum = any(x.indkey) where x.indrelid = ('public.' || quote_ident(t))::regclass and x.indisprimary;
    select string_agg(quote_ident(column_name), ', ' order by ordinal_position),
           string_agg(format('%1$I = excluded.%1$I', column_name), ', ' order by ordinal_position) filter (where is_identity = 'NO' and quote_ident(column_name) <> all(string_to_array(coalesce(pk, ''), ', ')))
      into cols, upd from information_schema.columns where table_schema = 'public' and table_name = t and is_generated = 'NEVER';
    execute format('insert into public.%I (%s) overriding system value select %s from jsonb_populate_recordset(null::public.%I, $1)', t, cols, cols, t)
      || case when pk is null then '' when upd is null then format(' on conflict (%s) do nothing', pk) else format(' on conflict (%s) do update set %s', pk, upd) end
      using b->'tables'->t;
    n := n + jsonb_array_length(b->'tables'->t);
    for seq in select column_name c, pg_get_serial_sequence('public.' || quote_ident(t), column_name) s from information_schema.columns
        where table_schema = 'public' and table_name = t and (is_identity = 'YES' or column_default like 'nextval%') loop
      if seq.s is not null then execute format('select setval(%L, coalesce((select max(%I) from public.%I), 0) + 1, false)', seq.s, seq.c, t); end if;
    end loop;
  end loop;
  foreach t in array done loop execute format('alter table public.%I enable trigger user', t); end loop;
  return jsonb_build_object('tables', cardinality(done), 'rows', n);
end $$;
revoke all on function backup_restore(jsonb) from public;
do $$ begin if exists (select 1 from pg_roles where rolname = 'service_role') then revoke all on function backup_restore(jsonb) from service_role; end if; end $$;

-- Anyone's notifications, for the owner: who got each one and how many people got the same one.
create or replace function notifications_of(p_user uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('owner');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'title', n.title, 'body', n.body, 'at', n.at, 'read', n.read_at is not null,
      'ref_type', n.ref_type, 'ref_id', n.ref_id,
      'copies', (select count(*) from notifications x where x.kind = n.kind and x.title = n.title and x.body is not distinct from n.body
        and x.ref_type is not distinct from n.ref_type and x.ref_id is not distinct from n.ref_id and abs(extract(epoch from x.at - n.at)) < 120)) order by n.at desc)
    from (select * from notifications where user_id = coalesce(p_user, u.id) order by at desc limit 100) n), '[]');
end $$;

-- ───────────── the monthly report ─────────────
-- One period's numbers. The report shows a month next to the month before it, so this runs twice.
create or replace function month_numbers(f date, t date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare fin jsonb := finance_with_opening(f, t, null); r jsonb; q jsonb; c jsonb; tm jsonb; sv jsonb;
begin
  select jsonb_build_object('booked', count(*) filter (where status <> 'cancelled'), 'cancelled', count(*) filter (where status = 'cancelled'),
      'outside', count(*) filter (where region = 'outside' and status <> 'cancelled'))
    into r from installations where (created_at at time zone 'Africa/Cairo')::date between f and t and not off_system;
  r := r || (select jsonb_build_object('devices', coalesce(sum(devices_count), 0)) from installations where collected_at is not null and not off_system and (collected_at at time zone 'Africa/Cairo')::date between f and t);
  select jsonb_build_object('quotes', count(*), 'quotes_value', coalesce(sum(total), 0), 'converted', count(*) filter (where installation_id is not null),
      'due', count(*) filter (where call_due is not null), 'on_time', count(*) filter (where call_due is not null and called_at is not null and called_at <= call_due))
    into q from quotes where (created_at at time zone 'Africa/Cairo')::date between f and t;
  select jsonb_build_object('calls', count(*), 'answered', count(*) filter (where outcome = 'answered'), 'agreed', count(*) filter (where result = 'agreed'),
      'minutes', round(coalesce(sum(seconds), 0) / 60.0))
    into c from calls where (started_at at time zone 'Africa/Cairo')::date between f and t;
  c := c || (select jsonb_build_object('missed_first', count(*) filter (where kind = 'first_call'), 'missed_followup', count(*) filter (where kind = 'followup'))
    from crm_misses where not void and (due_at at time zone 'Africa/Cairo')::date between f and t);
  c := c || jsonb_build_object('customers', (select jsonb_object_agg(status, n) from (select status, count(*) n from customers where (created_at at time zone 'Africa/Cairo')::date between f and t group by status) x));
  select jsonb_build_object('late', count(*) filter (where not waived), 'late_minutes', coalesce(sum(minutes) filter (where not waived), 0))
    into tm from late_cases where day between f and t;
  tm := tm || (select jsonb_build_object('deductions', coalesce(sum(amount) filter (where kind = 'deduction' and not cancelled), 0), 'bonuses', coalesce(sum(amount) filter (where kind = 'bonus' and not cancelled), 0))
    from sales_adjustments where month between month_of(f) and month_of(t));
  tm := tm || (select jsonb_build_object('off_days', count(*)) from attendance where status = 'off' and day between f and t);
  select jsonb_build_object('tickets', count(*), 'solved', count(*) filter (where status = 'solved')) into sv from service_tickets where (created_at at time zone 'Africa/Cairo')::date between f and t;
  sv := sv || (select jsonb_build_object('warranties', count(*)) from warranties where (activated_at at time zone 'Africa/Cairo')::date between f and t);
  return jsonb_build_object('money', fin || jsonb_build_object('net', (fin->>'profit')::numeric - (fin->>'expenses')::numeric,
      'avg_ticket', case when (fin->>'count')::int > 0 then round((fin->>'sales')::numeric / (fin->>'count')::int) end,
      'by_category', (select coalesce(jsonb_agg(jsonb_build_object('category', cat, 'total', s) order by s desc), '[]') from (
        select e.category cat, sum(expense_effective(e)) s from expenses e where e.spent_on between f and t group by e.category) x)),
    'jobs', r, 'quotes', q, 'calls', c, 'team', tm, 'service', sv,
    'stock', jsonb_build_object('count_diff', (select coalesce(sum(diff_value), 0) from stock_counts where (at at time zone 'Africa/Cairo')::date between f and t),
      'bought', (select coalesce(round(sum(qty * unit_cost), 2), 0) from stock_moves where kind = 'purchase' and (at at time zone 'Africa/Cairo')::date between f and t)),
    'top_items', (select coalesce(jsonb_agg(jsonb_build_object('name', x.nm, 'qty', x.n) order by x.n desc), '[]') from (
        select p.name || coalesce(' — ' || p.size, '') nm, sum(ii.qty) n from installation_items ii join installations i on i.id = ii.installation_id join products p on p.id = ii.product_id
        where i.collected_at is not null and (i.collected_at at time zone 'Africa/Cairo')::date between f and t group by 1 order by 2 desc limit 6) x));
end $$;

-- Mana's month: everything above for this month and the one before, each salesperson, and where things stand today.
create or replace function month_report(p_month date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('owner'); m date := month_of(coalesce(p_month, cairo_today())); e date; pm date; pe date; inv jsonb := stock_value();
begin
  e := (m + interval '1 month' - interval '1 day')::date; pm := (m - interval '1 month')::date; pe := m - 1;
  return jsonb_build_object('month', m, 'until', least(e, cairo_today()), 'is_current', cairo_today() between m and e,
    'cur', month_numbers(m, e), 'prev', month_numbers(pm, pe),
    'people', (select coalesce(jsonb_agg(x order by x->>'name'), '[]') from (
      select jsonb_build_object('name', s.name,
        'stats', sales_month_stats(s.id, m),
        'prev_achieved', (sales_month_stats(s.id, pm)->>'achieved')::numeric,
        'quotes', (select count(*) from quotes q where q.sales_id = s.id and (q.created_at at time zone 'Africa/Cairo')::date between m and e),
        'converted', (select count(*) from quotes q where q.sales_id = s.id and q.installation_id is not null and (q.created_at at time zone 'Africa/Cairo')::date between m and e),
        'due', (select count(*) from quotes q where q.sales_id = s.id and q.call_due is not null and (q.created_at at time zone 'Africa/Cairo')::date between m and e),
        'on_time', (select count(*) from quotes q where q.sales_id = s.id and q.call_due is not null and q.called_at <= q.call_due and (q.created_at at time zone 'Africa/Cairo')::date between m and e),
        'calls', (select count(*) from calls c where c.sales_id = s.id and (c.started_at at time zone 'Africa/Cairo')::date between m and e),
        'missed', (select count(*) from crm_misses x where x.sales_id = s.id and not x.void and (x.due_at at time zone 'Africa/Cairo')::date between m and e),
        'late', (select count(*) from late_cases l where l.user_id = s.id and not l.waived and l.day between m and e)) x
      from app_users s where s.role = 'sales' and s.active) q),
    'now', jsonb_build_object('cash', (select coalesce(sum(acc_balance(id)), 0) from cash_accounts where active and kind = 'operating'),
      'stock_value', inv->'value', 'supplier_debt', (select coalesce(sum(supplier_debt(id)), 0) from suppliers),
      'low', (select coalesce(jsonb_agg(p.name || coalesce(' — ' || p.size, '') order by p.name), '[]') from products p where p.active and p.min_qty is not null and stock_qty(p.id) < p.min_qty),
      'open_tickets', (select count(*) from service_tickets where status <> 'solved'),
      'to_collect', (select count(*) from installations where status = 'installed' and collected_at is null)));
end $$;

-- ───────────── technician teams ─────────────
-- Every installation goes to one team; a maintenance request reaches the team that installed it.
create table tech_teams (
  id bigint generated always as identity primary key,
  name text not null,
  members bigint[] not null default '{}',     -- technicians in the team
  created_at timestamptz not null default now()
);
alter table installations add column team_id bigint references tech_teams(id) on delete set null;
-- Money from outside an installation can count for a salesperson, like an installation he brought.
alter table other_income add column sales_id uuid references app_users(id);
create trigger audit_tech_teams after insert or update or delete on tech_teams for each row execute function audit_trigger();

create or replace function teams_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('manage');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'member_ids', to_jsonb(t.members),
      'members', coalesce((select jsonb_agg(x.name order by x.name) from technicians x where x.id = any(t.members)), '[]'),
      'jobs', (select count(*) from installations i where i.team_id = t.id)) order by t.name) from tech_teams t), '[]');
end $$;

create or replace function team_save(p_id bigint, p_name text, p_members jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('techs'); tid bigint := p_id;
  ms bigint[] := coalesce((select array_agg(distinct v::bigint) from jsonb_array_elements_text(coalesce(p_members, '[]')) v where v::bigint in (select id from technicians)), '{}');
begin
  if coalesce(trim(p_name), '') = '' then raise exception 'name_required'; end if;
  if tid is null then
    insert into tech_teams (name, members) values (trim(p_name), ms) returning id into tid;
  else
    update tech_teams set name = trim(p_name), members = ms where id = tid;
    if not found then raise exception 'not_found'; end if;
  end if;
  return jsonb_build_object('id', tid);
end $$;

-- Removing a team keeps the name written on its old installations.
create or replace function team_delete(p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('techs');
begin
  delete from tech_teams where id = p_id;
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object('ok', true);
end $$;

-- Hand an installation to a team. A job not yet handed out becomes «distributed»; a later one just changes its team.
create or replace function installation_set_team(p_id bigint, p_team bigint, p_note text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('distribute'); i installations; tm tech_teams; txt text;
begin
  select * into i from installations where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if i.status = 'cancelled' then raise exception 'already_cancelled'; end if;
  select * into tm from tech_teams where id = p_team;
  if not found then raise exception 'team_required'; end if;
  txt := tm.name || coalesce(' — ' || nullif(trim(p_note), ''), '');
  if i.status in ('new', 'seen', 'postponed') then
    perform installation_status(p_id, 'distributed', txt);
  else
    update installations set team_text = txt, updated_at = now() where id = p_id;
    perform log_event(p_id, 'team_set', jsonb_build_object('note', txt));
  end if;
  update installations set team_id = tm.id where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

-- A technician tried by mistake can be removed completely, as long as no money was paid to him.
create or replace function tech_delete(p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('techs');
begin
  if not exists (select 1 from technicians where id = p_id) then raise exception 'not_found'; end if;
  if exists (select 1 from tech_money where tech_id = p_id) then raise exception 'tech_has_money'; end if;
  delete from tech_days where tech_id = p_id;
  delete from tech_week_wages where tech_id = p_id;
  update tech_teams set members = array_remove(members, p_id) where p_id = any(members);
  delete from technicians where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── who an installation or an outside payment counts for ─────────────
create or replace function sales_people() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := me();
begin
  if not (can(u, 'manage') or can(u, 'collect')) then raise exception 'not_allowed:manage' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name) from app_users where role = 'sales' and active), '[]');
end $$;

create or replace function installation_set_sales(p_id bigint, p_sales uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me(); i installations; s app_users;
begin
  if not (can(u, 'collect') or can(u, 'owner')) then raise exception 'not_allowed:collect' using errcode = '42501'; end if;
  select * into i from installations where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  select * into s from app_users where id = p_sales and role = 'sales' and active;
  if not found then raise exception 'not_found'; end if;
  if i.sales_id = s.id then return jsonb_build_object('ok', true); end if;
  update installations set sales_id = s.id, updated_at = now() where id = p_id;
  perform log_event(p_id, 'sales_set', jsonb_build_object('from', (select name from app_users where id = i.sales_id), 'to', s.name));
  perform notify(array[s.id], 'installation_new', 'اتنسبتلك تركيبة ' || i.code, i.customer_name || ' — ' || u.name, 'installation', p_id);
  return jsonb_build_object('ok', true);
end $$;

create or replace function income_set_sales(p_id bigint, p_sales uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := me(); o other_income; s app_users;
begin
  if not (can(u, 'collect') or can(u, 'owner')) then raise exception 'not_allowed:collect' using errcode = '42501'; end if;
  select * into o from other_income where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if p_sales is not null then
    select * into s from app_users where id = p_sales and role = 'sales' and active;
    if not found then raise exception 'not_found'; end if;
  end if;
  update other_income set sales_id = p_sales where id = p_id;
  if p_sales is not null then
    perform notify(array[s.id], 'income', 'اتنسبتلك تحصيلة ' || money_txt(o.amount) || ' جنيه', o.source || ' — ' || u.name, 'other_income', p_id);
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── the real customer on a job ─────────────
-- Jobs are often opened in the receiving engineer's name; once the customer is known, the owner or Mohamed puts the real name and phone,
-- and the warranty follows them.
-- With p_engineer_from_job, the name and phone that were on the job are the receiving engineer's: he becomes (or is found as) a partner and the job is credited to him.
create or replace function installation_customer_set(p_id bigint, p_name text, p_phone text, p_engineer_from_job boolean default false) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('activate'); i installations; ph text := norm_phone(p_phone); eph text; e engineers;
begin
  if coalesce(trim(p_name), '') = '' or length(ph) < 8 then raise exception 'name_phone_required'; end if;
  select * into i from installations where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if i.status = 'cancelled' then raise exception 'bad_state'; end if;
  if p_engineer_from_job then
    eph := norm_phone(i.customer_phone);
    if length(eph) < 8 or eph = ph then raise exception 'name_phone_required'; end if;
    select * into e from engineers where phone = eph;
    if not found then
      insert into engineers (name, phone, created_by) values (trim(i.customer_name), eph, u.id) returning * into e;
      insert into loyalty_cycles (engineer_id) values (e.id);
      perform notify(mgmt_ids(), 'engineer_new', 'عضو جديد في Seven Partners', e.name || '، ' || e.phone, 'engineer', e.id);
    end if;
    if i.engineer_id is distinct from e.id then
      if exists (select 1 from loyalty_entries where installation_id = p_id) then raise exception 'already_counted'; end if;
      update installations set engineer_id = e.id where id = p_id;
      perform log_event(p_id, 'engineer_linked', jsonb_build_object('engineer', e.id));
    end if;
  end if;
  update installations set customer_name = trim(p_name), customer_phone = ph where id = p_id;
  perform log_event(p_id, 'customer_set', jsonb_build_object('from', i.customer_name || ' — ' || i.customer_phone, 'to', trim(p_name) || ' — ' || ph, 'engineer', case when p_engineer_from_job then e.name end));
  perform notify(array_remove(array[i.sales_id], u.id), 'customer_set', 'اتعدل اسم العميل ' || i.code, trim(p_name) || '، ' || u.name, 'installation', p_id);
  if p_engineer_from_job then perform loyalty_count(p_id); end if;
  return jsonb_build_object('ok', true, 'engineer', case when p_engineer_from_job then jsonb_build_object('id', e.id, 'name', e.name) end);
end $$;

-- A job whose money was already collected earlier, outside the system (re-entered to fix the name, the warranty or
-- the engineer). Mana or Mohamed close it as collected with no money: nothing enters a custody, the sales and finance
-- figures leave it out, and an engineer on it counts its devices only.
create or replace function installation_collected_before(p_id bigint, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('activate'); i installations;
begin
  if coalesce(trim(p_note), '') = '' then raise exception 'reason_required'; end if;
  select * into i from installations where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if i.status <> 'installed' or i.collected_at is not null or i.off_system then raise exception 'bad_state'; end if;
  if exists (select 1 from collections where installation_id = p_id) then raise exception 'already_paid_some'; end if;
  update installations set collected_at = now(), off_system = true, collected_before = trim(p_note), updated_at = now() where id = p_id;
  perform log_event(p_id, 'collected_before', jsonb_build_object('note', trim(p_note)));
  perform notify(array_remove(mgmt_ids(), u.id), 'collection', 'اتقفلت ' || i.code || ' على إنها متحصّلة قبل كده',
    coalesce(i.customer_name, '') || '، ' || u.name || ': ' || trim(p_note), 'installation', p_id);
  perform loyalty_count(p_id);
  return jsonb_build_object('ok', true);
end $$;


-- ===== 29_stock.sql =====
-- ───────────── stock groups ─────────────
-- Mana and Youssef make the groups (lists) and put each item in one. «إكسسوارات»-type groups are counted by money:
-- installations never take from them; what was used comes off at the weekly closing.
create or replace function group_save(p_id bigint, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock'); gid bigint := p_id; nm text := trim(coalesce(p->>'name', ''));
begin
  if nm = '' then raise exception 'name_required'; end if;
  if gid is null then
    insert into product_groups (name, sort, consumable) values (nm, coalesce((select max(sort) from product_groups), 0) + 1, coalesce((p->>'consumable')::boolean, false))
    returning id into gid;
  else
    update product_groups set name = nm, consumable = coalesce((p->>'consumable')::boolean, consumable) where id = gid;
    if not found then raise exception 'not_found'; end if;
  end if;
  if p ? 'active' and not (p->>'active')::boolean then
    if exists (select 1 from products where group_id = gid and active) then raise exception 'group_not_empty'; end if;
    update product_groups set active = false where id = gid;
  end if;
  return jsonb_build_object('id', gid);
end $$;

-- Products move between groups (also many at once).
create or replace function products_to_group(p_ids jsonb, p_group bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock');
begin
  if p_group is not null and not exists (select 1 from product_groups where id = p_group and active) then raise exception 'not_found'; end if;
  update products set group_id = p_group where id in (select x::bigint from jsonb_array_elements_text(p_ids) x);
  return jsonb_build_object('ok', true);
end $$;

create or replace function product_group_set(p_product bigint, p_group bigint, p_min numeric) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock');
begin
  update products set group_id = p_group, min_qty = case when p_min is null or p_min <= 0 then null else p_min end, low_alerted = false where id = p_product;
  if not found then raise exception 'not_found'; end if;
  perform stock_low_check(p_product);
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── low stock ─────────────
create or replace function stock_low_check(p_product bigint) returns void language plpgsql security definer set search_path = public as $$
declare pr products; q numeric;
begin
  select * into pr from products where id = p_product;
  if pr.id is null or pr.min_qty is null then return; end if;
  q := stock_qty(p_product);
  if q < pr.min_qty and not pr.low_alerted then
    update products set low_alerted = true where id = p_product;
    perform notify(key_ids(array['owner', 'youssef']), 'stock_low', 'قرب يخلص: ' || pr.name || coalesce(' — ' || pr.size, ''),
      'فاضل ' || trim(to_char(q, 'FM999999990.###')) || ' ' || pr.unit || '، والحد اللي حطيته ' || trim(to_char(pr.min_qty, 'FM999999990.###')), 'stock', p_product);
  elsif q >= pr.min_qty and pr.low_alerted then
    update products set low_alerted = false where id = p_product;
  end if;
end $$;
create or replace function stock_low_trigger() returns trigger language plpgsql security definer set search_path = public as $$
begin perform stock_low_check(new.product_id); return new; end $$;
create trigger stock_low_after after insert on stock_moves for each row execute function stock_low_trigger();

-- ───────────── the count (جرد) ─────────────
-- Youssef (or Mana) counts a group; every difference becomes a «جرد» movement at the average cost, and Mana sees the result.
create or replace function stock_count_save(p_group bigint, p_lines jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock'); l jsonb; pr products; book numeric; cnt numeric; out_lines jsonb := '[]'; total numeric := 0; n int := 0; cid bigint; gname text;
begin
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    if nullif(l->>'counted', '') is null then continue; end if;
    select * into pr from products where id = (l->>'product_id')::bigint and active;
    if pr.id is null then continue; end if;
    book := stock_qty(pr.id); cnt := (l->>'counted')::numeric;
    if cnt < 0 then raise exception 'bad_amount'; end if;
    out_lines := out_lines || jsonb_build_object('product_id', pr.id, 'name', pr.name || coalesce(' — ' || pr.size, ''), 'unit', pr.unit, 'book', book, 'counted', cnt,
      'diff', cnt - book, 'value', round((cnt - book) * pr.avg_cost, 2));
    if cnt <> book then
      insert into stock_moves (product_id, qty, unit_cost, kind, note, by_user) values (pr.id, cnt - book, pr.avg_cost, 'count', 'جرد', u.id);
      total := total + round((cnt - book) * pr.avg_cost, 2); n := n + 1;
    end if;
  end loop;
  if jsonb_array_length(out_lines) = 0 then raise exception 'empty'; end if;
  insert into stock_counts (group_id, lines, diff_value, by_user) values (p_group, out_lines, total, u.id) returning id into cid;
  select name into gname from product_groups where id = p_group;
  perform notify(array_remove(key_ids(array['owner', 'youssef']), u.id), 'stock', 'جرد ' || coalesce(gname, 'المخزن') || ' — ' || u.name,
    case when n = 0 then 'كله مظبوط' else n || ' صنف مختلف — ' || case when total < 0 then 'عجز ' || money_txt(-total) else 'زيادة ' || money_txt(total) end || ' جنيه' end, 'stock', null);
  return jsonb_build_object('id', cid, 'changed', n, 'value', total);
end $$;

create or replace function stock_counts_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('stock');
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'group', g.name, 'by', b.name, 'at', c.at, 'value', c.diff_value,
      'changed', (select count(*) from jsonb_array_elements(c.lines) x where (x->>'diff')::numeric <> 0), 'lines', c.lines) order by c.at desc), '[]')
    from (select * from stock_counts order by at desc limit 20) c left join product_groups g on g.id = c.group_id join app_users b on b.id = c.by_user);
end $$;

-- ───────────── accessories used, at the weekly closing ─────────────
-- For each accessory: how much is left. What is missing leaves the stock at its average cost and counts as a cost of that week.
create or replace function consumables_set(p_week_start date, p_lines jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock'); w weeks := week_row(coalesce(p_week_start, cairo_today())); l jsonb; pr products; book numeric; left_ numeric; total numeric := 0; at_ timestamptz;
begin
  if w.status = 'closed' then raise exception 'week_closed'; end if;
  -- recorded inside the week it belongs to (today if the week is current, else its last day)
  at_ := case when cairo_today() between w.starts_on and w.ends_on then now() else ((w.ends_on + time '18:00') at time zone 'Africa/Cairo') end;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    if nullif(l->>'left', '') is null then continue; end if;
    select p.* into pr from products p join product_groups g on g.id = p.group_id where p.id = (l->>'product_id')::bigint and g.consumable;
    if pr.id is null then continue; end if;
    book := stock_qty(pr.id); left_ := (l->>'left')::numeric;
    if left_ < 0 then raise exception 'bad_amount'; end if;
    if left_ <> book then
      insert into stock_moves (product_id, qty, unit_cost, kind, ref_type, ref_id, note, by_user, at)
      values (pr.id, left_ - book, pr.avg_cost, case when left_ < book then 'consumed' else 'count' end, 'week', w.id, 'خامات مستهلكة', u.id, at_);
      if left_ < book then total := total + round((book - left_) * pr.avg_cost, 2); end if;
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'value', total);
end $$;

create or replace function consumables_used(f date, t date) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(round(sum(-qty * unit_cost), 2), 0) from stock_moves where kind = 'consumed' and (at at time zone 'Africa/Cairo')::date between f and t
$$;

do $$ declare t text; begin
  foreach t in array array['product_groups', 'stock_counts'] loop
    execute format('create trigger audit_%1$s after insert or update or delete on %1$I for each row execute function audit_trigger()', t);
    execute format('create trigger keep_%1$s before delete on %1$I for each row execute function no_delete()', t);
  end loop;
end $$;

-- The items already in stock go to the group their name points to.
update products p set group_id = (select g.id from product_groups g where g.name = case
    when p.name ~ '(مسلوب|مساليب)' then 'مساليب'
    when p.name ~ '(شاتر|شطر)' then 'شطرات خارجية'
    when p.name ~ 'جريل' and p.name ~ 'مربع' then 'جريلات داخلية مربعة'
    when p.name ~ 'جريل' and p.name ~ '(مدور|دائري)' then 'جريلات داخلية مدورة'
    when p.name ~ 'ديكور' then 'أجهزة ديكوري'
    when p.name ~ '(جهاز|شفاط|بلاور)' and p.name ~ 'بلاستيك' then 'أجهزة بلاستيك'
    when p.name ~ '(جهاز|شفاط|بلاور)' and p.name ~ 'معدن' then 'أجهزة معدن'
    when p.name ~ '(بكرة|مسمار|مسامير|سيليكون|شريط|فيشر|خوابير)' then 'إكسسوارات'
  end)
where p.group_id is null;

-- ───────────── the quote names in the stock ─────────────
-- Every device and extra in the quotes is a product by name (no prices here), so a job typed by hand
-- picks the same exact names. A quote name is counted in the stock only once it is received into it.
alter table products add column from_quote boolean not null default false, add column quote_name text;
insert into product_groups (name, sort, consumable) select 'إضافات الكوتيشن', 9, false where not exists (select 1 from product_groups where name = 'إضافات الكوتيشن');

-- How a product reads to the technicians: «بلاور BVN BDTX 150-B (6 بوصة)».
create or replace function product_label(p products) returns text language sql stable set search_path = public as $$
  select trim(p.name) || coalesce(' (' || nullif(trim(p.size), '') || ')', '')
$$;

do $$
declare r record; g_metal bigint; g_plastic bigint; g_decor bigint; g_extra bigint;
begin
  select id into g_metal from product_groups where name = 'أجهزة معدن';
  select id into g_plastic from product_groups where name = 'أجهزة بلاستيك';
  select id into g_decor from product_groups where name = 'أجهزة ديكوري';
  select id into g_extra from product_groups where name = 'إضافات الكوتيشن';
  for r in select * from (values
    ('بلاور BVN BDTX 100-B', '4 بوصة', 'بلاور BVN BDTX مقاس 4 بوصة', 'device', g_metal, 'قطعة'),
    ('بلاور BVN BDTX 125-B', '5 بوصة', 'بلاور BVN BDTX مقاس 5 بوصة', 'device', g_metal, 'قطعة'),
    ('بلاور BVN BDTX 150-B', '6 بوصة', 'بلاور BVN BDTX مقاس 6 بوصة', 'device', g_metal, 'قطعة'),
    ('بلاور BVN BDTX 200-B', '8 بوصة', 'بلاور BVN BDTX مقاس 8 بوصة', 'device', g_metal, 'قطعة'),
    ('بلاور BVN BDTX 250-B', '10 بوصة', 'بلاور BVN BDTX مقاس 10 بوصة', 'device', g_metal, 'قطعة'),
    ('بلاور BVN BDTX 315-B', '12 بوصة', 'بلاور BVN BDTX مقاس 12 بوصة', 'device', g_metal, 'قطعة'),
    ('بلاور BVN BDTX 355-B', '14 بوصة', 'بلاور BVN BDTX مقاس 14 بوصة', 'device', g_metal, 'قطعة'),
    ('بلاور BVN بلاستيك 125', '5 بوصة', 'بلاور BVN بلاستيك مقاس 5 بوصة', 'device', g_plastic, 'قطعة'),
    ('بلاور BVN بلاستيك 150', '6 بوصة', 'بلاور BVN بلاستيك مقاس 6 بوصة', 'device', g_plastic, 'قطعة'),
    ('بلاور BVN بلاستيك 200', '8 بوصة', 'بلاور BVN بلاستيك مقاس 8 بوصة', 'device', g_plastic, 'قطعة'),
    ('بلاور Blauberg 125', '5 بوصة', 'بلاور Blauberg مقاس 5 بوصة', 'device', g_metal, 'قطعة'),
    ('بلاور Blauberg 150', '6 بوصة', 'بلاور Blauberg مقاس 6 بوصة', 'device', g_metal, 'قطعة'),
    ('بلاور Blauberg 200', '8 بوصة', 'بلاور Blauberg مقاس 8 بوصة', 'device', g_metal, 'قطعة'),
    ('بلاور Blauberg 250', '10 بوصة', 'بلاور Blauberg مقاس 10 بوصة', 'device', g_metal, 'قطعة'),
    ('بلاور Blauberg 315', '12 بوصة', 'بلاور Blauberg مقاس 12 بوصة', 'device', g_metal, 'قطعة'),
    ('بلاور Blauberg Turbo 125', '5 بوصة', 'بلاور Blauberg Turbo مقاس 5 بوصة', 'device', g_plastic, 'قطعة'),
    ('بلاور Blauberg Turbo 150', '6 بوصة', 'بلاور Blauberg Turbo مقاس 6 بوصة', 'device', g_plastic, 'قطعة'),
    ('بلاور Blauberg Turbo 200', '8 بوصة', 'بلاور Blauberg Turbo مقاس 8 بوصة', 'device', g_plastic, 'قطعة'),
    ('بلاور Turbo صيني 150', '6 بوصة', 'بلاور Turbo مقاس 6 بوصة', 'device', g_plastic, 'قطعة'),
    ('بلاور Turbo صيني 200', '8 بوصة', 'بلاور Turbo مقاس 8 بوصة', 'device', g_plastic, 'قطعة'),
    ('شفاط Valco ديكوري', null, 'شفاط Valco ديكوري', 'device', g_decor, 'قطعة'),
    ('تأسيسة هود', null, 'تأسيسة هود', 'extra', g_extra, 'قطعة'),
    ('صاج', '5 بوصة', 'صاج 5 بوصة', 'extra', g_extra, 'متر'),
    ('صاج', '6 بوصة', 'صاج 6 بوصة', 'extra', g_extra, 'متر'),
    ('شاتر خارجي', null, 'شاتر خارجي', 'extra', g_extra, 'قطعة'),
    ('جريلة فاينال لوك', null, 'جريلة فاينال لوك', 'extra', g_extra, 'قطعة'),
    ('فتحة كور', null, 'فتحة كور', 'extra', g_extra, 'قطعة'),
    ('مسلوب', null, 'مسلوب', 'extra', g_extra, 'قطعة'),
    ('كوع', null, 'كوع', 'extra', g_extra, 'قطعة')) v(name, size, qname, kind, grp, unit) loop
    if not exists (select 1 from products where quote_name = r.qname) then
      insert into products (name, size, kind, unit, group_id, from_quote, quote_name) values (r.name, r.size, r.kind, r.unit, r.grp, true, r.qname);
    end if;
  end loop;
end $$;

-- The job's description: Mana can add to it or correct it at any time, even after collection; the other partners ask him.
create or replace function installation_details_set(p_id bigint, p_details text, p_devices int) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); i installations;
begin
  -- the other partners' changes wait for Mana (34_approvals.sql)
  if not can(u, 'owner') then return change_request('details', p_id, jsonb_build_object('details', trim(coalesce(p_details, '')), 'devices_count', p_devices)); end if;
  select * into i from installations where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if coalesce(trim(p_details), '') = '' then raise exception 'details_required'; end if;
  update installations set details = trim(p_details), devices_count = greatest(coalesce(p_devices, devices_count), 0), updated_at = now() where id = p_id;
  perform log_event(p_id, 'details_set', jsonb_build_object('before', i.details, 'devices_before', i.devices_count));
  return jsonb_build_object('ok', true);
end $$;

-- Every warranty link with its customer, for Mana to keep: if the system ever moves, the same links
-- (restored from the backup) or a new address with the same keys can be sent to everyone again.
create or replace function warranties_export() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('owner');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('code', i.code, 'customer', i.customer_name, 'phone', w.phone, 'address', i.address,
      'installed_on', i.scheduled_date, 'starts_on', w.starts_on, 'ends_on', w.ends_on, 'status', w.status, 'token', w.token, 'details', i.details,
      'team', coalesce((select name from tech_teams where id = i.team_id), i.team_text), 'sales', s.name) order by w.id)
    from warranties w join installations i on i.id = w.installation_id join app_users s on s.id = i.sales_id), '[]');
end $$;

-- ───────────── Seven Partners: the monthly program ─────────────
-- Each calendar month stands alone. A job counts in the month it was credited (collected, or linked to the
-- engineer later). The month's level comes from the devices in it (two decorative Valco fans make one device),
-- never below the level Mana set for the engineer, and its rate applies to the whole month. When the month
-- ends its points join the balance he can draw at any time; the new month starts from the beginning.
alter table engineers alter column tier set default 'silver';
update engineers set tier = case tier when 'gold' then 'gold' when 'black' then 'elite' when 'elite' then 'elite' else 'silver' end;
alter table loyalty_entries add column units numeric(8, 1), add column floor_level text;
update settings set value = '{"point_value_egp": 0.85, "include_transport": false,
  "levels": {"silver": {"label": "Silver", "rate": 0.05, "min_units": 0}, "gold": {"label": "Gold", "rate": 0.07, "min_units": 6}, "elite": {"label": "Elite", "rate": 0.10, "min_units": 16}}}'
  where key = 'loyalty';

-- Devices that count toward the level: a decorative Valco fan counts as half a device.
create or replace function inst_units(i installations) returns numeric language sql immutable as $$
  select greatest(coalesce(i.devices_count, 0) - coalesce((select sum(coalesce(nullif(substring(l from '(\d+)\s*×'), '')::numeric, 1))
    from regexp_split_to_table(coalesce(i.details, ''), E'\n') l where l ~* 'valco|فالكو'), 0) / 2, 0)
$$;
create or replace function level_rank(l text) returns int language sql immutable as $$ select case l when 'elite' then 3 when 'gold' then 2 else 1 end $$;

-- What a collected job earns points on: what was paid, without transport unless the settings say otherwise.
create or replace function loyalty_base(p_id bigint) returns numeric language plpgsql stable security definer set search_path = public as $$
declare i installations;
begin
  select * into i from installations where id = p_id;
  return greatest((inst_money(p_id)->>'paid')::numeric
    - case when coalesce((select (value->>'include_transport')::boolean from settings where key = 'loyalty'), false) then 0 else i.transport_amount end, 0);
end $$;

create or replace function loyalty_count(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare i installations; cyc bigint; base numeric; e engineers;
begin
  select * into i from installations where id = p_id;
  if i.engineer_id is null or i.collected_at is null or exists (select 1 from loyalty_entries where installation_id = p_id) then return; end if;
  select * into e from engineers where id = i.engineer_id;
  select id into cyc from loyalty_cycles where engineer_id = i.engineer_id and closed_at is null;
  if cyc is null then insert into loyalty_cycles (engineer_id) values (i.engineer_id) returning id into cyc; end if;
  -- devices only: the job counts toward his level, with no points (he already got a discount on it)
  base := case when i.engineer_points then loyalty_base(p_id) else 0 end;
  insert into loyalty_entries (engineer_id, cycle_id, installation_id, base_amount, devices, units, floor_level)
  values (i.engineer_id, cyc, p_id, base, i.devices_count, inst_units(i), coalesce(e.tier, 'silver'));
  perform notify(mgmt_ids(), 'engineer_points', case when i.engineer_points then 'نقاط جديدة للشريك ' else 'تركيبة جديدة للشريك ' end || e.name,
    i.code || ' — ' || case when i.engineer_points then money_txt(base) || ' جنيه تحصيل' else inst_units(i)::text || ' جهاز في المستوى، من غير نقط' end, 'engineer', e.id);
end $$;

-- One month of one engineer: what it earned, at which level, and what the next level would make of it.
create or replace function partner_month(p_engineer bigint, p_month date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s jsonb := (select value from settings where key = 'loyalty'); lv jsonb := s->'levels'; e engineers; v_base numeric; v_units numeric; fl text; earned text; lvl text; rate numeric; nxt text; pv numeric;
begin
  select * into e from engineers where id = p_engineer;
  select coalesce(sum(base_amount), 0), coalesce(sum(coalesce(units, devices)), 0),
         coalesce((array_agg(coalesce(floor_level, 'silver') order by level_rank(coalesce(floor_level, 'silver')) desc))[1], 'silver')
    into v_base, v_units, fl from loyalty_entries where engineer_id = p_engineer and month_of((at at time zone 'Africa/Cairo')::date) = month_of(p_month);
  -- this month's floor is the level Mana set now, or the highest set while it ran
  if month_of(p_month) = month_of(cairo_today()) and level_rank(e.tier) > level_rank(fl) then fl := e.tier; end if;
  earned := case when v_units >= (lv->'elite'->>'min_units')::numeric then 'elite' when v_units >= (lv->'gold'->>'min_units')::numeric then 'gold' else 'silver' end;
  lvl := case when level_rank(earned) >= level_rank(fl) then earned else fl end;
  rate := (lv->lvl->>'rate')::numeric; pv := coalesce((s->>'point_value_egp')::numeric, 0.85);
  nxt := case lvl when 'silver' then 'gold' when 'gold' then 'elite' end;
  return jsonb_build_object('month', month_of(p_month), 'base', v_base, 'units', v_units, 'level', lvl, 'label', lv->lvl->>'label', 'rate', rate,
    'points', round(v_base * rate), 'value', round(round(v_base * rate) * pv, 2),
    'next', case when nxt is null then null else jsonb_build_object('level', nxt, 'label', lv->nxt->>'label', 'rate', (lv->nxt->>'rate')::numeric,
      'units_left', greatest((lv->nxt->>'min_units')::numeric - v_units, 0.5), 'min_units', (lv->nxt->>'min_units')::numeric,
      'points', round(v_base * (lv->nxt->>'rate')::numeric), 'value', round(round(v_base * (lv->nxt->>'rate')::numeric) * pv, 2)) end);
end $$;

create or replace function loyalty_state(p_engineer bigint) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s jsonb := (select value from settings where key = 'loyalty'); pv numeric; e engineers; cur jsonb; earned numeric; drawn numeric; hist jsonb; pend payout_requests;
begin
  select * into e from engineers where id = p_engineer;
  pv := coalesce((s->>'point_value_egp')::numeric, 0.85);
  cur := partner_month(p_engineer, cairo_today());
  select coalesce(sum((partner_month(p_engineer, m)->>'points')::numeric), 0) into earned
    from (select distinct month_of((at at time zone 'Africa/Cairo')::date) m from loyalty_entries where engineer_id = p_engineer) x where m < month_of(cairo_today());
  select coalesce(sum(points), 0) into drawn from payout_requests where engineer_id = p_engineer and status <> 'rejected';
  select coalesce(jsonb_agg(partner_month(p_engineer, m) order by m desc), '[]') into hist
    from (select distinct month_of((at at time zone 'Africa/Cairo')::date) m from loyalty_entries where engineer_id = p_engineer) x where m < month_of(cairo_today());
  select * into pend from payout_requests where engineer_id = p_engineer and status in ('requested', 'confirmed') order by id desc limit 1;
  return jsonb_build_object('tier', e.tier, 'tier_label', s->'levels'->e.tier->>'label', 'point_value', pv, 'levels', s->'levels',
    'available', greatest(earned - drawn, 0), 'available_value', round(greatest(earned - drawn, 0) * pv, 2),
    'month', cur, 'history', hist,
    -- kept for the older screens: what he can draw now
    'points', greatest(earned - drawn, 0), 'value', round(greatest(earned - drawn, 0) * pv, 2),
    'pending_payout', case when pend.id is null then null else jsonb_build_object('id', pend.id, 'status', pend.status, 'at', pend.requested_at, 'points', pend.points, 'amount', pend.amount) end,
    'lifetime', jsonb_build_object('jobs', (select count(*) from loyalty_entries where engineer_id = p_engineer),
      'devices', (select coalesce(sum(coalesce(units, devices)), 0) from loyalty_entries where engineer_id = p_engineer),
      'paid', (select coalesce(sum(amount), 0) from payout_requests where engineer_id = p_engineer and status = 'paid'),
      'points', earned + (cur->>'points')::numeric));
end $$;

create or replace function engineer_view(e engineers, p_full boolean) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', e.id, 'name', e.name, 'phone', e.phone, 'company', e.company, 'tier', e.tier, 'notes', case when p_full then e.notes end,
    'member_no', 'SP-' || lpad(e.id::text, 4, '0'), 'joined_at', e.joined_at, 'token', case when p_full then e.token end,
    'state', loyalty_state(e.id),
    'projects', (select coalesce(jsonb_agg(jsonb_build_object('id', case when p_full then i.id end, 'code', i.code, 'customer', i.customer_name, 'date', i.scheduled_date,
        'devices', i.devices_count, 'address', i.address, 'details', i.details,
        'status', i.status, 'collected', i.collected_at is not null, 'counted', le.id is not null, 'no_points', not i.engineer_points,
        'points', case when le.id is not null then round(le.base_amount * (partner_month(e.id, (le.at at time zone 'Africa/Cairo')::date)->>'rate')::numeric) end,
        'warranty', (select jsonb_build_object('status', w.status, 'starts_on', w.starts_on, 'ends_on', w.ends_on) from warranties w where w.installation_id = i.id),
        'warranty_asked', exists (select 1 from notifications n where n.kind = 'partner_warranty' and n.ref_type = 'installation' and n.ref_id = i.id))
        order by i.scheduled_date desc), '[]')
      from installations i left join loyalty_entries le on le.installation_id = i.id where i.engineer_id = e.id and i.status <> 'cancelled'),
    'payouts', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'status', p.status, 'points', p.points, 'amount', p.amount, 'source', p.source,
        'requested_at', p.requested_at, 'paid_at', p.paid_at) order by p.id desc), '[]') from payout_requests p where p.engineer_id = e.id))
$$;

-- The link opens his page straight away, like the customer's warranty link.
create or replace function partner_view(p_token text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare e engineers;
begin
  select * into e from engineers where token = p_token and active;
  if not found then raise exception 'not_found'; end if;
  return engineer_view(e, false);
end $$;

create or replace function partner_link(p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); e engineers;
begin
  update engineers set token = coalesce(token, new_token()) where id = p_id returning * into e;
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object('token', e.token, 'name', e.name, 'phone', e.phone, 'member_no', 'SP-' || lpad(e.id::text, 4, '0'), 'tier', e.tier);
end $$;

-- A drawing request takes everything available, fixed at that moment.
create or replace function payout_open(e engineers, p_source text, p_by uuid, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare st jsonb := loyalty_state(e.id); r payout_requests; cyc bigint;
begin
  if st->'pending_payout' is not null and st->'pending_payout' <> 'null'::jsonb then raise exception 'payout_pending'; end if;
  if coalesce((st->>'available')::numeric, 0) <= 0 then raise exception 'nothing_to_pay'; end if;
  select id into cyc from loyalty_cycles where engineer_id = e.id and closed_at is null;
  if cyc is null then insert into loyalty_cycles (engineer_id) values (e.id) returning id into cyc; end if;
  insert into payout_requests (engineer_id, cycle_id, source, requested_by, consent_note, points, amount, cutoff)
  values (e.id, cyc, p_source, p_by, p_note, (st->>'available')::numeric, (st->>'available_value')::numeric, now()) returning * into r;
  perform notify(mgmt_ids(), 'payout', 'طلب صرف مكافآت ' || e.name, money_txt((st->>'available_value')::numeric) || ' جنيه' ||
    case when p_source = 'admin' then '، أُدخل بالنيابة' else '، من صفحة الشريك' end, 'engineer', e.id);
  return jsonb_build_object('id', r.id, 'points', r.points, 'amount', r.amount);
end $$;

create or replace function partner_payout_request(p_token text) returns jsonb language plpgsql security definer set search_path = public as $$
declare e engineers;
begin
  select * into e from engineers where token = p_token and active;
  if not found then raise exception 'not_found'; end if;
  return payout_open(e, 'portal', null, null);
end $$;

create or replace function payout_confirm(p_id bigint, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); r payout_requests;
begin
  select * into r from payout_requests where id = p_id for update;
  if r.status <> 'requested' then raise exception 'bad_state'; end if;
  update payout_requests set status = 'confirmed', confirmed_by = u.id, confirmed_at = now(), consent_note = concat_ws(' / ', consent_note, nullif(trim(p_note), '')) where id = p_id;
  return jsonb_build_object('ok', true, 'amount', r.amount);
end $$;

create or replace function payout_pay(p_id bigint, p_account bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('collect'); r payout_requests; a cash_accounts; e engineers;
begin
  select * into r from payout_requests where id = p_id for update;
  if r.status not in ('requested', 'confirmed') then raise exception 'bad_state'; end if;
  select * into a from cash_accounts where id = p_account and active and kind = 'operating';
  if not found or a.holder_id is distinct from u.id then raise exception 'not_your_account' using errcode = '42501'; end if;
  select * into e from engineers where id = r.engineer_id;
  update payout_requests set status = 'paid', paid_by = u.id, paid_at = now(), account_id = p_account,
    confirmed_by = coalesce(confirmed_by, u.id), confirmed_at = coalesce(confirmed_at, now()) where id = p_id;
  perform expense_write(u, p_account, r.amount, 'كاش باك مهندسين', 'مكافآت Seven Partners — ' || e.name, cairo_today(), 'engineer', e.id, null, 'cashback', false);
  perform notify(mgmt_ids(), 'payout_paid', 'اتصرفت مكافآت ' || e.name, money_txt(r.amount) || ' جنيه من ' || a.label || '، ' || u.name, 'engineer', e.id);
  return jsonb_build_object('ok', true);
end $$;

-- The engineer asks for a customer's warranty to be activated; Mana and Mohamed check and activate it.
create or replace function partner_warranty_request(p_token text, p_code text) returns jsonb language plpgsql security definer set search_path = public as $$
declare e engineers; i installations;
begin
  select * into e from engineers where token = p_token and active;
  if not found then raise exception 'not_found'; end if;
  select * into i from installations where code = p_code and engineer_id = e.id;
  if not found then raise exception 'not_found'; end if;
  if exists (select 1 from warranties where installation_id = i.id) then raise exception 'already_active'; end if;
  if not exists (select 1 from notifications where kind = 'partner_warranty' and ref_type = 'installation' and ref_id = i.id and at > now() - interval '1 day') then
    perform notify(key_ids(array['owner', 'mohamed']), 'partner_warranty', 'الشريك ' || e.name || ' يطلب تفعيل ضمان', i.code || ' — ' || i.customer_name, 'installation', i.id);
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- Mana raises (or lowers) the level an engineer starts every month at.
create or replace function partner_set_level(p_id bigint, p_level text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); e engineers;
begin
  if p_level not in ('silver', 'gold', 'elite') then raise exception 'bad_state'; end if;
  update engineers set tier = p_level where id = p_id returning * into e;
  if not found then raise exception 'not_found'; end if;
  perform notify(mgmt_ids(), 'engineer_level', 'مستوى ' || e.name || ': ' || initcap(p_level), u.name, 'engineer', e.id);
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── «مخزون قديم»: a frozen copy of the stock before the new count (2026-12-18), for comparison only ─────────────
create table if not exists stock_old (
  product_id bigint primary key references products(id),
  group_name text,
  name text not null,
  size text,
  unit text not null,
  qty numeric(12, 3) not null,
  unit_cost numeric(14, 4) not null default 0,
  taken_at timestamptz not null default now()
);
alter table stock_old enable row level security;
revoke all on public.stock_old from anon, authenticated;
do $$ begin
  if not exists (select 1 from pg_trigger where tgname = 'keep_stock_old') then
    create trigger keep_stock_old before delete on stock_old for each row execute function no_delete();
  end if;
end $$;
insert into stock_old (product_id, group_name, name, size, unit, qty, unit_cost)
select p.id, g.name, p.name, p.size, p.unit, stock_qty(p.id), p.avg_cost
from products p left join product_groups g on g.id = p.group_id
where not exists (select 1 from stock_old);
create or replace function stock_old_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('stock');
begin
  return jsonb_build_object('taken_at', (select max(taken_at) from stock_old),
    'items', (select coalesce(jsonb_agg(jsonb_build_object('product_id', o.product_id, 'group', o.group_name, 'name', o.name, 'size', o.size, 'unit', o.unit,
        'old_qty', o.qty, 'now_qty', stock_qty(o.product_id), 'unit_cost', o.unit_cost) order by o.group_name nulls last, o.name, o.size), '[]')
      from stock_old o));
end $$;
-- ───────────── Youssef's nightly review of the day's installations, and the day close ─────────────
-- The devices stay as they were delivered in the collection. For each device Youssef says only which core hole it sat on
-- (or back to back), and the stock is corrected from that, with no exceptions:
--   the reducer goes from the device size down to the hole (10 on 6 → «مسلوب من 10 إلى 6»; with no direct one, two that meet:
--   10 on 4 → 10→8 and 8→4); the duct is the hole size, as many metres as the collection had (one «علب صاج» = one metre);
--   back to back: no duct, no reducer. Grilles and the other extras stay as collected. Anything installed but missing from the
--   collection is an add request that Mana approves. «قفل اليوم» closes the day; at 21:00 Cairo an open day is told to management.
create table install_review (
  installation_id bigint primary key references installations(id),
  units jsonb not null default '[]',              -- one per device: {"product_id": 34, "fan": 10, "hole": 6, "b2b": false}
  lines jsonb not null default '[]',              -- what the units take from the stock: [{"product_id": 19, "qty": 1}, …]
  warranty text check (warranty in ('both', 'device', 'install')),
  pre_installed boolean not null default false,
  flags jsonb not null default '[]',
  reviewed_by uuid references app_users(id), reviewed_at timestamptz,
  updated_by uuid references app_users(id), updated_at timestamptz not null default now()
);
create table stock_day_close (
  day date primary key,
  closed_by uuid not null references app_users(id),
  closed_at timestamptz not null default now(),
  installs int not null default 0,
  flagged int not null default 0,
  notes jsonb not null default '[]'
);
create table stock_add_requests (
  id bigint generated always as identity primary key,
  installation_id bigint not null references installations(id),
  product_id bigint not null references products(id),
  qty numeric(12, 3) not null check (qty > 0),
  note text,
  status text not null default 'pending' check (status in ('pending', 'approved', 'refused')),
  requested_by uuid not null references app_users(id), requested_at timestamptz not null default now(),
  decided_by uuid references app_users(id), decided_at timestamptz
);
do $$ declare t text; begin
  foreach t in array array['install_review', 'stock_day_close', 'stock_add_requests'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('create trigger audit_%s after insert or update or delete on %I for each row execute function audit_trigger()', t, t);
    execute format('create trigger keep_%s before delete on %I for each row execute function no_delete()', t, t);
  end loop;
end $$;
insert into settings (key, value) values ('review_start', to_jsonb(cairo_today()::text)) on conflict (key) do nothing;

create or replace function ar_nums(t text) returns int[] language sql immutable as $$
  select coalesce(array(select m[1]::int from regexp_matches(translate(coalesce(t, ''), '٠١٢٣٤٥٦٧٨٩', '0123456789'), '(\d+)', 'g') m), '{}'::int[])
$$;
-- a duct or a reducer, as the collection wrote it (the quote's «صاج» in metres, a plain «مسلوب») or as a stock item
create or replace function is_duct(p products) returns boolean language sql immutable as $$
  select p.name like 'علب صاج%' or (p.kind = 'extra' and p.from_quote and p.name = 'صاج')
$$;
create or replace function is_reducer(p products) returns boolean language sql immutable as $$
  select p.name like 'مسلوب%'
$$;
create or replace function review_units_ok(p jsonb) returns boolean language sql immutable as $$
  select jsonb_typeof(p) = 'array' and jsonb_array_length(p) > 0 and not exists (select 1 from jsonb_array_elements(p) u
    where not coalesce((u->>'b2b')::boolean, false) and nullif(u->>'hole', '') is null)
$$;
-- the reducers from a to b: the direct one, or two that meet (the biggest size in between first); null when there are none
create or replace function reducer_path(a int, b int) returns bigint[] language plpgsql stable security definer set search_path = public as $$
declare r bigint; m int; x bigint; y bigint;
begin
  select id into r from products where active and name like 'مسلوب من%' and ar_nums(name) = array[a, b] order by id limit 1;
  if r is not null then return array[r]; end if;
  for m in select generate_series(a - 1, b + 1, -1) loop
    select id into x from products where active and name like 'مسلوب من%' and ar_nums(name) = array[a, m] order by id limit 1;
    select id into y from products where active and name like 'مسلوب من%' and ar_nums(name) = array[m, b] order by id limit 1;
    if x is not null and y is not null then return array[x, y]; end if;
  end loop;
  return null;
end $$;
-- the job's devices, one line per piece, as they left with the collection
create or replace function review_devices(p_id bigint) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('product_id', p.id, 'name', p.name, 'fan', (ar_nums(p.size))[1]) order by x.id, g), '[]')
  from installation_items x join products p on p.id = x.product_id, generate_series(1, greatest(1, round(x.qty)::int)) g
  where x.installation_id = p_id and p.kind = 'device'
$$;
-- what the units take from the stock, and what could not be worked out
create or replace function review_lines(p_id bigint, p_units jsonb, out lines jsonb, out notes jsonb) language plpgsql stable security definer set search_path = public as $$
declare u jsonb; fan int; hole int; path bigint[]; pid bigint; meters numeric; n int; acc jsonb := '{}'; nts text[] := '{}'; duct bigint; k text;
begin
  select coalesce(sum(x.qty), 0) into meters from installation_items x join products p on p.id = x.product_id where x.installation_id = p_id and is_duct(p);
  n := (select count(*) from jsonb_array_elements(p_units) e where not coalesce((e->>'b2b')::boolean, false));
  for u in select * from jsonb_array_elements(p_units) loop
    if coalesce((u->>'b2b')::boolean, false) then continue; end if;
    fan := nullif(u->>'fan', '')::int; hole := nullif(u->>'hole', '')::int;
    if hole is null then continue; end if;
    if fan is not null and fan > hole then
      path := reducer_path(fan, hole);
      if path is null then nts := nts || ('مفيش مسلوب من ' || fan || ' إلى ' || hole || ' في الأصناف');
      else foreach pid in array path loop acc := jsonb_set(acc, array[pid::text], to_jsonb(coalesce((acc->>pid::text)::numeric, 0) + 1)); end loop; end if;
    elsif fan is not null and fan < hole then nts := nts || ('فتحة الكور ' || hole || ' أكبر من الجهاز ' || fan);
    end if;
    if meters > 0 then
      select id into duct from products where active and name like 'علب صاج%' and (ar_nums(size))[1] = hole order by id limit 1;
      if duct is null then nts := nts || ('مفيش علب صاج ' || hole || ' بوصة في الأصناف');
      else acc := jsonb_set(acc, array[duct::text], to_jsonb(round(coalesce((acc->>duct::text)::numeric, 0) + meters / n, 2))); end if;
    end if;
  end loop;
  lines := (select coalesce(jsonb_agg(jsonb_build_object('product_id', key::bigint, 'qty', value::numeric)), '[]') from jsonb_each_text(acc));
  notes := to_jsonb(nts);
end $$;

-- The stock leaves once, when the job is marked installed. After Youssef's review, the collection's duct and reducer lines
-- give way to what the core holes call for; the devices and the extras leave as collected.
-- (This replaces the stock_deduct in 25_finance_logic.sql.)
create or replace function stock_deduct(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare i installations; it record; k record; cost numeric := 0; short text[] := '{}'; r install_review; reviewed boolean;
begin
  select * into i from installations where id = p_id for update;
  if i.stock_done_at is not null or not exists (select 1 from installation_items where installation_id = p_id) then return; end if;
  select * into r from install_review where installation_id = p_id;
  reviewed := r.installation_id is not null and review_units_ok(r.units);
  -- a name that came from the quotes and was never received into the stock is not counted (a service like «فتحة كور», or a device not tracked yet)
  for it in select x.product_id, x.qty, p.avg_cost from installation_items x join products p on p.id = x.product_id where x.installation_id = p_id
      and not (reviewed and (is_duct(p) or is_reducer(p)))
      and (not p.from_quote or exists (select 1 from stock_moves sm where sm.product_id = p.id and sm.kind in ('opening', 'purchase', 'adjust', 'count')))
    union all
    select (l->>'product_id')::bigint, (l->>'qty')::numeric, p.avg_cost from jsonb_array_elements(case when reviewed then r.lines else '[]' end) l
      join products p on p.id = (l->>'product_id')::bigint
    union all   -- what Mana approved on top of the collection (the collection itself stays as the customer was billed)
    select q.product_id, q.qty, p.avg_cost from stock_add_requests q join products p on p.id = q.product_id where q.installation_id = p_id and q.status = 'approved' loop
    insert into stock_moves (product_id, qty, unit_cost, kind, ref_type, ref_id, by_user) values (it.product_id, -it.qty, it.avg_cost, 'install', 'installation', p_id, auth.uid());
    cost := cost + it.qty * it.avg_cost;
    for k in select kp.part_id, kp.qty * it.qty q2, p.avg_cost from kit_parts kp join products p on p.id = kp.part_id where kp.device_id = it.product_id loop
      insert into stock_moves (product_id, qty, unit_cost, kind, ref_type, ref_id, by_user) values (k.part_id, -k.q2, k.avg_cost, 'install', 'installation', p_id, auth.uid());
      cost := cost + k.q2 * k.avg_cost;
    end loop;
  end loop;
  update installations set cost_snapshot = round(cost, 2), stock_done_at = now() where id = p_id;
  select array_agg(p.name || ' (' || stock_qty(p.id) || ')') into short from products p
    where stock_qty(p.id) < 0 and exists (select 1 from stock_moves m where m.product_id = p.id and m.ref_type = 'installation' and m.ref_id = p_id);
  if cardinality(short) > 0 then
    perform notify(key_ids(array['owner', 'youssef']) || mgmt_ids(), 'stock_short', 'نقص في المخزن بعد ' || i.code, array_to_string(short, '، '), 'stock', null);
  end if;
end $$;

create or replace function review_job(i installations) returns jsonb language sql stable security definer set search_path = public as $$
  with r as (select * from install_review where installation_id = i.id)
  select jsonb_build_object('id', i.id, 'code', i.code, 'time', i.time_text, 'customer', i.customer_name, 'address', i.address, 'team', i.team_text,
    'devices', review_devices(i.id),
    'units', (select r.units from r),
    -- what stays as collected: everything but the devices, the ducts and the reducers
    'extras', (select coalesce(jsonb_agg(jsonb_build_object('name', p.name, 'size', p.size, 'qty', x.qty, 'unit', p.unit) order by p.name), '[]')
      from installation_items x join products p on p.id = x.product_id where x.installation_id = i.id and p.kind <> 'device' and not is_duct(p) and not is_reducer(p)),
    'collected', (select coalesce(jsonb_agg(jsonb_build_object('name', p.name, 'size', p.size, 'qty', x.qty, 'unit', p.unit) order by p.name), '[]')
      from installation_items x join products p on p.id = x.product_id where x.installation_id = i.id and (is_duct(p) or is_reducer(p))),
    'meters', (select coalesce(sum(x.qty), 0) from installation_items x join products p on p.id = x.product_id where x.installation_id = i.id and is_duct(p)),
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('name', p.name, 'size', p.size, 'qty', (l->>'qty')::numeric, 'unit', p.unit) order by p.name), '[]')
      from r, jsonb_array_elements(r.lines) l join products p on p.id = (l->>'product_id')::bigint),
    'flags', coalesce((select r.flags from r), '[]'),
    'requests', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'name', p.name, 'size', p.size, 'qty', q.qty, 'note', q.note, 'status', q.status) order by q.id), '[]')
      from stock_add_requests q join products p on p.id = q.product_id where q.installation_id = i.id),
    'reviewed_at', (select r.reviewed_at from r))
$$;

create or replace function review_list(p_day date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('stock'); d date := coalesce(p_day, cairo_today()); st date := coalesce(setting('review_start', 'null') #>> '{}', cairo_today()::text)::date;
begin
  return jsonb_build_object('day', d, 'today', cairo_today(), 'can_decide', can(u, 'owner'),
    'closed', (select jsonb_build_object('by', a.name, 'at', c.closed_at, 'installs', c.installs, 'flagged', c.flagged) from stock_day_close c join app_users a on a.id = c.closed_by where c.day = d),
    'open_days', (select coalesce(jsonb_agg(x.day order by x.day), '[]') from (
        select distinct i.scheduled_date as day from installations i
        where i.status = 'installed' and not i.off_system and i.scheduled_date between greatest(st, cairo_today() - 14) and cairo_today()
          and not exists (select 1 from install_review r where r.installation_id = i.id and r.reviewed_at is not null)) x),
    'late', (select count(*) from installations i where i.scheduled_date = d and i.status = 'installed' and not i.off_system
          and exists (select 1 from stock_day_close c where c.day = d)
          and not exists (select 1 from install_review r where r.installation_id = i.id and r.reviewed_at is not null)),
    'pending', (select count(*) from installations i where i.scheduled_date = d and not i.off_system and i.status in ('new', 'seen', 'distributed')),
    -- Mana sees every add request waiting for him, whatever the day
    'requests', case when can(u, 'owner') then (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'job', i.code, 'job_id', i.id, 'customer', i.customer_name,
        'name', p.name, 'size', p.size, 'qty', q.qty, 'note', q.note, 'by', a.name, 'at', q.requested_at) order by q.id), '[]')
      from stock_add_requests q join installations i on i.id = q.installation_id join products p on p.id = q.product_id join app_users a on a.id = q.requested_by
      where q.status = 'pending') end,
    'jobs', (select coalesce(jsonb_agg(review_job(i) order by i.time_text nulls last, i.id), '[]') from installations i
             where i.scheduled_date = d and i.status = 'installed' and not i.off_system));
end $$;

-- what can be asked for: stock items only (no quote services, no company tools, nothing counted by money)
create or replace function review_catalog() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('stock');
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'size', p.size, 'unit', p.unit, 'group', g.name, 'qty', stock_qty(p.id))
            order by coalesce(g.sort, 999), p.name, (ar_nums(p.size))[1] nulls first), '[]')
          from products p left join product_groups g on g.id = p.group_id
          where p.active and not coalesce(g.consumable, false) and coalesce(g.name, '') not in ('إضافات الكوتيشن', 'أصول الشركة'));
end $$;

-- Youssef saves the core hole of each device (p_spec: {"units": [{"hole": 6}, {"b2b": true}, …]} in the order of the devices).
-- The stock already taken for the job is put back and taken again from the corrected lines. p_items is not used.
create or replace function review_save(p_id bigint, p_spec jsonb, p_items jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock'); i installations; dev jsonb := review_devices(p_id); un jsonb; k int := 0; units jsonb := '[]'; h int; b boolean; res record;
begin
  select * into i from installations where id = p_id for update;
  if not found or i.off_system or i.status <> 'installed' then raise exception 'not_found'; end if;
  if exists (select 1 from install_review r where r.installation_id = p_id and r.reviewed_at is not null) then raise exception 'day_closed'; end if;
  if jsonb_array_length(dev) = 0 then raise exception 'no_devices'; end if;
  for un in select * from jsonb_array_elements(dev) loop
    b := coalesce((p_spec->'units'->k->>'b2b')::boolean, false); h := nullif(p_spec->'units'->k->>'hole', '')::int;
    if h is not null and h not in (4, 5, 6, 8, 10, 12) then raise exception 'bad_state'; end if;
    units := units || jsonb_build_array(un || jsonb_build_object('hole', case when b then null else h end, 'b2b', b));
    k := k + 1;
  end loop;
  select * into res from review_lines(p_id, units);
  insert into install_review (installation_id, units, lines, flags, updated_by, updated_at) values (p_id, units, res.lines, res.notes, u.id, now())
  on conflict (installation_id) do update set units = excluded.units, lines = excluded.lines, flags = excluded.flags, updated_by = u.id, updated_at = now();
  if review_units_ok(units) then
    if i.stock_done_at is not null then perform stock_return(p_id); end if;
    perform stock_deduct(p_id);
    perform log_event(p_id, 'review_saved', jsonb_build_object('units', units, 'lines', res.lines));
  end if;
  return review_job((select x from installations x where x.id = p_id));
end $$;

-- Something installed but not in the collection: Youssef asks, Mana approves, and only then does it leave the stock
create or replace function review_request_add(p_id bigint, p_product bigint, p_qty numeric, p_note text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock'); i installations; p products; rid bigint;
begin
  select * into i from installations where id = p_id;
  if not found or i.off_system or i.status <> 'installed' then raise exception 'not_found'; end if;
  select * into p from products where id = p_product and active;
  if not found then raise exception 'not_found'; end if;
  if coalesce(p_qty, 0) <= 0 then raise exception 'bad_amount'; end if;
  insert into stock_add_requests (installation_id, product_id, qty, note, requested_by) values (p_id, p_product, p_qty, nullif(trim(coalesce(p_note, '')), ''), u.id) returning id into rid;
  perform notify(array_remove(key_ids(array['owner']), u.id), 'stock_add', 'طلب إضافة من ' || u.name || ' — ' || i.code,
    p.name || coalesce(' ' || p.size, '') || ' × ' || trim(to_char(p_qty, 'FM999990.###')) || coalesce(' — ' || nullif(trim(coalesce(p_note, '')), ''), ''), 'review', null);
  return jsonb_build_object('ok', true, 'id', rid, 'job', review_job(i));
end $$;
create or replace function review_request_decide(p_req bigint, p_ok boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); q stock_add_requests; i installations; p products;
begin
  select * into q from stock_add_requests where id = p_req for update;
  if not found or q.status <> 'pending' then raise exception 'not_found'; end if;
  update stock_add_requests set status = case when p_ok then 'approved' else 'refused' end, decided_by = u.id, decided_at = now() where id = p_req;
  select * into i from installations where id = q.installation_id for update;
  select * into p from products where id = q.product_id;
  if p_ok then
    if i.stock_done_at is not null then perform stock_return(i.id); end if;
    perform stock_deduct(i.id);
    perform log_event(i.id, 'stock_added', jsonb_build_object('product', p.name, 'size', p.size, 'qty', q.qty));
  end if;
  perform notify(array[q.requested_by], 'stock_add', case when p_ok then 'اتوافق على الإضافة — ' else 'اترفضت الإضافة — ' end || i.code,
    p.name || coalesce(' ' || p.size, '') || ' × ' || trim(to_char(q.qty, 'FM999990.###')), 'review', null);
  return jsonb_build_object('ok', true);
end $$;

-- closes the day: every device needs its core hole; notes (a reducer or duct missing from the items) go to management with the close
create or replace function review_close(p_day date) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('stock'); i record; n int := 0; bad int := 0; fl jsonb; lines text[] := '{}'; new_notes jsonb := '[]'; missing text[] := '{}';
  was stock_day_close; late boolean; todo bigint[];
begin
  if p_day > cairo_today() then raise exception 'future_day'; end if;
  select * into was from stock_day_close where day = p_day;
  late := was.day is not null;
  todo := array(select i2.id from installations i2 where i2.scheduled_date = p_day and i2.status = 'installed' and not i2.off_system
    and not exists (select 1 from install_review r where r.installation_id = i2.id and r.reviewed_at is not null) order by i2.id);
  if late and cardinality(todo) = 0 then raise exception 'already_closed'; end if;
  for i in select x.* from installations x where x.id = any(todo) order by x.id loop
    if jsonb_array_length(review_devices(i.id)) > 0
       and not exists (select 1 from install_review r where r.installation_id = i.id and review_units_ok(r.units)) then missing := missing || i.code; end if;
  end loop;
  if cardinality(missing) > 0 then raise exception 'spec_missing:%', array_to_string(missing, '، '); end if;
  for i in select x.* from installations x where x.id = any(todo) order by x.id loop
    n := n + 1;
    insert into install_review (installation_id, reviewed_by, reviewed_at, updated_by) values (i.id, u.id, now(), u.id)
    on conflict (installation_id) do update set reviewed_by = u.id, reviewed_at = now();
    select coalesce(r.flags, '[]') into fl from install_review r where r.installation_id = i.id;
    if jsonb_array_length(fl) > 0 then
      bad := bad + 1; lines := lines || (i.code || ': ' || (fl->>0));
      new_notes := new_notes || jsonb_build_array(jsonb_build_object('id', i.id, 'code', i.code, 'flags', fl));
    end if;
  end loop;
  if late then
    update stock_day_close set installs = installs + n, flagged = flagged + bad, notes = stock_day_close.notes || new_notes where day = p_day;
  else
    insert into stock_day_close (day, closed_by, installs, flagged, notes) values (p_day, u.id, n, bad, new_notes);
  end if;
  perform notify(array_remove(mgmt_ids(), u.id), 'stock_review',
    u.name || case when late then ' راجع تركيبات متأخرة يوم ' else ' قفل مخزن يوم ' end || to_char(p_day, 'DD/MM'),
    case when n = 0 then 'مفيش تركيبات في اليوم ده' when bad = 0 then n || ' تركيبة، كلها مظبوطة'
      else n || ' تركيبة، ' || bad || ' فيها ملاحظات — ' || array_to_string(lines, ' | ') end, 'review', null);
  return jsonb_build_object('ok', true, 'installs', n, 'flagged', bad);
end $$;

create or replace function review_night_check() returns int language plpgsql security definer set search_path = public as $$
declare d date; days text[] := '{}'; today date := cairo_today(); st date := coalesce(setting('review_start', 'null') #>> '{}', cairo_today()::text)::date;
begin
  if extract(hour from now() at time zone 'Africa/Cairo') < 21 then return 0; end if;
  if coalesce(setting('review_night_told', 'null') #>> '{}', '') = today::text then return 0; end if;
  for d in select distinct i.scheduled_date from installations i
           where i.status = 'installed' and not i.off_system and i.scheduled_date between greatest(st, today - 7) and today
             and not exists (select 1 from install_review r where r.installation_id = i.id and r.reviewed_at is not null) order by 1 loop
    days := days || to_char(d, 'DD/MM');
  end loop;
  insert into settings (key, value) values ('review_night_told', to_jsonb(today::text)) on conflict (key) do update set value = excluded.value;
  if cardinality(days) = 0 then return 0; end if;
  perform notify(mgmt_ids(), 'stock_review', 'المخزن لسه ما اتقفلش',
    'أيام لسه مفتوحة: ' || array_to_string(days, '، ') || '. المخزن لازم يتقفل يوم بيوم.', 'review', null);
  return cardinality(days);
end $$;


-- ===== 31_fleet.sql =====
-- ───────────── the vans, live ─────────────
-- Each team leader's phone runs the free Traccar Client app, which posts its position to the seven-track edge
-- function every half minute; the function calls fleet_ping. Management sees the vans on a map, where each is
-- heading, how far it is and when it should arrive; arrivals and departures are noticed here, not tapped by anyone.

alter table installations add column geo_lat double precision, add column geo_lon double precision;   -- from a short map link, expanded once by seven-track
alter table tech_teams add column track_token text unique, add column last_at timestamptz, add column last_lat double precision, add column last_lon double precision,
  add column last_speed numeric(6, 1), add column last_acc numeric(7, 1), add column last_batt int;

create table team_positions (
  id bigint generated always as identity primary key,
  team_id bigint not null references tech_teams(id),
  at timestamptz not null,
  lat double precision not null, lon double precision not null,
  speed numeric(6, 1), accuracy numeric(7, 1), battery int
);
create index on team_positions (team_id, at desc);

create table team_events (
  id bigint generated always as identity primary key,
  team_id bigint not null references tech_teams(id),
  at timestamptz not null default now(),
  kind text not null check (kind in ('left_base', 'arrived', 'left', 'back_base', 'speeding')),
  installation_id bigint references installations(id),
  lat double precision, lon double precision,
  speed numeric(6, 1)                        -- km/h, for speeding
);
create index on team_events (team_id, at desc);

-- metres between two points
create or replace function geo_m(lat1 double precision, lon1 double precision, lat2 double precision, lon2 double precision) returns double precision language sql immutable as $$
  select 2 * 6371000 * asin(sqrt(sin(radians(lat2 - lat1) / 2) ^ 2 + cos(radians(lat1)) * cos(radians(lat2)) * sin(radians(lon2 - lon1) / 2) ^ 2))
$$;

-- the coordinates a map link carries, if it carries any (links shortened by Google do not)
create or replace function inst_coords(i installations) returns jsonb language sql immutable as $$
  select case when i.geo_lat is not null then jsonb_build_object('lat', i.geo_lat, 'lon', i.geo_lon)
    when m is null then null else jsonb_build_object('lat', m[1]::double precision, 'lon', m[2]::double precision) end
  from (select regexp_match(coalesce(i.location_url, ''), '(-?\d{1,2}\.\d{2,}),\s*(-?\d{1,3}\.\d{2,})') m) x
$$;
-- a short link of a job of this team today that still needs expanding, for the edge function to resolve
create or replace function fleet_short_link(p_token text) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', i.id, 'url', i.location_url) from installations i join tech_teams t on t.id = i.team_id
  where t.track_token = p_token and i.scheduled_date >= cairo_today() - 1 and i.status not in ('cancelled') and i.geo_lat is null
    and i.location_url ~* 'goo\.gl|maps\.app|g\.page|short' and inst_coords(i) is null order by i.scheduled_date, i.id limit 1
$$;
create or replace function inst_geo_set(p_id bigint, p_lat double precision, p_lon double precision) returns void language sql security definer set search_path = public as $$
  update installations set geo_lat = p_lat, geo_lon = p_lon where id = p_id and geo_lat is null
$$;

-- today's jobs of a team, in the day's order, with coordinates and where the team stands with each
create or replace function fleet_team_jobs(p_team bigint) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'code', i.code, 'customer', i.customer_name, 'address', i.address, 'time', i.time_text,
      'status', i.status, 'coords', inst_coords(i),
      'arrived_at', (select max(at) from team_events e where e.installation_id = i.id and e.kind = 'arrived'),
      'left_at', (select max(at) from team_events e where e.installation_id = i.id and e.kind = 'left')) order by i.time_text nulls last, i.id), '[]')
  from installations i where i.team_id = p_team and i.scheduled_date = cairo_today() and i.status in ('distributed', 'installed')
$$;

-- Road distance is taken as 1.3 × the straight line, at Cairo's usual 22 km/h.
create or replace function fleet_eta(d_m double precision) returns jsonb language sql immutable as $$
  select jsonb_build_object('km', round((d_m * 1.3 / 1000)::numeric, 1), 'min', greatest(1, round(d_m * 1.3 / 1000 / 22 * 60)))
$$;
create or replace function fleet_eta_txt(d_m double precision) returns text language sql immutable as $$
  select 'قدامه ' || (fleet_eta(d_m)->>'km') || ' كم، حوالي ' || (fleet_eta(d_m)->>'min') || ' دقيقة'
$$;
-- the first job of the day the team has not reached yet
create or replace function fleet_next_job(p_team bigint) returns jsonb language sql stable security definer set search_path = public as $$
  select j from jsonb_array_elements(fleet_team_jobs(p_team)) j where j->>'arrived_at' is null order by (j->>'id')::bigint limit 1
$$;

create or replace function fleet_last_kind(p_team bigint) returns text language sql stable security definer set search_path = public as $$
  select kind from team_events where team_id = p_team and kind <> 'speeding' and (at at time zone 'Africa/Cairo')::date = cairo_today() order by at desc, id desc limit 1
$$;
-- when the team last set off (from the warehouse or from a customer) today
create or replace function fleet_trip_start(p_team bigint) returns timestamptz language sql stable security definer set search_path = public as $$
  select at from team_events where team_id = p_team and kind in ('left_base', 'left') and (at at time zone 'Africa/Cairo')::date = cairo_today() order by at desc limit 1
$$;
-- «3 تركيبات، خرج 9:12، 7 ساعات بره»
create or replace function fleet_day_txt(p_team bigint) returns text language sql stable security definer set search_path = public as $$
  select (select count(*) from team_events where team_id = p_team and kind = 'arrived' and (at at time zone 'Africa/Cairo')::date = cairo_today())::text || ' تركيبات'
    || coalesce((select '، خرج ' || to_char(min(at) at time zone 'Africa/Cairo', 'HH24:MI') || '، ' || round(extract(epoch from (now() - min(at))) / 3600, 1)::text || ' ساعة بره'
        from team_events where team_id = p_team and kind = 'left_base' and (at at time zone 'Africa/Cairo')::date = cairo_today()), '')
    || coalesce((select '، سرعة زايدة ' || count(*)::text || ' مرة' from team_events where team_id = p_team and kind = 'speeding' and (at at time zone 'Africa/Cairo')::date = cairo_today() having count(*) > 0), '')
$$;

-- One position from a phone. Called by the edge function with the team's token; everything else is worked out here.
create or replace function fleet_ping(p_token text, p_lat double precision, p_lon double precision, p_speed numeric, p_acc numeric, p_batt int, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare t tech_teams; base jsonb; j jsonb; nxt jsonb; d double precision; lim numeric; at_ts timestamptz := coalesce(p_at, now()); near_base boolean; was_near_base boolean;
begin
  select * into t from tech_teams where track_token = p_token;
  if not found then raise exception 'not_found'; end if;
  if at_ts > now() + interval '5 minutes' or at_ts < now() - interval '1 day' then at_ts := now(); end if;
  if t.last_at is not null and t.last_at >= at_ts then return jsonb_build_object('ok', true, 'dup', true); end if;
  if coalesce(p_acc, 0) > 300 then return jsonb_build_object('ok', true, 'skip', 'accuracy'); end if;
  insert into team_positions (team_id, at, lat, lon, speed, accuracy, battery) values (t.id, at_ts, p_lat, p_lon, p_speed, p_acc, p_batt);
  -- too fast (speed arrives in km/h; a GPS spike is ignored by the accuracy and the ceiling); one alert per quarter hour
  lim := coalesce((select (value->>'speed_limit')::numeric from settings where key = 'fleet'), 100);
  if coalesce(p_speed, 0) >= lim and p_speed < 200 and coalesce(p_acc, 0) <= 50
     and not exists (select 1 from team_events e where e.team_id = t.id and e.kind = 'speeding' and e.at > at_ts - interval '15 minutes') then
    insert into team_events (team_id, at, kind, lat, lon, speed) values (t.id, at_ts, 'speeding', p_lat, p_lon, p_speed);
    perform notify(mgmt_ids(), 'fleet', t.name || ' ماشي بسرعة ' || round(p_speed)::text || ' كم/س', to_char(at_ts at time zone 'Africa/Cairo', 'HH24:MI') || ' — الحد ' || round(lim)::text, 'fleet', t.id);
  end if;
  base := (select value from settings where key = 'base');
  -- the warehouse: within 150 m is «there», beyond 500 m is «moved» (the gap stops a parked van from flickering)
  near_base := base ? 'lat' and geo_m(p_lat, p_lon, (base->>'lat')::double precision, (base->>'lon')::double precision) < 150;
  was_near_base := base ? 'lat' and t.last_lat is not null and geo_m(t.last_lat, t.last_lon, (base->>'lat')::double precision, (base->>'lon')::double precision) < 500;
  update tech_teams set last_at = at_ts, last_lat = p_lat, last_lon = p_lon, last_speed = p_speed, last_acc = p_acc, last_batt = p_batt where id = t.id;
  if base ? 'lat' and t.last_lat is not null then
    if geo_m(p_lat, p_lon, (base->>'lat')::double precision, (base->>'lon')::double precision) >= 500 and geo_m(t.last_lat, t.last_lon, (base->>'lat')::double precision, (base->>'lon')::double precision) < 500
       and fleet_last_kind(t.id) is distinct from 'left_base' then
      -- out of the warehouse: say where it is heading and how far that is
      nxt := fleet_next_job(t.id);
      insert into team_events (team_id, at, kind, installation_id, lat, lon) values (t.id, at_ts, 'left_base', (nxt->>'id')::bigint, p_lat, p_lon);
      perform notify(mgmt_ids(), 'fleet', t.name || ' اتحرك من المخزن ' || to_char(at_ts at time zone 'Africa/Cairo', 'HH24:MI'),
        case when nxt is null then 'مفيش تركيبة متوزعة له النهارده'
          else 'رايح لـ ' || (nxt->>'customer') || case when nxt->'coords' is null or nxt->'coords' = 'null'::jsonb then '' else '، ' || fleet_eta_txt(geo_m(p_lat, p_lon, (nxt->'coords'->>'lat')::double precision, (nxt->'coords'->>'lon')::double precision)) end end,
        'fleet', t.id);
    elsif near_base and not (geo_m(t.last_lat, t.last_lon, (base->>'lat')::double precision, (base->>'lon')::double precision) < 150) and fleet_last_kind(t.id) in ('left_base', 'left', 'arrived') then
      insert into team_events (team_id, at, kind, lat, lon) values (t.id, at_ts, 'back_base', p_lat, p_lon);
      perform notify(mgmt_ids(), 'fleet', t.name || ' رجع المخزن ' || to_char(at_ts at time zone 'Africa/Cairo', 'HH24:MI'), fleet_day_txt(t.id), 'fleet', t.id);
    end if;
  end if;
  -- at a customer (within 150 m), or away from one again (beyond 500 m)
  for j in select * from jsonb_array_elements(fleet_team_jobs(t.id)) loop
    if j->'coords' is null or j->'coords' = 'null'::jsonb then continue; end if;
    d := geo_m(p_lat, p_lon, (j->'coords'->>'lat')::double precision, (j->'coords'->>'lon')::double precision);
    if d < 150 and (j->>'arrived_at' is null or j->>'left_at' > j->>'arrived_at') then
      insert into team_events (team_id, at, kind, installation_id, lat, lon) values (t.id, at_ts, 'arrived', (j->>'id')::bigint, p_lat, p_lon);
      perform notify(mgmt_ids(), 'fleet', t.name || ' وصل عند ' || (j->>'customer') || ' ' || to_char(at_ts at time zone 'Africa/Cairo', 'HH24:MI'),
        (j->>'code') || case when fleet_trip_start(t.id) is null then '' else '، الطريق خد ' || greatest(1, round(extract(epoch from (at_ts - fleet_trip_start(t.id))) / 60))::text || ' دقيقة' end,
        'installation', (j->>'id')::bigint);
    elsif d > 500 and j->>'arrived_at' is not null and (j->>'left_at' is null or j->>'left_at' < j->>'arrived_at') then
      insert into team_events (team_id, at, kind, installation_id, lat, lon) values (t.id, at_ts, 'left', (j->>'id')::bigint, p_lat, p_lon);
      nxt := fleet_next_job(t.id);
      perform notify(mgmt_ids(), 'fleet', t.name || ' اتحرك من عند ' || (j->>'customer') || ' ' || to_char(at_ts at time zone 'Africa/Cairo', 'HH24:MI'),
        'قعد ' || greatest(1, round(extract(epoch from (at_ts - (j->>'arrived_at')::timestamptz)) / 60))::text || ' دقيقة' ||
        case when nxt is null then '، خلّص تركيبات النهارده' else '، رايح لـ ' || (nxt->>'customer') ||
          case when nxt->'coords' is null or nxt->'coords' = 'null'::jsonb then '' else '، ' || fleet_eta_txt(geo_m(p_lat, p_lon, (nxt->'coords'->>'lat')::double precision, (nxt->'coords'->>'lon')::double precision)) end end,
        'installation', (j->>'id')::bigint);
    end if;
  end loop;
  return jsonb_build_object('ok', true);
end $$;

-- What management sees: every team, where it is, what it is on, how far and when.
create or replace function fleet_now() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('manage'); base jsonb := (select value from settings where key = 'base');
begin
  return jsonb_build_object(
    'base', base, 'speed_limit', coalesce((select (value->>'speed_limit')::numeric from settings where key = 'fleet'), 100),
    'teams', (select coalesce(jsonb_agg(x order by (x->>'linked')::boolean desc, x->>'name'), '[]') from (
      select jsonb_build_object('id', t.id, 'name', t.name, 'linked', t.track_token is not null,
        'at', t.last_at, 'lat', t.last_lat, 'lon', t.last_lon, 'speed', t.last_speed, 'battery', t.last_batt,
        'age_min', case when t.last_at is null then null else round(extract(epoch from (now() - t.last_at)) / 60) end,
        'at_base', base ? 'lat' and t.last_lat is not null and geo_m(t.last_lat, t.last_lon, (base->>'lat')::double precision, (base->>'lon')::double precision) < 300,
        'jobs', fleet_team_jobs(t.id),
        'next', (select case when n is null then null else n || jsonb_build_object('eta', case when t.last_lat is null or n->'coords' is null or n->'coords' = 'null'::jsonb then null
            else fleet_eta(geo_m(t.last_lat, t.last_lon, (n->'coords'->>'lat')::double precision, (n->'coords'->>'lon')::double precision)) end) end from fleet_next_job(t.id) n),
        'trip_start', fleet_trip_start(t.id), 'last_kind', fleet_last_kind(t.id),
        'at_job', (select installation_id from team_events e where e.team_id = t.id and e.kind = 'arrived' and (e.at at time zone 'Africa/Cairo')::date = cairo_today()
          and not exists (select 1 from team_events x where x.team_id = t.id and x.kind = 'left' and x.installation_id = e.installation_id and x.at > e.at) order by e.at desc limit 1),
        'events', (select coalesce(jsonb_agg(jsonb_build_object('kind', e.kind, 'at', e.at, 'job', e.installation_id, 'speed', e.speed,
            'customer', (select customer_name from installations where id = e.installation_id)) order by e.at), '[]')
          from team_events e where e.team_id = t.id and (e.at at time zone 'Africa/Cairo')::date = cairo_today()),
        'max_speed', (select max(speed) from team_positions p where p.team_id = t.id and (p.at at time zone 'Africa/Cairo')::date = cairo_today() and coalesce(p.accuracy, 0) <= 50 and p.speed < 200)) x
      from tech_teams t)));
end $$;

-- A day of one team: its events and a thinned trail for the map.
create or replace function fleet_day(p_team bigint, p_day date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('manage');
begin
  return jsonb_build_object(
    'events', (select coalesce(jsonb_agg(jsonb_build_object('kind', e.kind, 'at', e.at, 'job', e.installation_id, 'lat', e.lat, 'lon', e.lon, 'speed', e.speed,
        'customer', (select customer_name from installations where id = e.installation_id)) order by e.at), '[]')
      from team_events e where e.team_id = p_team and (e.at at time zone 'Africa/Cairo')::date = p_day),
    'trail', (select coalesce(jsonb_agg(jsonb_build_array(p.lat, p.lon, p.at) order by p.at), '[]')
      from (select *, row_number() over (order by at) rn from team_positions where team_id = p_team and (at at time zone 'Africa/Cairo')::date = p_day) p
      where p.rn % 2 = 1));
end $$;

-- The link Ibrahim puts in the phone's Traccar Client: made once per team, shown again any time.
create or replace function team_track_setup(p_id bigint, p_reset boolean default false) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('techs'); t tech_teams;
begin
  update tech_teams set track_token = case when p_reset or track_token is null then 'T' || p_id::text || '-' || upper(substr(new_token(), 1, 8)) else track_token end
    where id = p_id returning * into t;
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object('id', t.id, 'name', t.name, 'token', t.track_token, 'linked_at', t.last_at);
end $$;

-- the speed above which management hears about it (km/h)
create or replace function fleet_limit_set(p_kmh numeric) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('techs');
begin
  if p_kmh < 40 or p_kmh > 160 then raise exception 'bad_state'; end if;
  insert into settings (key, value, updated_by) values ('fleet', jsonb_build_object('speed_limit', p_kmh), u.id)
    on conflict (key) do update set value = settings.value || jsonb_build_object('speed_limit', p_kmh), updated_by = u.id, updated_at = now();
  return jsonb_build_object('ok', true);
end $$;

-- The owner stands in the warehouse once and taps «ده المخزن»: from then on leaving and coming back are noticed.
create or replace function base_set(p_lat double precision, p_lon double precision, p_name text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('techs');
begin
  insert into settings (key, value, updated_by) values ('base', jsonb_build_object('lat', p_lat, 'lon', p_lon, 'name', coalesce(nullif(trim(p_name), ''), 'المخزن')), u.id)
    on conflict (key) do update set value = excluded.value, updated_by = u.id, updated_at = now();
  return jsonb_build_object('ok', true);
end $$;


-- ===== 32_invoices.sql =====
-- Invoices for the customer, once an installation is fully collected. Each installation gets one invoice with one
-- number; what is printed on it is kept exactly as issued (data), so the same PDF comes out every time it is opened.
-- Reissuing after a correction keeps the number and records who changed it.
create table invoices (
  id bigint generated always as identity primary key,
  number text generated always as ('INV-' || lpad(id::text, 5, '0')) stored,
  installation_id bigint not null unique references installations(id),
  data jsonb not null,
  issued_by uuid not null references app_users(id),
  issued_at timestamptz not null default now(),
  revised_by uuid references app_users(id),
  revised_at timestamptz,
  sent_at timestamptz,                        -- sent to the customer (shared from the app)
  sent_by uuid references app_users(id)
);
alter table invoices enable row level security;
revoke all on invoices from anon, authenticated;

-- What the invoice screen needs beyond the job itself: the issued invoice if there is one, the warranty and the company.
create or replace function invoice_get(p_id bigint) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('manage'); i installations; v invoices; w warranties;
begin
  select * into i from installations where id = p_id;
  if not found then raise exception 'not_found'; end if;
  select * into v from invoices where installation_id = p_id;
  select * into w from warranties where installation_id = p_id;
  return jsonb_build_object(
    'collected', i.collected_at is not null,
    'invoice', case when v.id is null then null else jsonb_build_object('number', v.number, 'data', v.data, 'issued_at', v.issued_at,
      'issued_by', (select name from app_users where id = v.issued_by), 'revised_at', v.revised_at, 'sent_at', v.sent_at) end,
    'warranty', case when w.id is null then null else jsonb_build_object('starts_on', w.starts_on, 'ends_on', w.ends_on, 'token', w.token,
      'years', extract(year from age(w.ends_on, w.starts_on))::int) end,
    'warranty_years', coalesce((select (value->>'years')::int from settings where key = 'warranty'), 3),
    'company', coalesce((select value from settings where key = 'company'), '{}'));
end $$;

-- Issue (or reissue) the invoice: only for a fully collected installation, by management; a reissue by anyone but Mana waits for him.
create or replace function invoice_issue(p_id bigint, p_data jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); i installations; v invoices;
begin
  select * into i from installations where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if i.collected_at is null then raise exception 'collection_first'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' or coalesce(trim(p_data->>'customer'), '') = '' then raise exception 'bad_state'; end if;
  select * into v from invoices where installation_id = p_id for update;
  -- revising an issued invoice: Mana at once, the other partners by request (34_approvals.sql)
  if v.id is not null and not can(u, 'owner') then
    return change_request('invoice', p_id, jsonb_build_object('data', p_data)) || jsonb_build_object('number', v.number, 'issued_at', v.issued_at);
  end if;
  if v.id is null then
    insert into invoices (installation_id, data, issued_by) values (p_id, p_data, u.id) returning * into v;
    perform log_event(p_id, 'invoice_issued', jsonb_build_object('number', v.number));
  else
    update invoices set data = p_data, revised_by = u.id, revised_at = now() where id = v.id returning * into v;
    perform log_event(p_id, 'invoice_revised', jsonb_build_object('number', v.number));
  end if;
  return jsonb_build_object('ok', true, 'number', v.number, 'issued_at', v.issued_at, 'revised_at', v.revised_at);
end $$;

-- The invoice or the warranty message was sent to the customer (marked when the button that sends it is pressed),
-- so every installation card can show what still has to go out.
create or replace function job_mark_sent(p_id bigint, p_what text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users; first boolean;
begin
  if p_what = 'invoice' then
    u := must('manage');
    select sent_at is null into first from invoices where installation_id = p_id;
    if first is null then raise exception 'not_found'; end if;
    update invoices set sent_at = now(), sent_by = u.id where installation_id = p_id;
    if first then perform log_event(p_id, 'invoice_sent'); end if;
  elsif p_what = 'warranty' then
    u := must('warranty_on');
    select msg_sent_at is null into first from warranties where installation_id = p_id;
    if first is null then raise exception 'not_found'; end if;
    update warranties set msg_sent_at = now(), msg_sent_by = u.id where installation_id = p_id;
    if first then perform log_event(p_id, 'warranty_msg_sent'); end if;
  else raise exception 'bad_state'; end if;
  return jsonb_build_object('ok', true);
end $$;


-- ===== 33_shifts.sql =====
-- The sales team's week: Mohamed sets each person's shift for each day (from–to, or a day off). A day nobody set keeps
-- the usual hours (sales_rules). Lateness counts from that day's start, closing early from its end, and the customer
-- follow-ups (CRM) only fall inside that person's shifts. A salesperson can ask for a day off or a later start;
-- Mohamed (or Mana) says yes or no, and a yes goes straight into the week.
alter table attendance add column shift_start time, add column shift_end time;

create table shift_requests (
  id bigint generated always as identity primary key,
  user_id uuid not null references app_users(id),
  day date not null,
  kind text not null check (kind in ('off', 'late')),
  new_start time,                                  -- for «late»: the start asked for
  reason text,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'cancelled')),
  decided_by uuid references app_users(id), decided_at timestamptz,
  created_at timestamptz not null default now()
);
create index on shift_requests (status, day);

-- ───────────── the shift on a given day ─────────────
create or replace function shift_start_on(p_user uuid, p_day date) returns time language sql stable security definer set search_path = public as $$
  select coalesce((select shift_start from attendance where user_id = p_user and day = p_day), (sales_rules()->>'shift_start')::time)
$$;
create or replace function shift_end_on(p_user uuid, p_day date) returns time language sql stable security definer set search_path = public as $$
  select coalesce((select shift_end from attendance where user_id = p_user and day = p_day), (sales_rules()->>'shift_end')::time)
$$;
create or replace function shift_off_on(p_user uuid, p_day date) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from attendance where user_id = p_user and day = p_day and status = 'off')
$$;
create or replace function shift_json(p_user uuid, p_day date) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('day', p_day, 'off', shift_off_on(p_user, p_day),
    'start', to_char(shift_start_on(p_user, p_day), 'HH24:MI'), 'end', to_char(shift_end_on(p_user, p_day), 'HH24:MI'),
    'set', exists (select 1 from attendance a where a.user_id = p_user and a.day = p_day and (a.status = 'off' or a.shift_start is not null)),
    'in', (select check_in from attendance a where a.user_id = p_user and a.day = p_day))
$$;

-- ───────────── shift opening and closing use the day's own hours ─────────────
create or replace function att_check_in() returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('is_sales'); late int; a attendance := att_today(u.id);
begin
  if a.check_in is not null then raise exception 'already_in'; end if;
  if a.status = 'off' then raise exception 'day_off'; end if;
  late := greatest(0, floor(extract(epoch from (cairo_now() - (cairo_today() + shift_start_on(u.id, cairo_today())))) / 60))::int;
  insert into attendance (user_id, day, check_in, late_minutes) values (u.id, cairo_today(), now(), late)
  on conflict (user_id, day) do update set check_in = now(), late_minutes = late;
  return jsonb_build_object('ok', true, 'late', late, 'case', late_apply(u.id, cairo_today(), late));
end $$;

create or replace function att_check_out() returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('is_sales'); a attendance := att_today(u.id); e time := shift_end_on(u.id, cairo_today());
begin
  if a.check_in is null or a.check_out is not null then raise exception 'bad_state'; end if;
  update attendance set check_out = now(), break_start = null,
    break_minutes = break_minutes + case when break_start is not null then floor(extract(epoch from now() - break_start) / 60)::int else 0 end,
    early_minutes = greatest(0, ceil(extract(epoch from ((cairo_today() + e) - cairo_now())) / 60))::int
  where id = a.id returning * into a;
  if a.early_minutes > 0 then
    perform notify(key_ids(array['owner', 'mohamed']), 'late', u.name || ' قفل بدري ' || a.early_minutes || ' دقيقة', 'قفل الساعة ' || to_char(cairo_now(), 'HH24:MI') || ' والشيفت لحد ' || to_char(e, 'HH24:MI'), 'sales', null);
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ───────────── customer follow-ups land inside each person's own shifts ─────────────
create or replace function crm_open_at(p_ts timestamptz, p_user uuid) returns timestamptz language plpgsql stable security definer set search_path = public as $$
declare l timestamp := p_ts at time zone 'Africa/Cairo'; d date := l::date; tm time := l::time; i int := 0; s time; e time;
begin
  while i < 21 loop
    if not shift_off_on(p_user, d) then
      s := shift_start_on(p_user, d); e := shift_end_on(p_user, d);
      if tm < s then tm := s; end if;
      if tm < e then return (d + tm) at time zone 'Africa/Cairo'; end if;
    end if;
    d := d + 1; tm := '00:00'; i := i + 1;
  end loop;
  return ((l::date + 1) + (sales_rules()->>'shift_start')::time) at time zone 'Africa/Cairo';
end $$;

create or replace function crm_deadline(p_from timestamptz, p_minutes int, p_user uuid) returns timestamptz language plpgsql stable security definer set search_path = public as $$
declare o timestamptz := crm_open_at(p_from, p_user); l timestamp;
begin
  l := o at time zone 'Africa/Cairo';
  if l + make_interval(mins => p_minutes) > l::date + shift_end_on(p_user, l::date) then o := crm_open_at((l::date + 1)::timestamp at time zone 'Africa/Cairo', p_user); end if;
  return o + make_interval(mins => p_minutes);
end $$;

create or replace function crm_plan_no_answer(n int, p_from timestamptz, p_user uuid) returns timestamptz language plpgsql stable security definer set search_path = public as $$
declare st jsonb := crm_rules()->'no_answer_steps'->(n - 1); l timestamp := p_from at time zone 'Africa/Cairo';
  s time := shift_start_on(p_user, l::date); e time := shift_end_on(p_user, l::date); other time;
begin
  if st is null then return null; end if;
  if st ? 'h' then return crm_open_at(p_from + make_interval(hours => (st->>'h')::int), p_user); end if;
  other := case when l::time < s + (e - s) / 2 then e - interval '2 hours' else s + interval '1 hour' end;
  return crm_open_at(((l::date + (st->>'d')::int) + other) at time zone 'Africa/Cairo', p_user);
end $$;

create or replace function crm_plan_thinking(k int, p_from timestamptz, p_user uuid) returns timestamptz language plpgsql stable security definer set search_path = public as $$
declare dd jsonb := crm_rules()->'thinking_days'->(k - 1); l timestamp := p_from at time zone 'Africa/Cairo';
  tm time := least(greatest(l::time, shift_start_on(p_user, l::date)), shift_end_on(p_user, l::date) - interval '1 hour');   -- a call made after hours plans inside the shift
begin
  if dd is null then return null; end if;
  return crm_open_at(((l::date + (dd #>> '{}')::int) + tm) at time zone 'Africa/Cairo', p_user);
end $$;

-- ───────────── Mohamed's week ─────────────
create or replace function sales_week(p_start date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sales_manager'); s date := week_start_of(coalesce(p_start, cairo_today()));
begin
  return jsonb_build_object('starts_on', s, 'ends_on', s + 6, 'today', cairo_today(),
    'usual', jsonb_build_object('start', sales_rules()->>'shift_start', 'end', sales_rules()->>'shift_end'),
    'days', (select jsonb_agg(s + k order by k) from generate_series(0, 6) k),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name,
        'days', (select jsonb_agg(shift_json(p.id, s + k) order by k) from generate_series(0, 6) k)) order by p.name), '[]')
      from app_users p where p.role = 'sales' and p.active),
    'requests', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'user_id', r.user_id, 'name', p.name, 'day', r.day, 'kind', r.kind,
        'new_start', to_char(r.new_start, 'HH24:MI'), 'usual_start', to_char(shift_start_on(r.user_id, r.day), 'HH24:MI'), 'reason', r.reason, 'at', r.created_at) order by r.day, r.id), '[]')
      from shift_requests r join app_users p on p.id = r.user_id where r.status = 'pending' and r.day >= cairo_today()));
end $$;

-- Set one person's shift on one or more days: hours, or a day off. Days already over cannot change.
create or replace function sales_shift_set(p_user uuid, p_days jsonb, p_off boolean, p_start time default null, p_end time default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); p app_users; d date; soon boolean := false;
  days date[] := (select array_agg(x::date order by x::date) from jsonb_array_elements_text(case when jsonb_typeof(p_days) = 'array' then p_days else '[]' end) x);
begin
  select * into p from app_users where id = p_user and role = 'sales' and active;
  if not found then raise exception 'not_found'; end if;
  if coalesce(array_length(days, 1), 0) = 0 then raise exception 'bad_state'; end if;
  if not p_off and (p_start is null or p_end is null or p_end <= p_start) then raise exception 'bad_hours'; end if;
  foreach d in array days loop
    if d < cairo_today() then raise exception 'past_day'; end if;
    if p_off and exists (select 1 from attendance where user_id = p_user and day = d and check_in is not null) then raise exception 'shift_open'; end if;
    insert into attendance (user_id, day, status, shift_start, shift_end)
    values (p_user, d, case when p_off then 'off' else 'work' end, case when p_off then null else p_start end, case when p_off then null else p_end end)
    on conflict (user_id, day) do update set status = excluded.status, shift_start = excluded.shift_start, shift_end = excluded.shift_end;
    if d <= cairo_today() + 1 then soon := true; end if;
  end loop;
  if soon and p_user <> u.id then
    perform notify(array[p_user], 'shift', case when p_off then 'اتسجلّك إجازة' else 'ميعاد شيفتك اتغير' end,
      (select string_agg(case when x = cairo_today() then 'النهاردة' when x = cairo_today() + 1 then 'بكره' else to_char(x, 'DD/MM') end, ' و' order by x) from unnest(days) x where x <= cairo_today() + 1)
      || case when p_off then '' else ': من ' || to_char(p_start, 'HH24:MI') || ' لـ ' || to_char(p_end, 'HH24:MI') end, 'shifts_me', null);
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- Back to the usual hours on those days.
create or replace function sales_shift_clear(p_user uuid, p_days jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager');
  days date[] := (select array_agg(x::date) from jsonb_array_elements_text(case when jsonb_typeof(p_days) = 'array' then p_days else '[]' end) x);
begin
  if exists (select 1 from unnest(days) x where x < cairo_today()) then raise exception 'past_day'; end if;
  update attendance set status = 'work', shift_start = null, shift_end = null where user_id = p_user and day = any(days)
    and check_in is null;
  return jsonb_build_object('ok', true);
end $$;

-- This week copied from the one before, for everyone, on the days still to come.
create or replace function sales_week_copy(p_start date) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); s date := week_start_of(p_start); n int := 0; r record;
begin
  for r in select a.user_id, a.day + 7 as day, a.status, a.shift_start, a.shift_end from attendance a join app_users p on p.id = a.user_id
           where p.role = 'sales' and p.active and a.day between s - 7 and s - 1 and (a.status = 'off' or a.shift_start is not null) loop
    if r.day >= cairo_today() and not exists (select 1 from attendance x where x.user_id = r.user_id and x.day = r.day and x.check_in is not null) then
      insert into attendance (user_id, day, status, shift_start, shift_end) values (r.user_id, r.day, r.status, r.shift_start, r.shift_end)
      on conflict (user_id, day) do update set status = excluded.status, shift_start = excluded.shift_start, shift_end = excluded.shift_end;
      n := n + 1;
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'days', n);
end $$;

-- ───────────── the salesperson's side ─────────────
create or replace function my_shifts() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('is_sales'); s date := week_start_of(cairo_today());
begin
  return jsonb_build_object('today', cairo_today(),
    'days', (select jsonb_agg(shift_json(u.id, s + k) order by k) from generate_series(0, 13) k where s + k >= cairo_today() - 1),
    'requests', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'day', r.day, 'kind', r.kind, 'new_start', to_char(r.new_start, 'HH24:MI'),
        'reason', r.reason, 'status', r.status, 'at', r.created_at) order by r.id desc), '[]')
      from shift_requests r where r.user_id = u.id and (r.status = 'pending' or r.decided_at > now() - interval '3 days') and r.day >= cairo_today() - 1));
end $$;

create or replace function shift_request(p_day date, p_kind text, p_start time default null, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('is_sales'); rid bigint;
begin
  if p_day is null or p_day < cairo_today() or p_day > cairo_today() + 60 then raise exception 'bad_day'; end if;
  if p_kind not in ('off', 'late') then raise exception 'bad_state'; end if;
  if p_kind = 'late' and (p_start is null or p_start <= shift_start_on(u.id, p_day) or p_start >= shift_end_on(u.id, p_day)) then raise exception 'bad_hours'; end if;
  if shift_off_on(u.id, p_day) then raise exception 'already_off'; end if;
  if exists (select 1 from attendance where user_id = u.id and day = p_day and check_in is not null) then raise exception 'shift_open'; end if;
  if exists (select 1 from shift_requests where user_id = u.id and day = p_day and status = 'pending') then raise exception 'already_asked'; end if;
  insert into shift_requests (user_id, day, kind, new_start, reason) values (u.id, p_day, p_kind, case when p_kind = 'late' then p_start end, nullif(trim(coalesce(p_reason, '')), ''))
  returning id into rid;
  perform notify(key_ids(array['owner', 'mohamed']), 'shift_request',
    u.name || case when p_kind = 'off' then ' طالب إجازة ' else ' طالب يبدأ متأخر ' end
      || case when p_day = cairo_today() then 'النهاردة' when p_day = cairo_today() + 1 then 'بكره' else to_char(p_day, 'DD/MM') end,
    case when p_kind = 'late' then 'يبدأ ' || to_char(p_start, 'HH24:MI') || ' بدل ' || to_char(shift_start_on(u.id, p_day), 'HH24:MI') else '' end
      || coalesce(case when p_kind = 'late' then ' — ' else '' end || nullif(trim(coalesce(p_reason, '')), ''), ''), 'shifts', rid);
  return jsonb_build_object('ok', true, 'id', rid);
end $$;

create or replace function shift_request_cancel(p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('is_sales');
begin
  update shift_requests set status = 'cancelled', decided_at = now() where id = p_id and user_id = u.id and status = 'pending';
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function shift_request_decide(p_id bigint, p_approve boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); r shift_requests; dtxt text;
begin
  select * into r from shift_requests where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if r.status <> 'pending' then raise exception 'already_decided'; end if;
  if p_approve and r.day < cairo_today() then raise exception 'past_day'; end if;
  update shift_requests set status = case when p_approve then 'approved' else 'rejected' end, decided_by = u.id, decided_at = now() where id = p_id;
  if p_approve then
    if r.kind = 'off' then
      if exists (select 1 from attendance where user_id = r.user_id and day = r.day and check_in is not null) then raise exception 'shift_open'; end if;
      insert into attendance (user_id, day, status) values (r.user_id, r.day, 'off')
      on conflict (user_id, day) do update set status = 'off', shift_start = null, shift_end = null;
    else
      insert into attendance (user_id, day, status, shift_start, shift_end) values (r.user_id, r.day, 'work', r.new_start, shift_end_on(r.user_id, r.day))
      on conflict (user_id, day) do update set status = 'work', shift_start = r.new_start, shift_end = shift_end_on(r.user_id, r.day);
    end if;
  end if;
  dtxt := case when r.day = cairo_today() then 'النهاردة' when r.day = cairo_today() + 1 then 'بكره' else to_char(r.day, 'DD/MM') end;
  perform notify(array[r.user_id], 'shift',
    case when p_approve then 'اتوافق على ' else 'اترفض ' end || case when r.kind = 'off' then 'طلب الإجازة ' else 'طلب التأخير ' end || dtxt,
    case when p_approve and r.kind = 'late' then 'الشيفت هيبدأ ' || to_char(r.new_start, 'HH24:MI') else u.name end, 'shifts_me', null);
  return jsonb_build_object('ok', true);
end $$;

-- Mohamed's first look of the day: every salesperson's shift right now, who is waiting for a call, and what came in today.
create or replace function sales_today() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('sales_manager'); d date := cairo_today();
begin
  return jsonb_build_object('today', d,
    'requests', (select count(*) from shift_requests r where r.status = 'pending' and r.day >= d),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'shift', shift_json(s.id, d),
        'att', (select jsonb_build_object('in', a.check_in, 'out', a.check_out, 'late', a.late_minutes, 'on_break', a.break_start is not null)
          from attendance a where a.user_id = s.id and a.day = d and a.check_in is not null),
        'must_call', (select count(distinct q.customer_id) from quotes q where q.sales_id = s.id and q.call_due is not null and q.called_at is null),
        'due', (select count(*) from customers c where c.sales_id = s.id and c.next_at <= now()),
        'missed', (select count(*) from crm_misses m where m.sales_id = s.id and not m.void and (m.at at time zone 'Africa/Cairo')::date = d),
        'quotes', (select count(*) from quotes q where q.sales_id = s.id and (q.created_at at time zone 'Africa/Cairo')::date = d),
        'calls', (select count(*) from calls k where k.sales_id = s.id and (k.started_at at time zone 'Africa/Cairo')::date = d),
        'blocked', exists (select 1 from crm_blocks b where b.user_id = s.id)) order by s.name), '[]')
      from app_users s where s.role = 'sales' and s.active));
end $$;


-- ===== 34_approvals.sql =====
-- ───────────── changes that wait for Mana ─────────────
-- Any of the four partners can change a job's price, devices and items, add extras to a collected job, delete a job, a quote,
-- a customer or a call, revise an issued invoice, and add or remove a salesperson's task. Mana's own change applies at once;
-- anyone else's becomes a request that waits for him, and nothing changes until he says yes. The everyday work (collecting,
-- teams, comments, calls, a first invoice) stays as it is.

create table if not exists change_requests (
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('job_money', 'details', 'collection_extra', 'delete', 'invoice', 'task_add', 'task_remove', 'partner_level')),
  ref_id bigint,
  payload jsonb not null default '{}',
  summary text not null,                      -- what it is, in words, for Mana's list
  reason text,
  by_user uuid not null references app_users(id),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  decided_by uuid references app_users(id),
  decided_at timestamptz,
  at timestamptz not null default now()
);
create index if not exists change_requests_open on change_requests (status, at);

-- The salespeople's tasks live with the coaching pages; the partners can now add their own too.
create table if not exists mgr_rep_tasks (
  id bigserial primary key,
  rep_id uuid not null references app_users(id),
  meeting_id bigint,
  source text not null default 'meeting',
  title text not null,
  detail text,
  due date not null,
  status text not null default 'open' check (status in ('open', 'done')),
  done_note text,
  done_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists mgr_rep_tasks_rep on mgr_rep_tasks (rep_id, status);
alter table mgr_rep_tasks drop constraint if exists mgr_rep_tasks_source_check;
alter table mgr_rep_tasks add constraint mgr_rep_tasks_source_check check (source in ('meeting', 'chat', 'coach', 'manager'));

-- Is the change still possible, and how does it read? Raises the same errors the change itself would.
create or replace function change_check(p_kind text, p_ref bigint, p jsonb) returns text language plpgsql stable security definer set search_path = public as $$
declare i installations; a cash_accounts; amt numeric; nm text; s text; k record;
begin
  if p_kind in ('job_money', 'details', 'collection_extra', 'invoice') then
    select * into i from installations where id = p_ref;
    if not found then raise exception 'not_found'; end if;
    if i.status = 'cancelled' then raise exception 'bad_state'; end if;
    nm := i.code || ' — ' || coalesce(i.customer_name, '');
  end if;
  if p_kind = 'job_money' then
    if i.collected_at is not null then raise exception 'locked_after_collection'; end if;
    s := concat_ws('، ',
      case when nullif(p->>'total_price', '')::numeric is distinct from i.total_price then 'السعر ' || money_txt(i.total_price) || ' ← ' || money_txt(nullif(p->>'total_price', '')::numeric) end,
      case when nullif(p->>'devices_count', '')::int is distinct from i.devices_count then 'الأجهزة ' || i.devices_count || ' ← ' || (p->>'devices_count') end,
      case when (p->>'details') is distinct from i.details then 'الأصناف' end,
      case when nullif(p->>'transport_amount', '')::numeric is distinct from i.transport_amount then 'الانتقالات ' || money_txt(i.transport_amount) || ' ← ' || money_txt(nullif(p->>'transport_amount', '')::numeric) end);
    if coalesce(s, '') = '' then raise exception 'nothing_changed'; end if;
    return 'تعديل ' || nm || ': ' || s;
  elsif p_kind = 'details' then
    if coalesce(trim(p->>'details'), '') = '' then raise exception 'details_required'; end if;
    return 'تعديل الأجهزة والأصناف في ' || nm;
  elsif p_kind = 'collection_extra' then
    if i.off_system then raise exception 'bad_state'; end if;
    if i.collected_at is null then raise exception 'collection_first'; end if;
    amt := nullif(p->>'amount', '')::numeric;
    if amt is null or amt <= 0 then raise exception 'amount_required'; end if;
    if coalesce(trim(p->>'what'), '') = '' then raise exception 'reason_required'; end if;
    select * into a from cash_accounts where id = nullif(p->>'account', '')::bigint and active and kind = 'operating';
    if not found then raise exception 'bad_account'; end if;
    return 'زيادات ' || money_txt(amt) || ' جنيه على ' || nm || '، ' || trim(p->>'what') || '، في ' || a.label;
  elsif p_kind = 'invoice' then
    if not exists (select 1 from invoices where installation_id = p_ref) then raise exception 'not_found'; end if;
    if p->'data' is null or jsonb_typeof(p->'data') <> 'object' or coalesce(trim(p->'data'->>'customer'), '') = '' then raise exception 'bad_state'; end if;
    return 'تعديل الفاتورة ' || (select number from invoices where installation_id = p_ref) || ' — ' || nm;
  elsif p_kind = 'delete' then
    if p->>'what' = 'installation' then
      select * into i from installations where id = p_ref;
      if not found then raise exception 'not_found'; end if;
      if exists (select 1 from collections where installation_id = p_ref) or exists (select 1 from loyalty_entries where installation_id = p_ref) then raise exception 'has_money'; end if;
      return 'مسح التركيبة ' || i.code || ' — ' || coalesce(i.customer_name, '');
    elsif p->>'what' = 'quote' then
      select q.code, coalesce(q.customer_name, q.customer_phone, '') who, s2.name sales into k from quotes q join app_users s2 on s2.id = q.sales_id where q.id = p_ref;
      if not found then raise exception 'not_found'; end if;
      return 'مسح الكوتيشن ' || k.code || ' — ' || k.who || ' (' || k.sales || ')';
    elsif p->>'what' = 'customer' then
      select coalesce(c.name, c.phone) who, s2.name sales into k from customers c join app_users s2 on s2.id = c.sales_id where c.id = p_ref;
      if not found then raise exception 'not_found'; end if;
      return 'مسح العميل ' || k.who || ' بكل مكالماته وكوتيشناته (' || k.sales || ')';
    elsif p->>'what' = 'call' then
      select coalesce(c.name, c.phone) who, b.name by_name, x.started_at into k from calls x join customers c on c.id = x.customer_id join app_users b on b.id = x.sales_id where x.id = p_ref;
      if not found then raise exception 'not_found'; end if;
      return 'مسح مكالمة ' || k.by_name || ' مع ' || k.who || ' يوم ' || to_char(k.started_at at time zone 'Africa/Cairo', 'DD/MM HH24:MI');
    end if;
    raise exception 'bad_state';
  elsif p_kind = 'task_add' then
    select name into nm from app_users where id = nullif(p->>'rep', '')::uuid and role = 'sales' and active;
    if nm is null then raise exception 'not_found'; end if;
    if coalesce(trim(p->>'title'), '') = '' then raise exception 'name_required'; end if;
    if nullif(p->>'due', '')::date is null then raise exception 'date_required'; end if;
    return 'تاسك جديد لـ ' || nm || ': ' || trim(p->>'title') || ' (لحد ' || to_char((p->>'due')::date, 'DD/MM') || ')';
  elsif p_kind = 'task_remove' then
    select t.title, a2.name rep into k from mgr_rep_tasks t join app_users a2 on a2.id = t.rep_id where t.id = p_ref;
    if not found then raise exception 'not_found'; end if;
    return 'شيل تاسك ' || k.rep || ': ' || k.title;
  elsif p_kind = 'partner_level' then          -- an engineer's starting level each month
    select name, tier into k from engineers where id = p_ref;
    if not found then raise exception 'not_found'; end if;
    if coalesce(p->>'level', '') not in ('silver', 'gold', 'elite') then raise exception 'bad_state'; end if;
    if p->>'level' = k.tier then raise exception 'nothing_changed'; end if;
    return 'مستوى بداية المهندس ' || k.name || ': ' || initcap(k.tier) || ' ← ' || initcap(p->>'level');
  end if;
  raise exception 'bad_state';
end $$;

-- Carry the change out, as Mana. Called for his own changes at once, and for anyone else's when he says yes.
create or replace function change_apply(r change_requests) returns void language plpgsql security definer set search_path = public as $$
declare i installations; p jsonb := r.payload;
begin
  perform change_check(r.kind, r.ref_id, p);      -- still possible now?
  if r.kind = 'job_money' then
    select * into i from installations where id = r.ref_id for update;
    update installations set total_price = coalesce(nullif(p->>'total_price', '')::numeric, total_price),
      devices_count = coalesce(nullif(p->>'devices_count', '')::int, devices_count),
      details = case when p ? 'details' then p->>'details' else details end,
      region = coalesce(nullif(p->>'region', ''), region),
      transport_amount = coalesce(nullif(p->>'transport_amount', '')::numeric, transport_amount), updated_at = now()
    where id = r.ref_id;
    perform log_event(r.ref_id, 'edited', jsonb_build_object('before', to_jsonb(i) - 'code', 'request', r.id));
    perform finalize_collection(r.ref_id);
  elsif r.kind = 'details' then
    select * into i from installations where id = r.ref_id for update;
    update installations set details = trim(p->>'details'), devices_count = greatest(coalesce(nullif(p->>'devices_count', '')::int, devices_count), 0), updated_at = now() where id = r.ref_id;
    perform log_event(r.ref_id, 'details_set', jsonb_build_object('before', i.details, 'devices_before', i.devices_count, 'request', r.id));
  elsif r.kind = 'collection_extra' then
    perform collection_extra_do(r.ref_id, (p->>'amount')::numeric, trim(p->>'what'), (p->>'account')::bigint, r.by_user);
  elsif r.kind = 'delete' then
    perform owner_delete(p->>'what', r.ref_id);
  elsif r.kind = 'invoice' then
    update invoices set data = p->'data', revised_by = r.by_user, revised_at = now() where installation_id = r.ref_id;
    perform log_event(r.ref_id, 'invoice_revised', jsonb_build_object('number', (select number from invoices where installation_id = r.ref_id), 'request', r.id));
  elsif r.kind = 'task_add' then
    insert into mgr_rep_tasks (rep_id, source, title, detail, due)
    values ((p->>'rep')::uuid, 'manager', trim(p->>'title'), nullif(trim(coalesce(p->>'detail', '')), ''), (p->>'due')::date);
    perform notify(array[(p->>'rep')::uuid], 'task', 'تاسك جديد: ' || trim(p->>'title'), 'لحد ' || to_char((p->>'due')::date, 'DD/MM'), 'daily', null);
  elsif r.kind = 'task_remove' then
    perform set_config('seven.owner_delete', 'on', true);
    delete from mgr_rep_tasks where id = r.ref_id;
  end if;
end $$;

-- Kinds added later are carried out here, beside change_apply.
create or replace function change_apply_more(r change_requests) returns void language plpgsql security definer set search_path = public as $$
declare p jsonb := r.payload;
begin
  if r.kind = 'partner_level' then
    perform change_check(r.kind, r.ref_id, p);
    update engineers set tier = p->>'level' where id = r.ref_id;
    perform notify(mgmt_ids(), 'engineer_level', 'مستوى ' || (select name from engineers where id = r.ref_id) || ': ' || initcap(p->>'level'),
      (select name from app_users where id = r.by_user), 'engineer', r.ref_id);
  end if;
end $$;

-- A partner asks to change an engineer's starting level; Mana's own change applies at once.
create or replace function partner_level_request(p_id bigint, p_level text) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  return change_request('partner_level', p_id, jsonb_build_object('level', p_level));
end $$;

-- Mana: done now. Anyone else: a request that waits for him.
create or replace function change_request(p_kind text, p_ref bigint, p jsonb, p_reason text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); s text; r change_requests; why text := nullif(trim(coalesce(p_reason, '')), '');
begin
  s := change_check(p_kind, p_ref, coalesce(p, '{}'));
  if can(u, 'owner') then
    insert into change_requests (kind, ref_id, payload, summary, reason, by_user, status, decided_by, decided_at)
    values (p_kind, p_ref, coalesce(p, '{}'), s, why, u.id, 'approved', u.id, now()) returning * into r;
    perform change_apply(r);
    perform change_apply_more(r);
    return jsonb_build_object('ok', true, 'applied', true, 'id', r.id);
  end if;
  if p_kind <> 'task_add' and exists (select 1 from change_requests where kind = p_kind and ref_id is not distinct from p_ref and status = 'pending') then
    raise exception 'already_pending';
  end if;
  insert into change_requests (kind, ref_id, payload, summary, reason, by_user) values (p_kind, p_ref, coalesce(p, '{}'), s, why, u.id) returning * into r;
  perform notify(key_ids(array['owner']), 'approval', 'طلب موافقة من ' || u.name, s || coalesce(' — ' || why, ''), 'approvals', r.id);
  return jsonb_build_object('ok', true, 'pending', true, 'id', r.id);
end $$;

create or replace function change_decide(p_id bigint, p_ok boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); r change_requests;
begin
  select * into r from change_requests where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if r.status <> 'pending' then raise exception 'already_decided'; end if;
  if p_ok then perform change_apply(r); perform change_apply_more(r); end if;
  update change_requests set status = case when p_ok then 'approved' else 'rejected' end, decided_by = u.id, decided_at = now() where id = p_id;
  perform notify(array[r.by_user], 'approval_done', case when p_ok then 'مانا وافق: ' else 'مانا رفض: ' end || r.summary, coalesce(r.reason, ''),
    case when p_ok and r.kind in ('job_money', 'details', 'collection_extra', 'invoice') then 'installation' else 'approvals' end,
    case when p_ok and r.kind in ('job_money', 'details', 'collection_extra', 'invoice') then r.ref_id else r.id end);
  return jsonb_build_object('ok', true);
end $$;

-- Mana sees every request; a partner sees his own.
create or replace function change_requests_list(p_status text default 'pending') returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('manage');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'summary', r.summary, 'reason', r.reason, 'by', b.name, 'at', r.at,
      'status', r.status, 'decided_by', d.name, 'decided_at', r.decided_at, 'ref_id', r.ref_id, 'what', r.payload->>'what', 'mine', r.by_user = u.id) order by r.at desc)
    from (select * from change_requests c where (can(u, 'owner') or c.by_user = u.id)
            and (p_status = 'all' or c.status = p_status or (p_status = 'done' and c.status <> 'pending')) order by c.at desc limit 100) r
    join app_users b on b.id = r.by_user left join app_users d on d.id = r.decided_by), '[]');
end $$;

create or replace function approvals_count() returns int language sql stable security definer set search_path = public as $$
  select case when can(me(), 'owner') then (select count(*)::int from change_requests where status = 'pending')
    when can(me(), 'manage') then (select count(*)::int from change_requests where status = 'pending' and by_user = (me()).id) else 0 end
$$;

-- Deleting: Mana at once, the other partners by request.
create or replace function manager_delete(p_what text, p_id bigint, p_reason text default null) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if p_what not in ('installation', 'quote', 'customer', 'call') then raise exception 'bad_state'; end if;
  return change_request('delete', p_id, jsonb_build_object('what', p_what), p_reason);
end $$;

-- ───────────── the salespeople's tasks, for the partners ─────────────
create or replace function rep_tasks_admin() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('manage');
begin
  return jsonb_build_object('owner', can(u, 'owner'), 'can_nudge', can(u, 'sales_manager'),
    'reps', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name,
        'tasks', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'title', k.title, 'detail', k.detail, 'due', k.due, 'status', k.status,
            'late', k.status = 'open' and k.due < cairo_today(), 'source', k.source, 'note', k.done_note, 'nudge', crm_nudge_of(null, k.id),
            'pending_remove', exists (select 1 from change_requests r where r.kind = 'task_remove' and r.ref_id = k.id and r.status = 'pending'))
            order by k.status desc, k.due, k.id)
          from mgr_rep_tasks k where k.rep_id = a.id and (k.status = 'open' or k.done_at > now() - interval '7 days')), '[]'),
        'waiting', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'title', r.payload->>'title', 'due', r.payload->>'due', 'by', b.name) order by r.at)
          from change_requests r join app_users b on b.id = r.by_user where r.kind = 'task_add' and r.status = 'pending' and r.payload->>'rep' = a.id::text), '[]'))
        order by a.name), '[]')
      from app_users a where a.role = 'sales' and a.active));
end $$;

create or replace function rep_task_add(p_rep uuid, p_title text, p_detail text, p_due date) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  return change_request('task_add', null, jsonb_build_object('rep', p_rep, 'title', trim(coalesce(p_title, '')), 'detail', p_detail, 'due', p_due));
end $$;

create or replace function rep_task_remove(p_id bigint, p_reason text default null) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  return change_request('task_remove', p_id, '{}', p_reason);
end $$;

-- The bell on late tasks: one notification per salesperson; the task leaves Mohamed's list for today.
create or replace function rep_task_nudge(p_ids jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('sales_manager'); r record; n int := 0;
begin
  for r in select k.rep_id rep, array_agg(k.id order by k.due, k.id) ids, array_agg(k.title order by k.due, k.id) titles
    from mgr_rep_tasks k join app_users a on a.id = k.rep_id and a.active
    where k.id in (select (jsonb_array_elements_text(coalesce(p_ids, '[]')))::bigint) and k.status = 'open' and k.due < cairo_today() and k.rep_id <> u.id
      and not exists (select 1 from crm_nudges y where y.task_id = k.id and y.day = cairo_today())
    group by k.rep_id
  loop
    insert into crm_nudges (task_id, rep_id, by_user) select unnest(r.ids), r.rep, u.id on conflict do nothing;
    perform notify(array[r.rep], 'task_nudge',
      case when cardinality(r.ids) = 1 then u.name || ' بيفكّرك بتاسك متأخر' else u.name || ' بيفكّرك بـ ' || cardinality(r.ids) || ' تاسكات متأخرة' end,
      array_to_string(r.titles[1:4], '، ') || case when cardinality(r.ids) > 4 then ' و' || (cardinality(r.ids) - 4) || ' كمان' else '' end, 'daily', null);
    n := n + cardinality(r.ids);
  end loop;
  if n = 0 then raise exception 'nothing_late'; end if;
  return jsonb_build_object('ok', true, 'sent', n);
end $$;

do $$ begin
  if not exists (select 1 from pg_trigger where tgname = 'audit_change_requests') then
    create trigger audit_change_requests after insert or update or delete on change_requests for each row execute function audit_trigger();
  end if;
  if not exists (select 1 from pg_trigger where tgname = 'keep_change_requests') then
    create trigger keep_change_requests before delete on change_requests for each row execute function no_delete();
  end if;
end $$;


-- ===== 40_first_setup.sql =====
-- First setup on the real server (Supabase). Runs once, after 10_schema.sql and 20_logic.sql.
-- Before running: put the email Mana will sign up with in place of OWNER_EMAIL. The first sign-up with
-- that email becomes the owner; everyone else waits for his approval inside the app.
insert into settings (key, value) values
 ('owner_email', '"OWNER_EMAIL"'),
 ('warranty', '{"years": 3}'),
 -- Placeholder rates until the partners decide them; the app labels them as such while "demo" is true.
 ('loyalty', '{"point_value_egp": 0.85, "include_transport": false,
   "levels": {"silver": {"label": "Silver", "rate": 0.05, "min_units": 0}, "gold": {"label": "Gold", "rate": 0.07, "min_units": 6}, "elite": {"label": "Elite", "rate": 0.10, "min_units": 16}}}'),
 ('company', '{"whatsapp": "201062359550", "name": "Seven Air"}')
on conflict (key) do nothing;
insert into cash_accounts (holder_id, method, label, kind)
select null, 'cash', 'احتياطي الشركة', 'reserve' where not exists (select 1 from cash_accounts where kind = 'reserve');

-- Daily reminder for open service requests at 10am Cairo (08:00 UTC). Needs the pg_cron extension
-- (Database → Extensions → pg_cron). Safe to skip; the requests stay red in the app either way.
-- select cron.schedule('seven-open-tickets', '0 8 * * *', 'select remind_open_tickets()');


-- ===== 90_grants.sql =====
-- Runs last. Nothing is reachable directly: tables are closed and only the listed functions open.
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ───────────── who may call what ─────────────
-- Supabase grants every new function to anon and authenticated by default, so take it all back first,
-- then open only the functions the app calls. Helpers like notify() stay closed.
revoke execute on all functions in schema public from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['app_me()', 'installations_list(date, date, text)', 'installation_get(bigint)', 'installation_save(bigint, jsonb)',
    'installation_status(bigint, text, text, date, text)', 'installation_location_ok(bigint)', 'installation_missing_ok(bigint)', 'installation_customer_set(bigint, text, text, boolean)', 'installation_comment(bigint, text)', 'installation_team_text(bigint)',
    'collection_record(bigint, text, numeric, bigint, text)', 'discount_request(bigint, numeric, text)', 'discount_decide(bigint, boolean)',
    'refund_record(bigint, numeric, bigint, text)', 'warranty_activate(bigint, text, boolean)', 'warranty_new_code(bigint)', 'warranty_create(jsonb)', 'stock_old_list()', 'review_list(date)', 'review_catalog()', 'review_save(bigint, jsonb, jsonb)', 'review_close(date)', 'review_request_add(bigint, bigint, numeric, text)', 'review_request_decide(bigint, boolean)', 'warranty_suspend(bigint, boolean, text)',
    'tickets_list(text)', 'ticket_update(bigint, text, text)', 'engineers_list(text)', 'engineer_get(bigint)', 'engineer_save(bigint, jsonb)',
    'engineer_new_pin(bigint)', 'installation_link_engineer(bigint, bigint, boolean)', 'installation_link_engineer(bigint, bigint)', 'partner_level_request(bigint, text)', 'installation_collected_before(bigint, text)', 'collection_set(bigint, numeric, text, text)', 'payout_request_admin(bigint, text)', 'payout_confirm(bigint, text)',
    'payout_pay(bigint, bigint)', 'payout_reject(bigint, text)', 'payouts_list(text)', 'accounts_list()', 'my_accounts()', 'dashboard(date, date)',
    'notifications_list(int)', 'notifications_read()', 'settings_get()', 'settings_set(text, jsonb)', 'users_list()',
    'my_status()', 'staff_join(text, text)', 'team_list()', 'team_set(uuid, text, text, boolean)',
    -- accounts side
    'money_overview()', 'holder_view(text)', 'account_add(text, text, text)', 'opening_set(bigint, numeric, text)', 'reserve_location_set(text)',
    'expense_categories()', 'expense_add(bigint, numeric, text, text, date, text, bigint)', 'expenses_list(date, date)',
    'transfer_fee(text, numeric)', 'transfer_create(bigint, bigint, numeric, boolean, text)', 'transfer_confirm(bigint)', 'transfer_cancel(bigint, text)', 'transfers_list(text)',
    'reserve_request_create(text, numeric, text, bigint, bigint)', 'reserve_vote(bigint, boolean, text)', 'reserve_execute(bigint)', 'reserve_view()', 'profit_propose(bigint, jsonb, numeric, bigint, numeric)',
    'correction_request(bigint, numeric, text)', 'correction_decide(bigint, boolean)', 'corrections_list(text)',
    'partners_accounts()', 'partner_money(text, text, numeric, bigint, text)', 'partner_opening(text, numeric, text)',
    'obligations_view()', 'obligation_save(bigint, jsonb)', 'obligation_decide(bigint, text)', 'due_pay(bigint, numeric, bigint)', 'due_skip(bigint)',
    'products_list()', 'product_save(bigint, jsonb)', 'stock_opening(bigint, numeric, numeric)', 'stock_adjust(bigint, numeric, text)', 'product_moves(bigint)',
    'installation_items_set(bigint, jsonb)',
    'suppliers_list()', 'supplier_get(bigint)', 'supplier_save(bigint, jsonb)', 'invoice_add(bigint, jsonb)', 'pay_request_create(bigint, numeric, text)',
    'pay_request_decide(bigint, boolean, numeric)', 'pay_request_execute(bigint, numeric, bigint, text)', 'pay_request_close(bigint)', 'pay_request_settle(bigint, numeric, bigint, text)',
    'week_get(date)', 'weeks_list()', 'week_count(date, bigint, numeric)', 'week_settle_count(bigint)', 'week_close(date, numeric, jsonb, numeric, bigint, text)',
    'att_check_in()', 'att_check_out()', 'att_break(boolean)', 'att_set_off(uuid, date, boolean)', 'daily_save(uuid, date, jsonb)',
    'sales_me(date)', 'sales_team(date)', 'sales_person(uuid, date)', 'sales_profile_set(uuid, numeric, date, numeric)', 'sales_adjust(uuid, date, text, numeric, text)',
    'sales_pay(uuid, date, numeric, bigint)', 'late_meeting(bigint, text)', 'late_waive(bigint, text)', 'income_add(bigint, numeric, text, text, text, date)', 'sales_opening_set(uuid, date, numeric, integer, numeric)', 'company_opening_set(date, numeric, integer, numeric, numeric, text)', 'debt_pay(bigint, numeric, bigint, text, numeric, text)',
    'tech_week(date)', 'tech_save(bigint, jsonb)', 'tech_day_set(bigint, date, text, numeric, numeric, text)', 'tech_money_add(bigint, text, date, numeric, bigint)',
    'reminders_run()', 'collections_recent(date, date)', 'quote_log(jsonb)', 'quotes_list(text)', 'quotes_page(jsonb)', 'crm_home(uuid)', 'crm_customers(text, text, uuid)', 'crm_customer(bigint)', 'crm_call_log(jsonb)', 'crm_report(date, date)',
    'crm_calls(uuid, date, date)', 'crm_quote_gate()', 'quote_exception_request(text)', 'quote_exception_decide(bigint, boolean)', 'crm_set_priority(bigint, text)',
    'push_subscribe(text, text, text, text)', 'push_unsubscribe(text)', 'notify_send(jsonb, text, text)', 'announcements_list()', 'remove_request(text, bigint, text)', 'remove_decide(bigint, boolean)',
    'remove_requests_list()', 'owner_delete(text, bigint)', 'group_save(bigint, jsonb)', 'products_to_group(jsonb, bigint)',
    'product_group_set(bigint, bigint, numeric)', 'stock_count_save(bigint, jsonb)', 'stock_counts_list()', 'consumables_set(date, jsonb)', 'backup_export()', 'sales_advance(uuid, numeric, bigint, text)', 'pay_accounts()', 'notifications_of(uuid)', 'installation_day_text(date)', 'month_report(date)', 'quote_link(bigint, bigint)', 'tech_detail(bigint, date)',
    'teams_list()', 'team_save(bigint, text, jsonb)', 'team_delete(bigint)', 'installation_set_team(bigint, bigint, text)', 'tech_delete(bigint)',
    'sales_people()', 'installation_set_sales(bigint, uuid)', 'income_set_sales(bigint, uuid)', 'installation_details_set(bigint, text, integer)', 'warranties_export()', 'partner_link(bigint)', 'partner_set_level(bigint, text)', 'invoice_get(bigint)', 'crm_cancel(bigint, text)', 'crm_set_status(bigint, text, timestamptz, text)', 'sales_week(date)', 'sales_shift_set(uuid, jsonb, boolean, time, time)', 'sales_shift_clear(uuid, jsonb)', 'sales_week_copy(date)', 'my_shifts()', 'shift_request(date, text, time, text)', 'shift_request_cancel(bigint)', 'shift_request_decide(bigint, boolean)', 'invoice_issue(bigint, jsonb)', 'job_mark_sent(bigint, text)', 'collection_extra(bigint, numeric, text, bigint)', 'change_decide(bigint, boolean)', 'change_requests_list(text)', 'approvals_count()', 'manager_delete(text, bigint, text)', 'rep_tasks_admin()', 'rep_task_add(uuid, text, text, date)', 'rep_task_remove(bigint, text)', 'crm_nudge(jsonb)', 'crm_make_upcoming(jsonb)', 'rep_task_nudge(jsonb)', 'sales_today()', 'fleet_now()', 'fleet_day(bigint, date)', 'fleet_limit_set(numeric)', 'team_track_setup(bigint, boolean)', 'base_set(double precision, double precision, text)'] loop
    execute 'grant execute on function ' || f || ' to authenticated';
  end loop;
  foreach f in array array['care_login(text, text)', 'care_view(text)', 'care_request(text, text, text)', 'partner_login(text, text)', 'partner_view(text)', 'partner_payout_request(text)', 'partner_warranty_request(text, text)'] loop
    execute 'grant execute on function ' || f || ' to anon, authenticated';
  end loop;
end $$;
grant usage on schema public to anon, authenticated;


-- ===== 95_live_auth.sql =====
-- Real server only (Supabase), after 90_grants.sql.
-- Everyone signs in with a personal code and nothing else. The code is the password; the sign-in email is made from the code,
-- so nobody sees a list of accounts and nobody can guess one. Only the owner hands out codes, and only he can change one.

create or replace function code_norm(c text) returns text language sql immutable as $$
  select upper(regexp_replace(coalesce(c, ''), '[^A-Za-z0-9]', '', 'g'))
$$;

-- The app makes the same address from the typed code (sha-256 of "seven-air:" + the code, first 24 hex characters).
create or replace function code_email(norm text) returns text language sql immutable set search_path = public, extensions as $$
  select 'u' || substr(encode(extensions.digest(convert_to('seven-air:' || norm, 'UTF8'), 'sha256'), 'hex'), 1, 24) || '@codes.sevenair.app'
$$;

-- SA-XXXX-XXXX from 31 letters and digits that can't be mixed up (no 0/O, 1/I/L).
create or replace function code_new() returns text language plpgsql volatile set search_path = public, extensions as $$
declare abc text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; s text := ''; b int;
begin
  while length(s) < 8 loop
    b := get_byte(extensions.gen_random_bytes(1), 0);
    if b < 248 then s := s || substr(abc, b % 31 + 1, 1); end if;
  end loop;
  return 'SA-' || substr(s, 1, 4) || '-' || substr(s, 5, 4);
end $$;

-- Gives a person a sign-in for a code, or replaces his old code (and signs him out everywhere).
create or replace function code_set_login(p_id uuid, p_code text) returns void language plpgsql security definer set search_path = public, extensions as $$
declare n text := code_norm(p_code); em text := code_email(code_norm(p_code)); pw text := extensions.crypt(code_norm(p_code), extensions.gen_salt('bf', 10));
begin
  if length(n) < 10 then raise exception 'bad_state'; end if;
  if exists (select 1 from auth.users where email = em and id <> p_id) then raise exception 'bad_state'; end if;
  if exists (select 1 from auth.users where id = p_id) then
    update auth.users set email = em, encrypted_password = pw, updated_at = now(), banned_until = null where id = p_id;
    update auth.identities set identity_data = jsonb_build_object('sub', p_id::text, 'email', em, 'email_verified', true), updated_at = now()
    where user_id = p_id and provider = 'email';
    delete from auth.sessions where user_id = p_id;
  else
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
      created_at, updated_at, confirmation_token, recovery_token, email_change_token_new, email_change, email_change_token_current,
      phone_change, phone_change_token, reauthentication_token, is_sso_user, is_anonymous)
    values ('00000000-0000-0000-0000-000000000000', p_id, 'authenticated', 'authenticated', em, pw, now(),
      '{"provider": "email", "providers": ["email"]}', '{}', now(), now(), '', '', '', '', '', '', '', '', false, false);
    insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), p_id, p_id::text, jsonb_build_object('sub', p_id::text, 'email', em, 'email_verified', true), 'email', now(), now(), now());
  end if;
end $$;

-- A new salesperson: the owner gets the code once, to send him.
create or replace function team_add(p_name text, p_phone text) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); nid uuid := gen_random_uuid(); c text := code_new();
begin
  if coalesce(trim(p_name), '') = '' then raise exception 'name_phone_required'; end if;
  perform code_set_login(nid, c);
  insert into app_users (id, name, phone, role, active) values (nid, trim(p_name), norm_phone(p_phone), 'sales', true);
  return jsonb_build_object('id', nid, 'code', c);
end $$;

-- A lost or leaked code: a new one, and the old one stops working at once.
create or replace function team_new_code(p_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare u app_users := must('owner'); c text := code_new();
begin
  if not exists (select 1 from app_users where id = p_id) then raise exception 'not_found'; end if;
  perform code_set_login(p_id, c);
  return jsonb_build_object('code', c);
end $$;

-- Stopping someone signs him out everywhere; his code stays but opens nothing.
create or replace function app_user_off() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.active and not new.active then delete from auth.sessions where user_id = new.id; end if;
  return new;
end $$;
drop trigger if exists app_user_off on app_users;
create trigger app_user_off after update of active on app_users for each row execute function app_user_off();

-- Nobody joins by signing up: codes come from the owner.
revoke execute on function staff_join(text, text) from public, anon, authenticated;
revoke execute on function code_norm(text), code_email(text), code_new(), code_set_login(uuid, text), app_user_off() from public, anon, authenticated;
revoke execute on function team_add(text, text), team_new_code(uuid) from public, anon;
grant execute on function team_add(text, text), team_new_code(uuid) to authenticated;


-- ===== 96_live_push.sql =====
-- Real server only: every new notification goes to the person's phones through the «seven-push» function.
-- After running, put the function's address, a long random token and the VAPID private key (as JWK) in push_config.
-- Only the database itself and the function (through its own database connection) can read that row.
create extension if not exists pg_net;
revoke all on all functions in schema net from public, anon, authenticated;

create table if not exists push_config (id int primary key default 1 check (id = 1), url text not null, token text not null, vapid jsonb not null);
alter table push_config enable row level security;
revoke all on push_config from anon, authenticated;

create or replace function push_on_notify() returns trigger language plpgsql security definer set search_path = public as $$
declare c push_config;
begin
  select * into c from push_config where id = 1;
  if c.url is null or not exists (select 1 from push_subscriptions where user_id = new.user_id) then return new; end if;
  perform net.http_post(url := c.url, body := jsonb_build_object('id', new.id),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-token', c.token), timeout_milliseconds := 8000);
  return new;
exception when others then return new;   -- a phone that can't be reached never blocks the notification itself
end $$;
revoke all on function push_on_notify() from public, anon, authenticated;
drop trigger if exists push_after_notify on notifications;
create trigger push_after_notify after insert on notifications for each row execute function push_on_notify();
