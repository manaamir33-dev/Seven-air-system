-- «مخزون قديم»: a frozen copy of the stock as it stood before the new count (2026-12-18), for comparison only.
-- Nothing reads it to move stock; the live stock is changed by the count (stock_count_save) as always.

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

-- the copy is taken once; running this file again does not overwrite it
insert into stock_old (product_id, group_name, name, size, unit, qty, unit_cost)
select p.id, g.name, p.name, p.size, p.unit, stock_qty(p.id), p.avg_cost
from products p left join product_groups g on g.id = p.group_id
where not exists (select 1 from stock_old);

-- old figure next to today's book figure, so the new count can be read against it
create or replace function stock_old_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u app_users := must('stock');
begin
  return jsonb_build_object('taken_at', (select max(taken_at) from stock_old),
    'items', (select coalesce(jsonb_agg(jsonb_build_object('product_id', o.product_id, 'group', o.group_name, 'name', o.name, 'size', o.size, 'unit', o.unit,
        'old_qty', o.qty, 'now_qty', stock_qty(o.product_id), 'unit_cost', o.unit_cost) order by o.group_name nulls last, o.name, o.size), '[]')
      from stock_old o));
end $$;
revoke execute on function stock_old_list() from public, anon;
grant execute on function stock_old_list() to authenticated;
