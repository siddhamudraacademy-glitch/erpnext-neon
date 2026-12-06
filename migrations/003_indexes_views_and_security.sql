-- Migration 003: Complete FK/Composite/Partial/GIN Indexes, Security-Invoker Views, Least-Privilege Roles & Multi-Tenant RLS

begin;

-- Indexes (100% FK coverage + partial + composite + GIN full-text)
create unique index if not exists users_company_email_uidx on public.users (company_id, lower(email));

create index if not exists customers_company_id_idx on public.customers (company_id);
create index if not exists customers_active_idx on public.customers (company_id, name) where deleted_at is null and is_active = true;
create index if not exists customers_search_idx on public.customers using gin (search_vector);

create index if not exists suppliers_active_idx on public.suppliers (company_id, name) where deleted_at is null and is_active = true;
create index if not exists suppliers_search_idx on public.suppliers using gin (search_vector);

create unique index if not exists warehouses_one_default_per_company_uidx on public.warehouses (company_id) where is_default = true;

create index if not exists items_company_id_idx on public.items (company_id);
create unique index if not exists items_company_sku_uidx on public.items (company_id, sku) where sku is not null and deleted_at is null;
create index if not exists items_active_category_idx on public.items (company_id, category, name) where deleted_at is null and is_active = true;
create index if not exists items_search_idx on public.items using gin (search_vector);

create index if not exists warehouse_stock_company_id_idx on public.warehouse_stock (company_id);
create index if not exists warehouse_stock_item_id_idx on public.warehouse_stock (item_id);

create index if not exists stock_ledger_company_created_idx on public.stock_ledger_entries (company_id, created_at desc);
create index if not exists stock_ledger_item_wh_created_idx on public.stock_ledger_entries (item_id, warehouse_id, created_at desc);
create index if not exists stock_ledger_warehouse_id_idx on public.stock_ledger_entries (warehouse_id);
create index if not exists stock_ledger_created_by_idx on public.stock_ledger_entries (created_by);
create index if not exists stock_ledger_voucher_idx on public.stock_ledger_entries (voucher_type, voucher_id) where voucher_id is not null;

create index if not exists sales_orders_customer_id_idx on public.sales_orders (customer_id);
create index if not exists sales_orders_status_date_idx on public.sales_orders (status, order_date desc);
create index if not exists sales_orders_company_status_date_idx on public.sales_orders (company_id, status, order_date desc);
create index if not exists sales_orders_warehouse_id_idx on public.sales_orders (warehouse_id);
create index if not exists sales_orders_created_by_idx on public.sales_orders (created_by);
create index if not exists sales_orders_open_idx on public.sales_orders (company_id, order_date desc) where status in ('draft', 'confirmed');

create index if not exists sales_order_items_company_id_idx on public.sales_order_items (company_id);
create index if not exists sales_order_items_sales_order_id_idx on public.sales_order_items (sales_order_id);
create index if not exists sales_order_items_item_id_idx on public.sales_order_items (item_id);

create index if not exists invoices_sales_order_id_idx on public.invoices (sales_order_id);
create index if not exists invoices_customer_id_idx on public.invoices (customer_id);
create index if not exists invoices_status_due_date_idx on public.invoices (status, due_date);
create index if not exists invoices_company_status_due_idx on public.invoices (company_id, status, due_date);
create index if not exists invoices_created_by_idx on public.invoices (created_by);
create index if not exists invoices_unpaid_idx on public.invoices (company_id, due_date) where status in ('issued', 'overdue') and balance_due > 0;

create index if not exists invoice_items_company_id_idx on public.invoice_items (company_id);
create index if not exists invoice_items_invoice_id_idx on public.invoice_items (invoice_id);
create index if not exists invoice_items_item_id_idx on public.invoice_items (item_id);

create index if not exists purchase_orders_company_status_idx on public.purchase_orders (company_id, status, order_date desc);
create index if not exists purchase_orders_supplier_id_idx on public.purchase_orders (supplier_id);
create index if not exists purchase_orders_warehouse_id_idx on public.purchase_orders (warehouse_id);
create index if not exists purchase_orders_created_by_idx on public.purchase_orders (created_by);

