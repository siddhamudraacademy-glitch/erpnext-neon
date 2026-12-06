-- Migration 006: Document Lifecycle Immutability, PO & Cancellation Workflows, Admin Lockout Guard & Full Audit Coverage
-- Remediates Round-2 findings SEC-10 through SEC-16.

begin;

-- 1. SEC-14: Extend audit logging to companies, users, accounts, and warehouses
create or replace function public.log_audit_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old jsonb;
  v_new jsonb;
  v_company_id bigint;
  v_record_id text;
  v_changed text[];
  v_actor_user_id bigint;
begin
  v_actor_user_id := nullif(current_setting('app.user_id', true), '')::bigint;

  if tg_op = 'INSERT' then
    v_new := to_jsonb(new);
    v_company_id := case when tg_table_name = 'companies' then nullif(v_new ->> 'id', '')::bigint else nullif(v_new ->> 'company_id', '')::bigint end;
    v_record_id := coalesce(v_new ->> 'id', '');
    insert into public.audit_logs (company_id, table_name, record_id, action, actor_role, actor_user_id, new_data)
    values (v_company_id, tg_table_name, v_record_id, tg_op, current_user, v_actor_user_id, v_new);
    return new;
  elsif tg_op = 'UPDATE' then
    v_old := to_jsonb(old);
    v_new := to_jsonb(new);
    if v_old = v_new then return new; end if;
    select array_agg(n.key order by n.key) into v_changed from jsonb_each(v_new) n where (v_old -> n.key) is distinct from n.value;
    v_company_id := case
      when tg_table_name = 'companies' then coalesce(nullif(v_new ->> 'id', '')::bigint, nullif(v_old ->> 'id', '')::bigint)
      else coalesce(nullif(v_new ->> 'company_id', '')::bigint, nullif(v_old ->> 'company_id', '')::bigint)
    end;
    v_record_id := coalesce(v_new ->> 'id', v_old ->> 'id', '');
    insert into public.audit_logs (company_id, table_name, record_id, action, actor_role, actor_user_id, old_data, new_data, changed_fields)
    values (v_company_id, tg_table_name, v_record_id, tg_op, current_user, v_actor_user_id, v_old, v_new, v_changed);
    return new;
  elsif tg_op = 'DELETE' then
    v_old := to_jsonb(old);
    v_company_id := case when tg_table_name = 'companies' then nullif(v_old ->> 'id', '')::bigint else nullif(v_old ->> 'company_id', '')::bigint end;
    v_record_id := coalesce(v_old ->> 'id', '');
    insert into public.audit_logs (company_id, table_name, record_id, action, actor_role, actor_user_id, old_data)
    values (v_company_id, tg_table_name, v_record_id, tg_op, current_user, v_actor_user_id, v_old);
    return old;
  end if;
  return null;
end;
$$;

create or replace trigger audit_users after insert or update or delete on public.users for each row execute function public.log_audit_event();
create or replace trigger audit_accounts after insert or update or delete on public.accounts for each row execute function public.log_audit_event();
create or replace trigger audit_warehouses after insert or update or delete on public.warehouses for each row execute function public.log_audit_event();
create or replace trigger audit_companies after insert or update or delete on public.companies for each row execute function public.log_audit_event();

-- 2. SEC-11 & SEC-12: Guard sales_orders & purchase_orders initial state on INSERT
create or replace function public.guard_sales_order_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status <> 'draft' or new.subtotal_amount <> 0 or new.discount_amount <> 0 or new.tax_amount <> 0 or new.total_amount <> 0 or new.confirmed_at is not null or new.cancelled_at is not null then
    raise exception 'New sales orders must start in draft status with zeroed totals';
  end if;
  return new;
end;
$$;
create or replace trigger sales_orders_guard_insert before insert on public.sales_orders for each row execute function public.guard_sales_order_insert();

