-- 30 Dec 2026: an invoice can be sent straight to the customer's WhatsApp chat as a private link, like the warranty.
-- One link per invoice and per form (discount shown or not). What is stored for a link is exactly what its holder may see:
-- the form without a discount never carries the original prices.
create table if not exists invoice_links (
  token text primary key default replace(gen_random_uuid()::text, '-', ''),
  installation_id bigint not null references installations(id) on delete cascade,
  shown boolean not null,
  view jsonb not null,
  by_user uuid references app_users(id),
  at timestamptz not null default now(),
  unique (installation_id, shown)
);
alter table invoice_links enable row level security;
revoke all on invoice_links from public, anon, authenticated;

create or replace function invoice_link(p_id bigint, p_shown boolean, p_view jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u app_users := must('manage'); tk text;
begin
  if not exists (select 1 from invoices where installation_id = p_id) then raise exception 'not_found'; end if;
  if p_view is null or jsonb_typeof(p_view) <> 'object' or jsonb_typeof(p_view->'items') <> 'array' or length(p_view::text) > 60000 then raise exception 'bad_state'; end if;
  insert into invoice_links (installation_id, shown, view, by_user) values (p_id, p_shown, p_view, u.id)
  on conflict (installation_id, shown) do update set view = excluded.view, by_user = excluded.by_user, at = now()
  returning token into tk;
  return jsonb_build_object('token', tk);
end $$;

create or replace function invoice_open(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  select jsonb_build_object('number', v.number, 'issued_at', v.issued_at, 'view', l.view) into r
  from invoice_links l join invoices v on v.installation_id = l.installation_id where l.token = p_token;
  if r is null then raise exception 'not_found'; end if;
  return r;
end $$;

revoke all on function invoice_link(bigint, boolean, jsonb) from public, anon;
grant execute on function invoice_link(bigint, boolean, jsonb) to authenticated, service_role;
revoke all on function invoice_open(text) from public;
grant execute on function invoice_open(text) to anon, authenticated, service_role;