create index if not exists purchase_order_items_company_id_idx on public.purchase_order_items (company_id);
create index if not exists purchase_order_items_po_id_idx on public.purchase_order_items (purchase_order_id);
create index if not exists purchase_order_items_item_id_idx on public.purchase_order_items (item_id);

create index if not exists accounts_parent_id_idx on public.accounts (parent_account_id);

create index if not exists payments_company_date_idx on public.payments (company_id, payment_date desc);
create index if not exists payments_customer_id_idx on public.payments (customer_id);
create index if not exists payments_supplier_id_idx on public.payments (supplier_id);
create index if not exists payments_invoice_id_idx on public.payments (invoice_id);
create index if not exists payments_po_id_idx on public.payments (purchase_order_id);
create index if not exists payments_created_by_idx on public.payments (created_by);

create index if not exists gl_entries_company_date_idx on public.gl_entries (company_id, posting_date desc);
create index if not exists gl_entries_account_date_idx on public.gl_entries (account_id, posting_date desc);
create index if not exists gl_entries_voucher_idx on public.gl_entries (voucher_type, voucher_id);
create index if not exists gl_entries_created_by_idx on public.gl_entries (created_by);

create index if not exists audit_logs_company_occurred_idx on public.audit_logs (company_id, occurred_at desc);
create index if not exists audit_logs_table_record_idx on public.audit_logs (table_name, record_id, occurred_at desc);

-- Reporting Views (security_invoker = true enforces caller's RLS policies)
create or replace view public.v_inventory_valuation
with (security_invoker = true) as
select
  ws.company_id,
  w.warehouse_code,
  w.name as warehouse_name,
  i.id as item_id,
  i.item_code,
  i.sku,
  i.name as item_name,
  i.category,
  i.unit_of_measure,
  ws.qty_on_hand,
  ws.qty_reserved,
  ws.qty_available,
  i.reorder_level,
  (ws.qty_available <= i.reorder_level) as needs_reorder,
  i.cost_price,
  round(ws.qty_on_hand * i.cost_price, 2) as stock_value
from public.warehouse_stock ws
join public.warehouses w on w.id = ws.warehouse_id
join public.items i on i.id = ws.item_id
where i.deleted_at is null;

create or replace view public.v_accounts_receivable_aging
with (security_invoker = true) as
select
  inv.company_id,
  inv.id as invoice_id,
  inv.invoice_number,
  c.customer_code,
  c.name as customer_name,
  inv.issue_date,
  inv.due_date,
  inv.status,
  inv.total_amount,
  inv.paid_amount,
  inv.balance_due,
  greatest(current_date - coalesce(inv.due_date, inv.issue_date), 0) as days_overdue,
  case
    when current_date <= coalesce(inv.due_date, inv.issue_date) then 'current'
    when (current_date - coalesce(inv.due_date, inv.issue_date)) <= 30 then '1-30 days'
    when (current_date - coalesce(inv.due_date, inv.issue_date)) <= 60 then '31-60 days'
    when (current_date - coalesce(inv.due_date, inv.issue_date)) <= 90 then '61-90 days'
    else '90+ days'
  end as aging_bucket
from public.invoices inv
join public.customers c on c.id = inv.customer_id
where inv.status in ('issued', 'overdue')
  and inv.balance_due > 0;

create or replace view public.v_sales_summary_monthly
with (security_invoker = true) as
select
  inv.company_id,
  date_trunc('month', inv.issue_date)::date as month_start,
  count(*) as invoice_count,
  coalesce(sum(inv.subtotal_amount), 0) as gross_sales,
  coalesce(sum(inv.discount_amount), 0) as total_discounts,
  coalesce(sum(inv.tax_amount), 0) as total_tax,
  coalesce(sum(inv.total_amount), 0) as total_invoiced,
  coalesce(sum(inv.paid_amount), 0) as total_collected,
  coalesce(sum(inv.balance_due), 0) as total_outstanding
from public.invoices inv
where inv.status <> 'cancelled'
group by inv.company_id, date_trunc('month', inv.issue_date)::date;

create or replace view public.v_trial_balance
with (security_invoker = true) as
select
  a.company_id,
  a.account_code,
  a.name as account_name,
  a.account_type,
  coalesce(sum(gl.debit), 0) as total_debit,
  coalesce(sum(gl.credit), 0) as total_credit,
  coalesce(sum(gl.debit - gl.credit), 0) as net_balance
from public.accounts a
left join public.gl_entries gl on gl.account_id = a.id
where a.is_group = false
group by a.company_id, a.account_code, a.name, a.account_type
order by a.company_id, a.account_code;

-- Least-privilege roles & grants
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'erp_readonly') then
    create role erp_readonly nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'erp_app') then
    create role erp_app nologin;
  end if;
