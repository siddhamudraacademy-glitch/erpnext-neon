-- Migration 005: Production Security Hardening & Accounting Invariants
-- Remediates SEC-01 through SEC-08 discovered during adversarial ERP security audit.

begin;

-- 1. Strict tenant authorization helper (enforced on both real login roles and SET LOCAL ROLE)
create or replace function public.assert_tenant_access(p_company_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_effective_caller text;
  v_bypass_rls boolean;
  v_ctx_company_id bigint;
begin
  if p_company_id is null then
    raise exception 'Tenant company_id is required';
  end if;

  v_effective_caller := case
    when coalesce(nullif(current_setting('role', true), ''), 'none') <> 'none'
      then current_setting('role', true)
    else session_user
  end;

  select rolbypassrls into v_bypass_rls
  from pg_catalog.pg_roles
  where rolname = v_effective_caller;

  v_ctx_company_id := nullif(current_setting('app.company_id', true), '')::bigint;

  if not coalesce(v_bypass_rls, false) then
    if v_ctx_company_id is null or v_ctx_company_id <> p_company_id then
      raise exception 'Cross-tenant access denied (session company_id=%, target company_id=%)',
        coalesce(v_ctx_company_id::text, 'UNSET'), p_company_id;
    end if;
  elsif v_ctx_company_id is not null and v_ctx_company_id <> p_company_id then
    raise exception 'Session app.company_id (%) does not match target company_id (%)',
      v_ctx_company_id, p_company_id;
  end if;
end;
$$;

-- 2. SEC-06: Composite tenant-safe foreign keys (prevents cross-tenant linkage & existence oracles)
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'customers_company_id_id_uidx') then
    alter table public.customers add constraint customers_company_id_id_uidx unique (company_id, id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'suppliers_company_id_id_uidx') then
    alter table public.suppliers add constraint suppliers_company_id_id_uidx unique (company_id, id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'warehouses_company_id_id_uidx') then
    alter table public.warehouses add constraint warehouses_company_id_id_uidx unique (company_id, id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'items_company_id_id_uidx') then
    alter table public.items add constraint items_company_id_id_uidx unique (company_id, id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'sales_orders_company_id_id_uidx') then
    alter table public.sales_orders add constraint sales_orders_company_id_id_uidx unique (company_id, id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'invoices_company_id_id_uidx') then
    alter table public.invoices add constraint invoices_company_id_id_uidx unique (company_id, id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'purchase_orders_company_id_id_uidx') then
    alter table public.purchase_orders add constraint purchase_orders_company_id_id_uidx unique (company_id, id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'accounts_company_id_id_uidx') then
    alter table public.accounts add constraint accounts_company_id_id_uidx unique (company_id, id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'users_company_id_id_uidx') then
    alter table public.users add constraint users_company_id_id_uidx unique (company_id, id);
  end if;