create or replace function public.guard_purchase_order_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status <> 'draft' or new.subtotal_amount <> 0 or new.tax_amount <> 0 or new.total_amount <> 0 then
    raise exception 'New purchase orders must start in draft status with zeroed totals';
  end if;
  return new;
end;
$$;
create or replace trigger purchase_orders_guard_insert before insert on public.purchase_orders for each row execute function public.guard_purchase_order_insert();

-- 3. SEC-10: Lock line items once parent document leaves draft status
create or replace function public.guard_sales_order_item_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_order_id bigint;
  v_status text;
begin
  v_order_id := coalesce(new.sales_order_id, old.sales_order_id);
  select status into v_status from public.sales_orders where id = v_order_id;
  if v_status is null or v_status = 'draft' then return coalesce(new, old); end if;

  if tg_op = 'UPDATE'
     and v_status = 'confirmed'
     and new.sales_order_id = old.sales_order_id
     and new.company_id = old.company_id
     and new.item_id = old.item_id
     and new.quantity = old.quantity
     and new.unit_price = old.unit_price
     and new.discount_amount = old.discount_amount
     and new.tax_rate = old.tax_rate
     and new.delivered_qty is distinct from old.delivered_qty then
    return new;
  end if;

  raise exception 'Cannot % line items on sales order % in status %', tg_op, v_order_id, v_status;
end;
$$;
create or replace trigger sales_order_items_guard_mutation before insert or update or delete on public.sales_order_items for each row execute function public.guard_sales_order_item_mutation();

create or replace function public.guard_invoice_item_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_invoice_id bigint;
  v_status text;
begin
  v_invoice_id := coalesce(new.invoice_id, old.invoice_id);
  select status into v_status from public.invoices where id = v_invoice_id;
  if v_status is null or v_status = 'draft' then return coalesce(new, old); end if;
  raise exception 'Cannot % line items on invoice % in status % (posted invoices are immutable)', tg_op, v_invoice_id, v_status;
end;
$$;
create or replace trigger invoice_items_guard_mutation before insert or update or delete on public.invoice_items for each row execute function public.guard_invoice_item_mutation();

create or replace function public.guard_purchase_order_item_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_po_id bigint;
  v_status text;
begin
  v_po_id := coalesce(new.purchase_order_id, old.purchase_order_id);
  select status into v_status from public.purchase_orders where id = v_po_id;
  if v_status is null or v_status = 'draft' then return coalesce(new, old); end if;

  if tg_op = 'UPDATE'
     and v_status in ('submitted', 'partially_received')
     and new.purchase_order_id = old.purchase_order_id
     and new.company_id = old.company_id
     and new.item_id = old.item_id
     and new.quantity = old.quantity
     and new.unit_cost = old.unit_cost
     and new.tax_rate = old.tax_rate
     and new.received_qty is distinct from old.received_qty then
    return new;
  end if;

  raise exception 'Cannot % line items on purchase order % in status %', tg_op, v_po_id, v_status;
end;
$$;
create or replace trigger purchase_order_items_guard_mutation before insert or update or delete on public.purchase_order_items for each row execute function public.guard_purchase_order_item_mutation();

-- 4. Update create_invoice_from_order to populate items in draft before issuing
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

  select invoice_number into v_existing_inv from public.invoices where sales_order_id = p_order_id and status <> 'cancelled' limit 1;
  if found then raise exception 'Sales order % already has an active invoice (%)', p_order_id, v_existing_inv; end if;

  select payment_terms_days into v_terms from public.customers where id = v_order.customer_id;
  v_inv_number := public.next_doc_number(v_order.company_id, 'INV');

  insert into public.invoices (
    company_id, invoice_number, sales_order_id, customer_id, status,
    issue_date, due_date, currency_code, created_by
  )
  values (
    v_order.company_id, v_inv_number, v_order.id, v_order.customer_id, 'draft',
    current_date, current_date + coalesce(v_terms, 30), v_order.currency_code, p_user_id
  )
  returning * into v_invoice;

  insert into public.invoice_items (company_id, invoice_id, item_id, description, quantity, unit_price, discount_amount, tax_rate)
  select soi.company_id, v_invoice.id, soi.item_id, i.name, soi.quantity, soi.unit_price, soi.discount_amount, soi.tax_rate
  from public.sales_order_items soi
  join public.items i on i.id = soi.item_id
  where soi.sales_order_id = v_order.id;

  update public.invoices set status = 'issued', issued_at = now() where id = v_invoice.id returning * into v_invoice;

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