end $$;

grant erp_readonly, erp_app to neondb_owner with inherit false, set true;

revoke all on schema public from public;
revoke all on all tables in schema public from public;
revoke all on all functions in schema public from public;

grant usage on schema public to erp_readonly, erp_app;
grant select on all tables in schema public to erp_readonly;

grant select, insert, update on
  public.companies,
  public.users,
  public.document_sequences,
  public.customers,
  public.suppliers,
  public.warehouses,
  public.items,
  public.warehouse_stock,
  public.sales_orders,
  public.sales_order_items,
  public.invoices,
  public.invoice_items,
  public.purchase_orders,
  public.purchase_order_items,
  public.accounts,
  public.payments
to erp_app;

grant delete on public.sales_order_items, public.invoice_items, public.purchase_order_items to erp_app;
grant select, insert on public.stock_ledger_entries, public.gl_entries to erp_app;
grant select on
  public.audit_logs,
  public.schema_migrations,
  public.v_inventory_valuation,
  public.v_accounts_receivable_aging,
  public.v_sales_summary_monthly,
  public.v_trial_balance
to erp_app, erp_readonly;

grant usage, select on all sequences in schema public to erp_app;

grant execute on function
  public.next_doc_number(bigint, text, integer),
  public.confirm_sales_order(bigint, bigint),
  public.deliver_sales_order(bigint, bigint),
  public.create_invoice_from_order(bigint, bigint),
  public.record_invoice_payment(bigint, numeric, text, text, bigint)
to erp_app;

-- Multi-tenant Row-Level Security (initPlan-optimized)
do $$
declare
  v_table text;
  v_tenant_tables text[] := array[
    'users', 'document_sequences', 'customers', 'suppliers', 'warehouses',
    'items', 'warehouse_stock', 'stock_ledger_entries', 'sales_orders',
    'sales_order_items', 'invoices', 'invoice_items', 'purchase_orders',
    'purchase_order_items', 'accounts', 'payments', 'gl_entries', 'audit_logs'
  ];
begin
  foreach v_table in array v_tenant_tables loop
    execute format('alter table public.%I enable row level security', v_table);
    execute format('drop policy if exists tenant_isolation_policy on public.%I', v_table);
    execute format(
      'create policy tenant_isolation_policy on public.%I for all to erp_app, erp_readonly using (company_id = (select nullif(current_setting(''app.company_id'', true), '''')::bigint)) with check (company_id = (select nullif(current_setting(''app.company_id'', true), '''')::bigint))',
      v_table
    );
  end loop;
end $$;

alter table public.companies enable row level security;
drop policy if exists company_self_policy on public.companies;
create policy company_self_policy on public.companies
  for all to erp_app, erp_readonly
  using (id = (select nullif(current_setting('app.company_id', true), '')::bigint))
  with check (id = (select nullif(current_setting('app.company_id', true), '')::bigint));

insert into public.schema_migrations (version, name)
values ('003', 'indexes_views_roles_and_rls')
on conflict (version) do nothing;

commit;