end $$;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'sales_orders_company_customer_fkey') then
    alter table public.sales_orders add constraint sales_orders_company_customer_fkey
      foreign key (company_id, customer_id) references public.customers(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'sales_orders_company_warehouse_fkey') then
    alter table public.sales_orders add constraint sales_orders_company_warehouse_fkey
      foreign key (company_id, warehouse_id) references public.warehouses(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'sales_order_items_company_order_fkey') then
    alter table public.sales_order_items add constraint sales_order_items_company_order_fkey
      foreign key (company_id, sales_order_id) references public.sales_orders(company_id, id) on delete cascade;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'sales_order_items_company_item_fkey') then
    alter table public.sales_order_items add constraint sales_order_items_company_item_fkey
      foreign key (company_id, item_id) references public.items(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'invoices_company_customer_fkey') then
    alter table public.invoices add constraint invoices_company_customer_fkey
      foreign key (company_id, customer_id) references public.customers(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'invoices_company_order_fkey') then
    alter table public.invoices add constraint invoices_company_order_fkey
      foreign key (company_id, sales_order_id) references public.sales_orders(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'invoice_items_company_invoice_fkey') then
    alter table public.invoice_items add constraint invoice_items_company_invoice_fkey
      foreign key (company_id, invoice_id) references public.invoices(company_id, id) on delete cascade;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'invoice_items_company_item_fkey') then
    alter table public.invoice_items add constraint invoice_items_company_item_fkey
      foreign key (company_id, item_id) references public.items(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'warehouse_stock_company_wh_fkey') then
    alter table public.warehouse_stock add constraint warehouse_stock_company_wh_fkey
      foreign key (company_id, warehouse_id) references public.warehouses(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'warehouse_stock_company_item_fkey') then
    alter table public.warehouse_stock add constraint warehouse_stock_company_item_fkey
      foreign key (company_id, item_id) references public.items(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'stock_ledger_company_wh_fkey') then
    alter table public.stock_ledger_entries add constraint stock_ledger_company_wh_fkey
      foreign key (company_id, warehouse_id) references public.warehouses(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'stock_ledger_company_item_fkey') then
    alter table public.stock_ledger_entries add constraint stock_ledger_company_item_fkey
      foreign key (company_id, item_id) references public.items(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'purchase_orders_company_supplier_fkey') then
    alter table public.purchase_orders add constraint purchase_orders_company_supplier_fkey
      foreign key (company_id, supplier_id) references public.suppliers(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'purchase_orders_company_wh_fkey') then
    alter table public.purchase_orders add constraint purchase_orders_company_wh_fkey
      foreign key (company_id, warehouse_id) references public.warehouses(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'purchase_order_items_company_po_fkey') then
    alter table public.purchase_order_items add constraint purchase_order_items_company_po_fkey
      foreign key (company_id, purchase_order_id) references public.purchase_orders(company_id, id) on delete cascade;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'purchase_order_items_company_item_fkey') then
    alter table public.purchase_order_items add constraint purchase_order_items_company_item_fkey
      foreign key (company_id, item_id) references public.items(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'payments_company_customer_fkey') then
    alter table public.payments add constraint payments_company_customer_fkey
      foreign key (company_id, customer_id) references public.customers(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'payments_company_supplier_fkey') then
    alter table public.payments add constraint payments_company_supplier_fkey
      foreign key (company_id, supplier_id) references public.suppliers(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'payments_company_invoice_fkey') then
    alter table public.payments add constraint payments_company_invoice_fkey
      foreign key (company_id, invoice_id) references public.invoices(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'payments_company_po_fkey') then
    alter table public.payments add constraint payments_company_po_fkey
      foreign key (company_id, purchase_order_id) references public.purchase_orders(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'gl_entries_company_account_fkey') then
    alter table public.gl_entries add constraint gl_entries_company_account_fkey
      foreign key (company_id, account_id) references public.accounts(company_id, id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'accounts_company_parent_fkey') then
    alter table public.accounts add constraint accounts_company_parent_fkey
      foreign key (company_id, parent_account_id) references public.accounts(company_id, id) on delete restrict;
  end if;
end $$;

-- 3. SEC-05: Prevent duplicate active invoices per Sales Order
create unique index if not exists invoices_one_active_per_order_uidx
  on public.invoices (sales_order_id)
  where sales_order_id is not null and status <> 'cancelled';