-- 5. Transactional Order Cancellation & Purchase Order Workflows
create or replace function public.cancel_sales_order(p_order_id bigint, p_reason text default null, p_user_id bigint default null)
returns public.sales_orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.sales_orders;
  v_line record;
  v_has_invoice boolean;
begin
  select * into v_order from public.sales_orders where id = p_order_id for update;
  if not found then raise exception 'Sales order % not found', p_order_id; end if;
  perform public.assert_tenant_access(v_order.company_id);

  if v_order.status not in ('draft', 'confirmed') then
    raise exception 'Cannot cancel sales order % in status %', p_order_id, v_order.status;
  end if;

  select exists (select 1 from public.invoices where sales_order_id = p_order_id and status <> 'cancelled') into v_has_invoice;
  if v_has_invoice then raise exception 'Cannot cancel sales order % with an active invoice', p_order_id; end if;

  if v_order.status = 'confirmed' then
    for v_line in
      select soi.item_id, sum(soi.quantity - soi.delivered_qty) as unshipped_qty, i.track_inventory
      from public.sales_order_items soi
      join public.items i on i.id = soi.item_id
      where soi.sales_order_id = p_order_id
      group by soi.item_id, i.track_inventory
      order by soi.item_id
    loop
      if v_line.track_inventory and v_line.unshipped_qty > 0 then
        update public.warehouse_stock
        set qty_reserved = greatest(qty_reserved - v_line.unshipped_qty, 0)
        where warehouse_id = v_order.warehouse_id and item_id = v_line.item_id;
      end if;
    end loop;
  end if;

  if p_user_id is not null then perform set_config('app.user_id', p_user_id::text, true); end if;

  update public.sales_orders
  set status = 'cancelled',
      cancelled_at = now(),
      notes = concat_ws(' | ', notes, format('Cancelled: %s', coalesce(nullif(trim(p_reason), ''), 'no reason given')))
  where id = p_order_id
  returning * into v_order;

  return v_order;
end;
$$;

create or replace function public.submit_purchase_order(p_po_id bigint, p_user_id bigint default null)
returns public.purchase_orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_po public.purchase_orders;
  v_line_count integer;
begin
  select * into v_po from public.purchase_orders where id = p_po_id for update;
  if not found then raise exception 'Purchase order % not found', p_po_id; end if;
  perform public.assert_tenant_access(v_po.company_id);

  if v_po.status <> 'draft' then
    raise exception 'Purchase order % must be in draft status to submit (current: %)', p_po_id, v_po.status;
  end if;

  select count(*) into v_line_count from public.purchase_order_items where purchase_order_id = p_po_id;
  if v_line_count = 0 then raise exception 'Purchase order % has no line items', p_po_id; end if;

  if p_user_id is not null then perform set_config('app.user_id', p_user_id::text, true); end if;

  update public.purchase_orders set status = 'submitted' where id = p_po_id returning * into v_po;
  return v_po;
end;
$$;

create or replace function public.receive_purchase_order(p_po_id bigint, p_user_id bigint default null)
returns public.purchase_orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_po public.purchase_orders;
  v_line record;
  v_remaining numeric(12,3);
  v_inv_acct_id bigint;
  v_ap_acct_id bigint;
  v_receipt_total numeric(14,2) := 0;
