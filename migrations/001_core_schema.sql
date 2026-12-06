-- Migration 001: Production ERP Core Schema (PostgreSQL 18 / Neon)
-- Multi-company, normalized relational design with strict constraints and generated columns.

begin;

create table if not exists public.schema_migrations (
  version text primary key,
  name text not null,
  applied_at timestamptz not null default now()
);

create table if not exists public.companies (
  id bigint generated always as identity primary key,
  company_code text not null unique,
  name text not null,
  currency_code text not null default 'INR' check (char_length(currency_code) = 3 and currency_code = upper(currency_code)),
  tax_id text,
  address text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.users (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  email text not null,
  full_name text not null,
  role text not null default 'viewer' check (role in ('admin', 'manager', 'sales', 'inventory', 'accountant', 'viewer')),
  is_active boolean not null default true,
  last_login_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.document_sequences (
  company_id bigint not null references public.companies(id) on delete cascade,
  prefix text not null,
  fiscal_year integer not null,
  last_number bigint not null default 0 check (last_number >= 0),
  primary key (company_id, prefix, fiscal_year)
);

create table if not exists public.customers (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  customer_code text not null unique,
  name text not null,
  email text,
  phone text,
  tax_id text,
  billing_address text,
  credit_limit numeric(14,2) not null default 0 check (credit_limit >= 0),
  payment_terms_days integer not null default 30 check (payment_terms_days >= 0),
  is_active boolean not null default true,
  deleted_at timestamptz,
  metadata jsonb not null default '{}'::jsonb,
  search_vector tsvector generated always as (
    to_tsvector('english', coalesce(customer_code, '') || ' ' || coalesce(name, '') || ' ' || coalesce(email, ''))
  ) stored,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.suppliers (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  supplier_code text not null,
  name text not null,
  email text,
  phone text,
  tax_id text,
  billing_address text,
  payment_terms_days integer not null default 30 check (payment_terms_days >= 0),
  is_active boolean not null default true,
  deleted_at timestamptz,
  metadata jsonb not null default '{}'::jsonb,
  search_vector tsvector generated always as (
    to_tsvector('english', coalesce(supplier_code, '') || ' ' || coalesce(name, '') || ' ' || coalesce(email, ''))
  ) stored,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, supplier_code)
);

create table if not exists public.warehouses (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  warehouse_code text not null,
  name text not null,
  location text,
  is_default boolean not null default false,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, warehouse_code)
);

create table if not exists public.items (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  item_code text not null unique,
  sku text,
  name text not null,
  description text,
  category text not null default 'General',
  unit_of_measure text not null default 'Nos',
  cost_price numeric(12,2) not null default 0 check (cost_price >= 0),
  unit_price numeric(12,2) not null default 0 check (unit_price >= 0),
  tax_rate numeric(5,2) not null default 0 check (tax_rate >= 0 and tax_rate <= 100),
  stock_qty numeric(12,3) not null default 0 check (stock_qty >= 0),
  reorder_level numeric(12,3) not null default 0 check (reorder_level >= 0),
  track_inventory boolean not null default true,
  is_active boolean not null default true,
  deleted_at timestamptz,
  metadata jsonb not null default '{}'::jsonb,
  search_vector tsvector generated always as (
    to_tsvector('english', coalesce(item_code, '') || ' ' || coalesce(sku, '') || ' ' || coalesce(name, '') || ' ' || coalesce(description, '') || ' ' || coalesce(category, ''))
  ) stored,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.warehouse_stock (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  warehouse_id bigint not null references public.warehouses(id) on delete restrict,
  item_id bigint not null references public.items(id) on delete restrict,
  qty_on_hand numeric(12,3) not null default 0 check (qty_on_hand >= 0),
  qty_reserved numeric(12,3) not null default 0 check (qty_reserved >= 0 and qty_reserved <= qty_on_hand),
  qty_available numeric(12,3) generated always as (qty_on_hand - qty_reserved) stored,
  updated_at timestamptz not null default now(),
  unique (warehouse_id, item_id)
);

create table if not exists public.stock_ledger_entries (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  item_id bigint not null references public.items(id) on delete restrict,
  warehouse_id bigint not null references public.warehouses(id) on delete restrict,
  voucher_type text not null check (voucher_type in ('opening', 'purchase_receipt', 'sales_delivery', 'adjustment', 'transfer_in', 'transfer_out', 'return')),
  voucher_id bigint,
  qty_change numeric(12,3) not null check (qty_change <> 0),
  valuation_rate numeric(12,2) not null default 0 check (valuation_rate >= 0),
  balance_after numeric(12,3) not null default 0 check (balance_after >= 0),
  notes text,
  created_by bigint references public.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.sales_orders (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  order_number text not null unique,
  customer_id bigint not null references public.customers(id) on delete restrict,
  warehouse_id bigint references public.warehouses(id) on delete restrict,
  status text not null default 'draft' check (status in ('draft', 'confirmed', 'fulfilled', 'cancelled')),
  order_date date not null default current_date,
  currency_code text not null default 'INR' check (char_length(currency_code) = 3 and currency_code = upper(currency_code)),
  subtotal_amount numeric(12,2) not null default 0 check (subtotal_amount >= 0),
  discount_amount numeric(12,2) not null default 0 check (discount_amount >= 0),
  tax_amount numeric(12,2) not null default 0 check (tax_amount >= 0),
  total_amount numeric(12,2) not null default 0 check (total_amount >= 0),
  notes text,
  created_by bigint references public.users(id) on delete set null,
  confirmed_at timestamptz,
  cancelled_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.sales_order_items (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  sales_order_id bigint not null references public.sales_orders(id) on delete cascade,
  item_id bigint not null references public.items(id) on delete restrict,
  quantity numeric(12,3) not null check (quantity > 0),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  discount_amount numeric(12,2) not null default 0 check (discount_amount >= 0),
  tax_rate numeric(5,2) not null default 0 check (tax_rate >= 0 and tax_rate <= 100),
  line_total numeric(12,2) generated always as (round(quantity * unit_price, 2)) stored,
  tax_amount numeric(12,2) generated always as (round(greatest((quantity * unit_price) - discount_amount, 0) * tax_rate / 100.0, 2)) stored,
  net_total numeric(12,2) generated always as (round(greatest((quantity * unit_price) - discount_amount, 0) * (1 + tax_rate / 100.0), 2)) stored,
  delivered_qty numeric(12,3) not null default 0 check (delivered_qty >= 0 and delivered_qty <= quantity)
);

create table if not exists public.invoices (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  invoice_number text not null unique,
  sales_order_id bigint references public.sales_orders(id) on delete set null,
  customer_id bigint not null references public.customers(id) on delete restrict,
  status text not null default 'draft' check (status in ('draft', 'issued', 'paid', 'overdue', 'cancelled')),
  issue_date date not null default current_date,
  due_date date,
  currency_code text not null default 'INR' check (char_length(currency_code) = 3 and currency_code = upper(currency_code)),
  subtotal_amount numeric(12,2) not null default 0 check (subtotal_amount >= 0),
  discount_amount numeric(12,2) not null default 0 check (discount_amount >= 0),
  tax_amount numeric(12,2) not null default 0 check (tax_amount >= 0),
  total_amount numeric(12,2) not null default 0 check (total_amount >= 0),
  paid_amount numeric(12,2) not null default 0 check (paid_amount >= 0 and paid_amount <= total_amount),
  balance_due numeric(12,2) generated always as (total_amount - paid_amount) stored,
  created_by bigint references public.users(id) on delete set null,
  issued_at timestamptz,
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.invoice_items (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  invoice_id bigint not null references public.invoices(id) on delete cascade,
  item_id bigint references public.items(id) on delete restrict,
  description text not null,
  quantity numeric(12,3) not null check (quantity > 0),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  discount_amount numeric(12,2) not null default 0 check (discount_amount >= 0),
  tax_rate numeric(5,2) not null default 0 check (tax_rate >= 0 and tax_rate <= 100),
  tax_amount numeric(12,2) generated always as (round(greatest((quantity * unit_price) - discount_amount, 0) * tax_rate / 100.0, 2)) stored,
  line_total numeric(12,2) generated always as (round(greatest((quantity * unit_price) - discount_amount, 0) * (1 + tax_rate / 100.0), 2)) stored
);

create table if not exists public.purchase_orders (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  po_number text not null unique,
  supplier_id bigint not null references public.suppliers(id) on delete restrict,
  warehouse_id bigint not null references public.warehouses(id) on delete restrict,
  status text not null default 'draft' check (status in ('draft', 'submitted', 'partially_received', 'received', 'cancelled')),
  order_date date not null default current_date,
  expected_date date,
  currency_code text not null default 'INR' check (char_length(currency_code) = 3 and currency_code = upper(currency_code)),
  subtotal_amount numeric(12,2) not null default 0 check (subtotal_amount >= 0),
  tax_amount numeric(12,2) not null default 0 check (tax_amount >= 0),
  total_amount numeric(12,2) not null default 0 check (total_amount >= 0),
  notes text,
  created_by bigint references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.purchase_order_items (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  purchase_order_id bigint not null references public.purchase_orders(id) on delete cascade,
  item_id bigint not null references public.items(id) on delete restrict,
  quantity numeric(12,3) not null check (quantity > 0),
  received_qty numeric(12,3) not null default 0 check (received_qty >= 0 and received_qty <= quantity),
  unit_cost numeric(12,2) not null check (unit_cost >= 0),
  tax_rate numeric(5,2) not null default 0 check (tax_rate >= 0 and tax_rate <= 100),
  tax_amount numeric(12,2) generated always as (round((quantity * unit_cost) * tax_rate / 100.0, 2)) stored,
  line_total numeric(12,2) generated always as (round((quantity * unit_cost) * (1 + tax_rate / 100.0), 2)) stored
);

create table if not exists public.accounts (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  account_code text not null,
  name text not null,
  account_type text not null check (account_type in ('asset', 'liability', 'equity', 'income', 'expense')),
  parent_account_id bigint references public.accounts(id) on delete restrict,
  is_group boolean not null default false,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, account_code)
);

create table if not exists public.payments (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  payment_number text not null unique,
  payment_type text not null check (payment_type in ('receive', 'pay')),
  party_type text not null check (party_type in ('customer', 'supplier')),
  customer_id bigint references public.customers(id) on delete restrict,
  supplier_id bigint references public.suppliers(id) on delete restrict,
  invoice_id bigint references public.invoices(id) on delete restrict,
  purchase_order_id bigint references public.purchase_orders(id) on delete restrict,
  payment_method text not null check (payment_method in ('cash', 'bank_transfer', 'upi', 'card', 'cheque', 'other')),
  reference_no text,
  amount numeric(12,2) not null check (amount > 0),
  payment_date date not null default current_date,
  status text not null default 'posted' check (status in ('posted', 'voided')),
  notes text,
  created_by bigint references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint payments_party_consistency_chk check (
    (party_type = 'customer' and customer_id is not null and supplier_id is null)
    or
    (party_type = 'supplier' and supplier_id is not null and customer_id is null)
  )
);

create table if not exists public.gl_entries (
  id bigint generated always as identity primary key,
  company_id bigint not null references public.companies(id) on delete restrict,
  posting_date date not null default current_date,
  account_id bigint not null references public.accounts(id) on delete restrict,
  voucher_type text not null check (voucher_type in ('invoice', 'payment', 'purchase_receipt', 'journal', 'opening')),
  voucher_id bigint not null,
  debit numeric(14,2) not null default 0 check (debit >= 0),
  credit numeric(14,2) not null default 0 check (credit >= 0),
  remarks text,
  created_by bigint references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint gl_entries_one_sided_chk check ((debit > 0 and credit = 0) or (credit > 0 and debit = 0))
);

create table if not exists public.audit_logs (
  id bigint generated always as identity primary key,
  company_id bigint references public.companies(id) on delete restrict,
  table_name text not null,
  record_id text not null,
  action text not null check (action in ('INSERT', 'UPDATE', 'DELETE')),
  actor_role text not null default current_user,
  actor_user_id bigint,
  old_data jsonb,
  new_data jsonb,
  changed_fields text[],
  occurred_at timestamptz not null default now()
);

insert into public.schema_migrations (version, name)
values ('001', 'core_erp_schema')
on conflict (version) do nothing;

commit;