-- 4. SEC-01: Tenant-enforced next_doc_number
create or replace function public.next_doc_number(
  p_company_id bigint,
  p_prefix text,
  p_year integer default extract(year from current_date)::integer
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_next bigint;
begin
  perform public.assert_tenant_access(p_company_id);

  insert into public.document_sequences (company_id, prefix, fiscal_year, last_number)
  values (p_company_id, upper(trim(p_prefix)), p_year, 1)
  on conflict (company_id, prefix, fiscal_year)
  do update set last_number = public.document_sequences.last_number + 1
  returning last_number into v_next;

  return format('%s-%s-%s', upper(trim(p_prefix)), p_year, lpad(v_next::text, 5, '0'));
end;
$$;

-- 5. SEC-02 & SEC-03: Definer triggers for controlled stock/totals updates + forged-invoice insert guard
create or replace function public.apply_stock_ledger_entry()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_qty_on_hand numeric(12,3);
  v_qty_reserved numeric(12,3);
  v_new_balance numeric(12,3);
  v_total_item_stock numeric(12,3);
begin
  perform public.assert_tenant_access(new.company_id);

  insert into public.warehouse_stock (company_id, warehouse_id, item_id, qty_on_hand, qty_reserved)
  values (new.company_id, new.warehouse_id, new.item_id, 0, 0)
  on conflict (warehouse_id, item_id) do nothing;

  select qty_on_hand, qty_reserved
  into v_qty_on_hand, v_qty_reserved
  from public.warehouse_stock
  where warehouse_id = new.warehouse_id and item_id = new.item_id
  for update;

  v_new_balance := v_qty_on_hand + new.qty_change;

  if v_new_balance < 0 then
    raise exception 'Insufficient stock for item_id=% in warehouse_id=% (on_hand=%, change=%)',
      new.item_id, new.warehouse_id, v_qty_on_hand, new.qty_change;
  end if;

  if v_new_balance < v_qty_reserved then
    raise exception 'Stock on hand (%) cannot drop below reserved qty (%) for item_id=% in warehouse_id=%',
      v_new_balance, v_qty_reserved, new.item_id, new.warehouse_id;
  end if;

  update public.warehouse_stock
  set qty_on_hand = v_new_balance
  where warehouse_id = new.warehouse_id and item_id = new.item_id;

  select coalesce(sum(qty_on_hand), 0)
  into v_total_item_stock
  from public.warehouse_stock
  where item_id = new.item_id;

  update public.items
  set stock_qty = v_total_item_stock
  where id = new.item_id;

  new.balance_after := v_new_balance;
  return new;
end;
$$;

create or replace function public.recalc_sales_order_totals()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order_id bigint;
  v_subtotal numeric(12,2);
  v_discount numeric(12,2);
  v_tax numeric(12,2);
  v_total numeric(12,2);
begin
  v_order_id := coalesce(new.sales_order_id, old.sales_order_id);

  select
    coalesce(sum(round(quantity * unit_price, 2)), 0),
    coalesce(sum(discount_amount), 0),
    coalesce(sum(tax_amount), 0)
  into v_subtotal, v_discount, v_tax
  from public.sales_order_items
  where sales_order_id = v_order_id;

  v_total := greatest(v_subtotal - v_discount, 0) + v_tax;

  update public.sales_orders
  set subtotal_amount = v_subtotal,
      discount_amount = v_discount,
      tax_amount = v_tax,
      total_amount = v_total
  where id = v_order_id;

  return coalesce(new, old);
end;
$$;

create or replace function public.recalc_invoice_totals()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_invoice_id bigint;
  v_subtotal numeric(12,2);
  v_discount numeric(12,2);
  v_tax numeric(12,2);
  v_total numeric(12,2);
begin
  v_invoice_id := coalesce(new.invoice_id, old.invoice_id);

  select
    coalesce(sum(round(quantity * unit_price, 2)), 0),
    coalesce(sum(discount_amount), 0),
    coalesce(sum(tax_amount), 0)
  into v_subtotal, v_discount, v_tax
  from public.invoice_items
  where invoice_id = v_invoice_id;

  v_total := greatest(v_subtotal - v_discount, 0) + v_tax;

  update public.invoices
  set subtotal_amount = v_subtotal,
      discount_amount = v_discount,
      tax_amount = v_tax,
      total_amount = v_total
  where id = v_invoice_id;

  return coalesce(new, old);
end;
$$;

create or replace function public.recalc_purchase_order_totals()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_po_id bigint;
  v_subtotal numeric(12,2);
  v_tax numeric(12,2);
  v_total numeric(12,2);
begin
  v_po_id := coalesce(new.purchase_order_id, old.purchase_order_id);

  select
    coalesce(sum(round(quantity * unit_cost, 2)), 0),
    coalesce(sum(tax_amount), 0)
  into v_subtotal, v_tax
  from public.purchase_order_items
  where purchase_order_id = v_po_id;

  v_total := v_subtotal + v_tax;

  update public.purchase_orders
  set subtotal_amount = v_subtotal,
      tax_amount = v_tax,
      total_amount = v_total
  where id = v_po_id;

  return coalesce(new, old);
end;
$$;

create or replace function public.guard_invoice_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.paid_amount <> 0 or new.status = 'paid' or new.paid_at is not null then
    raise exception 'New invoices must start with paid_amount=0 and cannot be inserted directly as paid';
  end if;
  return new;
end;
$$;

create or replace trigger invoices_guard_insert
  before insert on public.invoices
  for each row execute function public.guard_invoice_insert();

-- 6. SEC-04: Deferred double-entry balance enforcement on gl_entries
create or replace function public.enforce_gl_voucher_balanced()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_debit numeric(14,2);
  v_credit numeric(14,2);
begin
  select coalesce(sum(debit), 0), coalesce(sum(credit), 0)
  into v_debit, v_credit
  from public.gl_entries
  where company_id = new.company_id
    and voucher_type = new.voucher_type
    and voucher_id = new.voucher_id;

  if v_debit <> v_credit then
    raise exception 'Unbalanced GL voucher (company_id=%, voucher_type=%, voucher_id=%): debit=% <> credit=%',
      new.company_id, new.voucher_type, new.voucher_id, v_debit, v_credit;
  end if;

  return null;
end;
$$;

drop trigger if exists gl_entries_enforce_balanced on public.gl_entries;
create constraint trigger gl_entries_enforce_balanced
  after insert on public.gl_entries
  deferrable initially deferred
  for each row execute function public.enforce_gl_voucher_balanced();

-- 7. SEC-07: Automatic GL reversal on void + secure workflow functions
create or replace function public.sync_invoice_payment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_invoice_id bigint;
  v_total numeric(12,2);
  v_status text;
  v_paid numeric(12,2);
  v_cash_acct_id bigint;
  v_ar_acct_id bigint;
begin
  v_invoice_id := coalesce(new.invoice_id, old.invoice_id);

  if tg_op = 'UPDATE' and old.status = 'posted' and new.status = 'voided' and new.payment_type = 'receive' then
    select id into v_cash_acct_id from public.accounts where company_id = new.company_id and account_code = '1110';
    select id into v_ar_acct_id from public.accounts where company_id = new.company_id and account_code = '1120';

    if v_cash_acct_id is not null and v_ar_acct_id is not null then
      insert into public.gl_entries (company_id, posting_date, account_id, voucher_type, voucher_id, debit, credit, remarks, created_by)
      values
        (new.company_id, current_date, v_ar_acct_id, 'payment', new.id, new.amount, 0, format('Void reversal AR %s', new.payment_number), nullif(current_setting('app.user_id', true), '')::bigint),
        (new.company_id, current_date, v_cash_acct_id, 'payment', new.id, 0, new.amount, format('Void reversal Cash %s', new.payment_number), nullif(current_setting('app.user_id', true), '')::bigint);
    end if;
  end if;

  if v_invoice_id is null then
    return coalesce(new, old);
  end if;

  select total_amount, status into v_total, v_status from public.invoices where id = v_invoice_id for update;

  select coalesce(sum(amount), 0) into v_paid
  from public.payments
  where invoice_id = v_invoice_id and payment_type = 'receive' and status = 'posted';

  if v_paid > v_total then
    raise exception 'Total payments (%) exceed invoice total (%) for invoice_id=%', v_paid, v_total, v_invoice_id;
  end if;

  update public.invoices
  set paid_amount = v_paid,
      status = case
        when v_status = 'cancelled' then 'cancelled'
        when v_total > 0 and v_paid >= v_total then 'paid'
        when v_status = 'paid' and v_paid < v_total then 'issued'
        else v_status
      end,
      paid_at = case
        when v_total > 0 and v_paid >= v_total then coalesce(paid_at, now())
        else null
      end
  where id = v_invoice_id;

  return coalesce(new, old);
end;
$$;

create or replace function public.confirm_sales_order(p_order_id bigint, p_user_id bigint default null)
returns public.sales_orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.sales_orders;
  v_line record;
  v_ws record;
  v_line_count integer;
begin
  select * into v_order from public.sales_orders where id = p_order_id for update;
  if not found then raise exception 'Sales order % not found', p_order_id; end if;
  perform public.assert_tenant_access(v_order.company_id);

  if v_order.status <> 'draft' then
    raise exception 'Sales order % must be in draft status to confirm (current: %)', p_order_id, v_order.status;
  end if;
  if v_order.warehouse_id is null then
    raise exception 'Sales order % requires a warehouse_id before confirmation', p_order_id;
  end if;

  select count(*) into v_line_count from public.sales_order_items where sales_order_id = p_order_id;
  if v_line_count = 0 then raise exception 'Sales order % has no line items', p_order_id; end if;

  for v_line in
    select soi.item_id, sum(soi.quantity) as req_qty, i.track_inventory
    from public.sales_order_items soi
    join public.items i on i.id = soi.item_id
    where soi.sales_order_id = p_order_id
    group by soi.item_id, i.track_inventory
    order by soi.item_id
  loop
    if v_line.track_inventory then
      select * into v_ws from public.warehouse_stock
      where warehouse_id = v_order.warehouse_id and item_id = v_line.item_id for update;

      if not found or (v_ws.qty_on_hand - v_ws.qty_reserved) < v_line.req_qty then
        raise exception 'Insufficient available stock for item_id=% in warehouse_id=% (required=%, available=%)',
          v_line.item_id, v_order.warehouse_id, v_line.req_qty, coalesce(v_ws.qty_on_hand - v_ws.qty_reserved, 0);
      end if;

      update public.warehouse_stock set qty_reserved = qty_reserved + v_line.req_qty where id = v_ws.id;
    end if;
  end loop;

  update public.sales_orders set status = 'confirmed', confirmed_at = now() where id = p_order_id returning * into v_order;
  return v_order;
end;
$$;

create or replace function public.deliver_sales_order(p_order_id bigint, p_user_id bigint default null)
returns public.sales_orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.sales_orders;
  v_line record;
  v_remaining numeric(12,3);
begin
  select * into v_order from public.sales_orders where id = p_order_id for update;
  if not found then raise exception 'Sales order % not found', p_order_id; end if;
  perform public.assert_tenant_access(v_order.company_id);

  if v_order.status <> 'confirmed' then
    raise exception 'Sales order % must be confirmed before delivery (current: %)', p_order_id, v_order.status;
  end if;

  for v_line in
    select soi.id as line_id, soi.item_id, soi.quantity, soi.delivered_qty, i.cost_price, i.track_inventory
    from public.sales_order_items soi
    join public.items i on i.id = soi.item_id
    where soi.sales_order_id = p_order_id
    order by soi.item_id, soi.id
  loop
    v_remaining := v_line.quantity - v_line.delivered_qty;
    if v_remaining > 0 then
      if v_line.track_inventory then
        update public.warehouse_stock
        set qty_reserved = greatest(qty_reserved - v_remaining, 0)
        where warehouse_id = v_order.warehouse_id and item_id = v_line.item_id;

        insert into public.stock_ledger_entries (
          company_id, item_id, warehouse_id, voucher_type, voucher_id,
          qty_change, valuation_rate, notes, created_by
        )
        values (
          v_order.company_id, v_line.item_id, v_order.warehouse_id, 'sales_delivery', v_order.id,
          -v_remaining, v_line.cost_price, format('Delivery for %s', v_order.order_number), p_user_id
        );
      end if;

      update public.sales_order_items set delivered_qty = quantity where id = v_line.line_id;
    end if;
  end loop;

  update public.sales_orders set status = 'fulfilled' where id = p_order_id returning * into v_order;
  return v_order;
end;
$$;

create or replace function public.create_invoice_from_order(p_order_id bigint, p_user_id bigint default null)
returns public.invoices
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.sales_orders;
  v_existing_inv text;
  v_terms integer;
  v_inv_number text;
  v_invoice public.invoices;
  v_ar_acct_id bigint;
  v_rev_acct_id bigint;
  v_tax_acct_id bigint;
  v_net_rev numeric(12,2);
begin
  select * into v_order from public.sales_orders where id = p_order_id for update;
  if not found then raise exception 'Sales order % not found', p_order_id; end if;
  perform public.assert_tenant_access(v_order.company_id);

  if v_order.status not in ('confirmed', 'fulfilled') then
    raise exception 'Sales order % must be confirmed or fulfilled to invoice (current: %)', p_order_id, v_order.status;
  end if;

  select invoice_number into v_existing_inv
  from public.invoices
  where sales_order_id = p_order_id and status <> 'cancelled'
  limit 1;

  if found then
    raise exception 'Sales order % already has an active invoice (%)', p_order_id, v_existing_inv;
  end if;

  select payment_terms_days into v_terms from public.customers where id = v_order.customer_id;
  v_inv_number := public.next_doc_number(v_order.company_id, 'INV');

  insert into public.invoices (
    company_id, invoice_number, sales_order_id, customer_id, status,
    issue_date, due_date, currency_code, created_by, issued_at
  )
  values (
    v_order.company_id, v_inv_number, v_order.id, v_order.customer_id, 'issued',
    current_date, current_date + coalesce(v_terms, 30), v_order.currency_code, p_user_id, now()
  )
  returning * into v_invoice;

  insert into public.invoice_items (
    company_id, invoice_id, item_id, description, quantity, unit_price, discount_amount, tax_rate
  )
  select soi.company_id, v_invoice.id, soi.item_id, i.name, soi.quantity, soi.unit_price, soi.discount_amount, soi.tax_rate
  from public.sales_order_items soi
  join public.items i on i.id = soi.item_id
  where soi.sales_order_id = v_order.id;

  select * into v_invoice from public.invoices where id = v_invoice.id;

  select id into v_ar_acct_id from public.accounts where company_id = v_order.company_id and account_code = '1120';
  select id into v_rev_acct_id from public.accounts where company_id = v_order.company_id and account_code = '4100';
  select id into v_tax_acct_id from public.accounts where company_id = v_order.company_id and account_code = '2120';

  if v_ar_acct_id is not null and v_rev_acct_id is not null and v_invoice.total_amount > 0 then
    v_net_rev := v_invoice.total_amount - v_invoice.tax_amount;
    insert into public.gl_entries (company_id, posting_date, account_id, voucher_type, voucher_id, debit, credit, remarks, created_by)
    values (v_invoice.company_id, v_invoice.issue_date, v_ar_acct_id, 'invoice', v_invoice.id, v_invoice.total_amount, 0, format('Invoice %s', v_invoice.invoice_number), p_user_id);

    if v_net_rev > 0 then
      insert into public.gl_entries (company_id, posting_date, account_id, voucher_type, voucher_id, debit, credit, remarks, created_by)
      values (v_invoice.company_id, v_invoice.issue_date, v_rev_acct_id, 'invoice', v_invoice.id, 0, v_net_rev, format('Sales revenue for %s', v_invoice.invoice_number), p_user_id);
    end if;

    if v_invoice.tax_amount > 0 and v_tax_acct_id is not null then
      insert into public.gl_entries (company_id, posting_date, account_id, voucher_type, voucher_id, debit, credit, remarks, created_by)
      values (v_invoice.company_id, v_invoice.issue_date, v_tax_acct_id, 'invoice', v_invoice.id, 0, v_invoice.tax_amount, format('Output tax for %s', v_invoice.invoice_number), p_user_id);
    end if;
  end if;

  return v_invoice;
end;
$$;

create or replace function public.record_invoice_payment(
  p_invoice_id bigint,
  p_amount numeric,
  p_payment_method text,
  p_reference_no text default null,
  p_user_id bigint default null
)
returns public.payments
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_invoice public.invoices;
  v_pay_number text;
  v_payment public.payments;
  v_cash_acct_id bigint;
  v_ar_acct_id bigint;
begin
  select * into v_invoice from public.invoices where id = p_invoice_id for update;
  if not found then raise exception 'Invoice % not found', p_invoice_id; end if;
  perform public.assert_tenant_access(v_invoice.company_id);

  if v_invoice.status not in ('issued', 'overdue') then
    raise exception 'Invoice % cannot accept payment in status %', p_invoice_id, v_invoice.status;
  end if;
  if p_amount <= 0 or p_amount > v_invoice.balance_due then
    raise exception 'Payment amount (%) must be > 0 and <= balance due (%)', p_amount, v_invoice.balance_due;
  end if;

  v_pay_number := public.next_doc_number(v_invoice.company_id, 'PAY');

  insert into public.payments (
    company_id, payment_number, payment_type, party_type, customer_id, invoice_id,
    payment_method, reference_no, amount, payment_date, status, notes, created_by
  )
  values (
    v_invoice.company_id, v_pay_number, 'receive', 'customer', v_invoice.customer_id, v_invoice.id,
    p_payment_method, p_reference_no, p_amount, current_date, 'posted',
    format('Payment against %s', v_invoice.invoice_number), p_user_id
  )
  returning * into v_payment;

  select id into v_cash_acct_id from public.accounts where company_id = v_invoice.company_id and account_code = '1110';
  select id into v_ar_acct_id from public.accounts where company_id = v_invoice.company_id and account_code = '1120';

  if v_cash_acct_id is not null and v_ar_acct_id is not null then
    insert into public.gl_entries (company_id, posting_date, account_id, voucher_type, voucher_id, debit, credit, remarks, created_by)
    values
      (v_invoice.company_id, v_payment.payment_date, v_cash_acct_id, 'payment', v_payment.id, p_amount, 0, format('Receipt %s', v_payment.payment_number), p_user_id),
      (v_invoice.company_id, v_payment.payment_date, v_ar_acct_id, 'payment', v_payment.id, 0, p_amount, format('AR settlement %s', v_payment.payment_number), p_user_id);
  end if;

  return v_payment;
end;
$$;

create or replace function public.void_payment(
  p_payment_id bigint,
  p_reason text,
  p_user_id bigint default null
)
returns public.payments
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payment public.payments;
begin
  select * into v_payment from public.payments where id = p_payment_id for update;
  if not found then raise exception 'Payment % not found', p_payment_id; end if;
  perform public.assert_tenant_access(v_payment.company_id);

  if v_payment.status <> 'posted' then
    raise exception 'Payment % is already %', p_payment_id, v_payment.status;
  end if;
  if p_user_id is not null then
    perform set_config('app.user_id', p_user_id::text, true);
  end if;

  update public.payments
  set status = 'voided',
      notes = concat_ws(' | ', notes, format('Voided: %s', coalesce(nullif(trim(p_reason), ''), 'no reason given')))
  where id = p_payment_id
  returning * into v_payment;

  return v_payment;
end;
$$;

create or replace function public.post_journal_entry(
  p_company_id bigint,
  p_posting_date date,
  p_voucher_id bigint,
  p_remarks text,
  p_lines jsonb,
  p_user_id bigint default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_line jsonb;
  v_total_debit numeric(14,2) := 0;
  v_total_credit numeric(14,2) := 0;
  v_debit numeric(14,2);
  v_credit numeric(14,2);
  v_acct_id bigint;
  v_is_group boolean;
  v_count integer := 0;
begin
  perform public.assert_tenant_access(p_company_id);

  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) < 2 then
    raise exception 'Journal entry requires at least 2 balanced lines';
  end if;

  for v_line in select * from jsonb_array_elements(p_lines) loop
    v_acct_id := (v_line ->> 'account_id')::bigint;
    v_debit := coalesce((v_line ->> 'debit')::numeric(14,2), 0);
    v_credit := coalesce((v_line ->> 'credit')::numeric(14,2), 0);

    select is_group into v_is_group
    from public.accounts
    where id = v_acct_id and company_id = p_company_id and is_active = true;

    if not found then raise exception 'Account % not found or inactive in company %', v_acct_id, p_company_id; end if;
    if v_is_group then raise exception 'Cannot post journal line to group account %', v_acct_id; end if;

    v_total_debit := v_total_debit + v_debit;
    v_total_credit := v_total_credit + v_credit;

    insert into public.gl_entries (company_id, posting_date, account_id, voucher_type, voucher_id, debit, credit, remarks, created_by)
    values (p_company_id, coalesce(p_posting_date, current_date), v_acct_id, 'journal', p_voucher_id, v_debit, v_credit, coalesce(v_line ->> 'remarks', p_remarks), p_user_id);

    v_count := v_count + 1;
  end loop;

  if v_total_debit <= 0 or v_total_debit <> v_total_credit then
    raise exception 'Unbalanced journal entry: total debit (%) <> total credit (%)', v_total_debit, v_total_credit;
  end if;

  return v_count;
end;
$$;

-- 8. SEC-08: Guard user privilege escalation
create or replace function public.set_user_role(p_target_user_id bigint, p_new_role text)
returns public.users
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_target public.users;
  v_actor_id bigint;
  v_is_admin boolean;
begin
  select * into v_target from public.users where id = p_target_user_id for update;
  if not found then raise exception 'User % not found', p_target_user_id; end if;
  perform public.assert_tenant_access(v_target.company_id);

  v_actor_id := nullif(current_setting('app.user_id', true), '')::bigint;
  if v_actor_id is null then
    raise exception 'Admin actor context (app.user_id) is required to change user roles';
  end if;

  select exists (
    select 1 from public.users
    where id = v_actor_id and company_id = v_target.company_id and role = 'admin' and is_active = true
  ) into v_is_admin;

  if not v_is_admin then
    raise exception 'Only an active company admin can change user roles';
  end if;

  update public.users set role = p_new_role where id = p_target_user_id returning * into v_target;
  return v_target;
end;
$$;

create or replace function public.guard_user_insert_role()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_effective_caller text;
  v_bypass_rls boolean;
  v_actor_id bigint;
  v_is_admin boolean;
begin
  v_effective_caller := case
    when coalesce(nullif(current_setting('role', true), ''), 'none') <> 'none'
      then current_setting('role', true)
    else session_user
  end;

  select rolbypassrls into v_bypass_rls from pg_catalog.pg_roles where rolname = v_effective_caller;
  if coalesce(v_bypass_rls, false) then return new; end if;

  if new.role in ('admin', 'manager') then
    v_actor_id := nullif(current_setting('app.user_id', true), '')::bigint;
    select exists (
      select 1 from public.users
      where id = v_actor_id and company_id = new.company_id and role = 'admin' and is_active = true
    ) into v_is_admin;

    if not v_is_admin then
      raise exception 'Only an active company admin can provision admin/manager users';
    end if;
  end if;

  return new;
end;
$$;

create or replace trigger users_guard_insert_role
  before insert on public.users
  for each row execute function public.guard_user_insert_role();

-- 9. Strict column-level least privilege for erp_app
revoke insert, update, delete on all tables in schema public from erp_app;
revoke execute on all functions in schema public from public, erp_app, erp_readonly;

grant select on
  public.companies, public.document_sequences, public.warehouse_stock,
  public.payments, public.gl_entries, public.audit_logs, public.schema_migrations,
  public.v_inventory_valuation, public.v_accounts_receivable_aging,
  public.v_sales_summary_monthly, public.v_trial_balance
to erp_app;

grant select, insert on public.users to erp_app;
grant update (email, full_name, is_active, last_login_at) on public.users to erp_app;

grant select, insert on public.customers to erp_app;
grant update (customer_code, name, email, phone, tax_id, billing_address, credit_limit, payment_terms_days, is_active, deleted_at, metadata) on public.customers to erp_app;

grant select, insert on public.suppliers to erp_app;
grant update (supplier_code, name, email, phone, tax_id, billing_address, payment_terms_days, is_active, deleted_at, metadata) on public.suppliers to erp_app;

grant select, insert on public.warehouses to erp_app;
grant update (warehouse_code, name, location, is_default, is_active) on public.warehouses to erp_app;

grant select, insert on public.items to erp_app;
grant update (item_code, sku, name, description, category, unit_of_measure, cost_price, unit_price, tax_rate, reorder_level, track_inventory, is_active, deleted_at, metadata) on public.items to erp_app;

grant select, insert on public.accounts to erp_app;
grant update (name, parent_account_id, is_active) on public.accounts to erp_app;

grant select, insert on public.stock_ledger_entries to erp_app;

grant select, insert on public.sales_orders to erp_app;
grant update (warehouse_id, order_date, notes) on public.sales_orders to erp_app;
grant select, insert, update (item_id, quantity, unit_price, discount_amount, tax_rate), delete on public.sales_order_items to erp_app;

grant select, insert on public.invoices to erp_app;
grant update (due_date) on public.invoices to erp_app;
grant select, insert, update (item_id, description, quantity, unit_price, discount_amount, tax_rate), delete on public.invoice_items to erp_app;

grant select, insert on public.purchase_orders to erp_app;
grant update (warehouse_id, order_date, expected_date, status, notes) on public.purchase_orders to erp_app;
grant select, insert, update (item_id, quantity, received_qty, unit_cost, tax_rate), delete on public.purchase_order_items to erp_app;

grant usage, select on all sequences in schema public to erp_app;

grant execute on function
  public.next_doc_number(bigint, text, integer),
  public.confirm_sales_order(bigint, bigint),
  public.deliver_sales_order(bigint, bigint),
  public.create_invoice_from_order(bigint, bigint),
  public.record_invoice_payment(bigint, numeric, text, text, bigint),
  public.void_payment(bigint, text, bigint),
  public.post_journal_entry(bigint, date, bigint, text, jsonb, bigint),
  public.set_user_role(bigint, text)
to erp_app;

-- 10. Composite FK indexes (keeps unindexed_fks = 0)
create index if not exists sales_orders_company_customer_idx on public.sales_orders (company_id, customer_id);
create index if not exists sales_orders_company_wh_idx on public.sales_orders (company_id, warehouse_id);
create index if not exists sales_order_items_company_order_idx on public.sales_order_items (company_id, sales_order_id);
create index if not exists sales_order_items_company_item_idx on public.sales_order_items (company_id, item_id);
create index if not exists invoices_company_customer_idx on public.invoices (company_id, customer_id);
create index if not exists invoices_company_order_idx on public.invoices (company_id, sales_order_id);
create index if not exists invoice_items_company_invoice_idx on public.invoice_items (company_id, invoice_id);
create index if not exists invoice_items_company_item_idx on public.invoice_items (company_id, item_id);
create index if not exists warehouse_stock_company_wh_idx on public.warehouse_stock (company_id, warehouse_id);
create index if not exists warehouse_stock_company_item_idx on public.warehouse_stock (company_id, item_id);
create index if not exists stock_ledger_company_wh_idx on public.stock_ledger_entries (company_id, warehouse_id);
create index if not exists stock_ledger_company_item_idx on public.stock_ledger_entries (company_id, item_id);
create index if not exists purchase_orders_company_supplier_idx on public.purchase_orders (company_id, supplier_id);
create index if not exists purchase_orders_company_wh_idx on public.purchase_orders (company_id, warehouse_id);
create index if not exists purchase_order_items_company_po_idx on public.purchase_order_items (company_id, purchase_order_id);
create index if not exists purchase_order_items_company_item_idx on public.purchase_order_items (company_id, item_id);
create index if not exists payments_company_customer_idx on public.payments (company_id, customer_id);
create index if not exists payments_company_supplier_idx on public.payments (company_id, supplier_id);
create index if not exists payments_company_invoice_idx on public.payments (company_id, invoice_id);
create index if not exists payments_company_po_idx on public.payments (company_id, purchase_order_id);
create index if not exists gl_entries_company_account_idx on public.gl_entries (company_id, account_id);
create index if not exists accounts_company_parent_idx on public.accounts (company_id, parent_account_id);

insert into public.schema_migrations (version, name)
values ('005', 'security_hardening_and_invariants')
on conflict (version) do nothing;

commit;