begin
  select * into v_po from public.purchase_orders where id = p_po_id for update;
  if not found then raise exception 'Purchase order % not found', p_po_id; end if;
  perform public.assert_tenant_access(v_po.company_id);

  if v_po.status not in ('submitted', 'partially_received') then
    raise exception 'Purchase order % must be submitted before receiving (current: %)', p_po_id, v_po.status;
  end if;

  if p_user_id is not null then perform set_config('app.user_id', p_user_id::text, true); end if;

  for v_line in
    select poi.id as line_id, poi.item_id, poi.quantity, poi.received_qty, poi.unit_cost, poi.tax_rate, i.track_inventory
    from public.purchase_order_items poi
    join public.items i on i.id = poi.item_id
    where poi.purchase_order_id = p_po_id
    order by poi.item_id, poi.id
  loop
    v_remaining := v_line.quantity - v_line.received_qty;
    if v_remaining > 0 then
      if v_line.track_inventory then
        insert into public.stock_ledger_entries (
          company_id, item_id, warehouse_id, voucher_type, voucher_id,
          qty_change, valuation_rate, notes, created_by
        )
        values (
          v_po.company_id, v_line.item_id, v_po.warehouse_id, 'purchase_receipt', v_po.id,
          v_remaining, v_line.unit_cost, format('Receipt for %s', v_po.po_number), p_user_id
        );
      end if;

      v_receipt_total := v_receipt_total + round((v_remaining * v_line.unit_cost) * (1 + v_line.tax_rate / 100.0), 2);
      update public.purchase_order_items set received_qty = quantity where id = v_line.line_id;
    end if;
  end loop;

  update public.purchase_orders set status = 'received' where id = p_po_id returning * into v_po;

  select id into v_inv_acct_id from public.accounts where company_id = v_po.company_id and account_code = '1130';
  select id into v_ap_acct_id from public.accounts where company_id = v_po.company_id and account_code = '2110';

  if v_inv_acct_id is not null and v_ap_acct_id is not null and v_receipt_total > 0 then
    insert into public.gl_entries (company_id, posting_date, account_id, voucher_type, voucher_id, debit, credit, remarks, created_by)
    values
      (v_po.company_id, current_date, v_inv_acct_id, 'purchase_receipt', v_po.id, v_receipt_total, 0, format('Inventory receipt %s', v_po.po_number), p_user_id),
      (v_po.company_id, current_date, v_ap_acct_id, 'purchase_receipt', v_po.id, 0, v_receipt_total, format('AP accrual %s', v_po.po_number), p_user_id);
  end if;

  return v_po;
end;
$$;

-- 6. SEC-13: Admin lockout protection on users (set_user_role & set_user_active)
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
  v_other_admins integer;
begin
  select * into v_target from public.users where id = p_target_user_id for update;
  if not found then raise exception 'User % not found', p_target_user_id; end if;
  perform public.assert_tenant_access(v_target.company_id);

  v_actor_id := nullif(current_setting('app.user_id', true), '')::bigint;
  if v_actor_id is null then raise exception 'Admin actor context (app.user_id) is required to change user roles'; end if;

  select exists (select 1 from public.users where id = v_actor_id and company_id = v_target.company_id and role = 'admin' and is_active = true) into v_is_admin;
  if not v_is_admin then raise exception 'Only an active company admin can change user roles'; end if;

  if v_target.role = 'admin' and p_new_role <> 'admin' then
    select count(*) into v_other_admins from public.users where company_id = v_target.company_id and role = 'admin' and is_active = true and id <> v_target.id;
    if v_other_admins = 0 then raise exception 'Cannot demote the last active admin of company %', v_target.company_id; end if;
  end if;

  update public.users set role = p_new_role where id = p_target_user_id returning * into v_target;
  return v_target;
end;
$$;

create or replace function public.set_user_active(p_target_user_id bigint, p_is_active boolean)
returns public.users
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_target public.users;
  v_actor_id bigint;
  v_is_admin boolean;
  v_other_admins integer;
begin
  select * into v_target from public.users where id = p_target_user_id for update;
  if not found then raise exception 'User % not found', p_target_user_id; end if;
  perform public.assert_tenant_access(v_target.company_id);

  v_actor_id := nullif(current_setting('app.user_id', true), '')::bigint;
  if v_actor_id is null then raise exception 'Admin actor context (app.user_id) is required to change user active status'; end if;

  select exists (select 1 from public.users where id = v_actor_id and company_id = v_target.company_id and role = 'admin' and is_active = true) into v_is_admin;
  if not v_is_admin then raise exception 'Only an active company admin can activate or deactivate users'; end if;

  if v_target.role = 'admin' and not p_is_active then
    select count(*) into v_other_admins from public.users where company_id = v_target.company_id and role = 'admin' and is_active = true and id <> v_target.id;
    if v_other_admins = 0 then raise exception 'Cannot deactivate the last active admin of company %', v_target.company_id; end if;
  end if;

  update public.users set is_active = p_is_active where id = p_target_user_id returning * into v_target;
  return v_target;
end;
$$;

revoke update on public.users, public.purchase_orders, public.purchase_order_items from erp_app;
grant update (email, full_name, last_login_at) on public.users to erp_app;
grant update (warehouse_id, order_date, expected_date, notes) on public.purchase_orders to erp_app;
grant update (item_id, quantity, unit_cost, tax_rate) on public.purchase_order_items to erp_app;

grant execute on function
  public.cancel_sales_order(bigint, text, bigint),
  public.submit_purchase_order(bigint, bigint),
  public.receive_purchase_order(bigint, bigint),
  public.set_user_active(bigint, boolean)
to erp_app;

-- 7. SEC-16: Composite tenant-safe created_by foreign keys + supporting indexes
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'sales_orders_company_created_by_fkey') then
    alter table public.sales_orders add constraint sales_orders_company_created_by_fkey
      foreign key (company_id, created_by) references public.users(company_id, id) on delete set null (created_by);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'invoices_company_created_by_fkey') then
    alter table public.invoices add constraint invoices_company_created_by_fkey
      foreign key (company_id, created_by) references public.users(company_id, id) on delete set null (created_by);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'purchase_orders_company_created_by_fkey') then
    alter table public.purchase_orders add constraint purchase_orders_company_created_by_fkey
      foreign key (company_id, created_by) references public.users(company_id, id) on delete set null (created_by);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'payments_company_created_by_fkey') then
    alter table public.payments add constraint payments_company_created_by_fkey
      foreign key (company_id, created_by) references public.users(company_id, id) on delete set null (created_by);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'stock_ledger_company_created_by_fkey') then
    alter table public.stock_ledger_entries add constraint stock_ledger_company_created_by_fkey
      foreign key (company_id, created_by) references public.users(company_id, id) on delete set null (created_by);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'gl_entries_company_created_by_fkey') then
    alter table public.gl_entries add constraint gl_entries_company_created_by_fkey
      foreign key (company_id, created_by) references public.users(company_id, id) on delete set null (created_by);
  end if;
end $$;

create index if not exists sales_orders_company_created_by_idx on public.sales_orders (company_id, created_by);
create index if not exists invoices_company_created_by_idx on public.invoices (company_id, created_by);
create index if not exists purchase_orders_company_created_by_idx on public.purchase_orders (company_id, created_by);
create index if not exists payments_company_created_by_idx on public.payments (company_id, created_by);
create index if not exists stock_ledger_company_created_by_idx on public.stock_ledger_entries (company_id, created_by);
create index if not exists gl_entries_company_created_by_idx on public.gl_entries (company_id, created_by);

insert into public.schema_migrations (version, name)
values ('006', 'lifecycle_guards_po_workflows_and_rbac')
on conflict (version) do nothing;

commit;
