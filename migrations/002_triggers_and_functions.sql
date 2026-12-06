-- Migration 002: Business Logic Functions, Triggers, Ledger Guards & Audit Trail

begin;

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create or replace function public.prevent_immutable_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Table %.% is immutable (append-only ledger); % is not allowed', tg_table_schema, tg_table_name, tg_op;
end;
$$;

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
    v_company_id := nullif(v_new ->> 'company_id', '')::bigint;
    v_record_id := coalesce(v_new ->> 'id', '');
    insert into public.audit_logs (company_id, table_name, record_id, action, actor_role, actor_user_id, new_data)
    values (v_company_id, tg_table_name, v_record_id, tg_op, current_user, v_actor_user_id, v_new);
    return new;
  elsif tg_op = 'UPDATE' then
    v_old := to_jsonb(old);
    v_new := to_jsonb(new);
    if v_old = v_new then
      return new;
    end if;
    select array_agg(n.key order by n.key)
    into v_changed
    from jsonb_each(v_new) n
    where (v_old -> n.key) is distinct from n.value;

    v_company_id := coalesce(nullif(v_new ->> 'company_id', '')::bigint, nullif(v_old ->> 'company_id', '')::bigint);
    v_record_id := coalesce(v_new ->> 'id', v_old ->> 'id', '');
    insert into public.audit_logs (company_id, table_name, record_id, action, actor_role, actor_user_id, old_data, new_data, changed_fields)
    values (v_company_id, tg_table_name, v_record_id, tg_op, current_user, v_actor_user_id, v_old, v_new, v_changed);
    return new;
  elsif tg_op = 'DELETE' then
    v_old := to_jsonb(old);
    v_company_id := nullif(v_old ->> 'company_id', '')::bigint;
    v_record_id := coalesce(v_old ->> 'id', '');
    insert into public.audit_logs (company_id, table_name, record_id, action, actor_role, actor_user_id, old_data)
    values (v_company_id, tg_table_name, v_record_id, tg_op, current_user, v_actor_user_id, v_old);
    return old;
  end if;
  return null;
end;
$$;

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
  insert into public.document_sequences (company_id, prefix, fiscal_year, last_number)
  values (p_company_id, upper(trim(p_prefix)), p_year, 1)
  on conflict (company_id, prefix, fiscal_year)
  do update set last_number = public.document_sequences.last_number + 1
  returning last_number into v_next;

  return format('%s-%s-%s', upper(trim(p_prefix)), p_year, lpad(v_next::text, 5, '0'));
end;
$$;

create or replace function public.recalc_sales_order_totals()
returns trigger
language plpgsql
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

create or replace function public.apply_stock_ledger_entry()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_qty_on_hand numeric(12,3);
  v_qty_reserved numeric(12,3);
  v_new_balance numeric(12,3);
  v_total_item_stock numeric(12,3);
begin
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

create or replace function public.sync_invoice_payment()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_invoice_id bigint;
  v_total numeric(12,2);
  v_status text;
  v_paid numeric(12,2);
begin
  v_invoice_id := coalesce(new.invoice_id, old.invoice_id);
  if v_invoice_id is null then
    return coalesce(new, old);
  end if;

  select total_amount, status
  into v_total, v_status
  from public.invoices
  where id = v_invoice_id
  for update;

  select coalesce(sum(amount), 0)
  into v_paid
  from public.payments
  where invoice_id = v_invoice_id
    and payment_type = 'receive'
    and status = 'posted';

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

create or replace function public.confirm_sales_order(
  p_order_id bigint,
  p_user_id bigint default null
)
returns public.sales_orders
language plpgsql
set search_path = ''
as $$
declare
  v_order public.sales_orders;
  v_line record;
  v_ws record;
  v_line_count integer;
begin
  select * into v_order
  from public.sales_orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'Sales order % not found', p_order_id;
  end if;

  if v_order.status <> 'draft' then
    raise exception 'Sales order % must be in draft status to confirm (current: %)', p_order_id, v_order.status;
  end if;

  if v_order.warehouse_id is null then
    raise exception 'Sales order % requires a warehouse_id before confirmation', p_order_id;
  end if;

  select count(*) into v_line_count
  from public.sales_order_items
  where sales_order_id = p_order_id;

  if v_line_count = 0 then
    raise exception 'Sales order % has no line items', p_order_id;
  end if;

  for v_line in
    select soi.item_id, sum(soi.quantity) as req_qty, i.track_inventory
    from public.sales_order_items soi
    join public.items i on i.id = soi.item_id
    where soi.sales_order_id = p_order_id
    group by soi.item_id, i.track_inventory
    order by soi.item_id
  loop
    if v_line.track_inventory then
      select * into v_ws
      from public.warehouse_stock
      where warehouse_id = v_order.warehouse_id and item_id = v_line.item_id
      for update;

      if not found or (v_ws.qty_on_hand - v_ws.qty_reserved) < v_line.req_qty then
        raise exception 'Insufficient available stock for item_id=% in warehouse_id=% (required=%, available=%)',
          v_line.item_id, v_order.warehouse_id, v_line.req_qty, coalesce(v_ws.qty_on_hand - v_ws.qty_reserved, 0);
      end if;

      update public.warehouse_stock
      set qty_reserved = qty_reserved + v_line.req_qty
      where id = v_ws.id;
    end if;
  end loop;

  update public.sales_orders
  set status = 'confirmed',
      confirmed_at = now()
  where id = p_order_id
  returning * into v_order;

  return v_order;
end;
$$;

create or replace function public.deliver_sales_order(
  p_order_id bigint,
  p_user_id bigint default null
)
returns public.sales_orders
language plpgsql
set search_path = ''
as $$
declare
  v_order public.sales_orders;
  v_line record;
  v_remaining numeric(12,3);
begin
  select * into v_order
  from public.sales_orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'Sales order % not found', p_order_id;
  end if;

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

      update public.sales_order_items
      set delivered_qty = quantity
      where id = v_line.line_id;
    end if;
  end loop;

  update public.sales_orders
  set status = 'fulfilled'
  where id = p_order_id
  returning * into v_order;

  return v_order;
end;
$$;

create or replace function public.create_invoice_from_order(
  p_order_id bigint,
  p_user_id bigint default null
)
returns public.invoices
language plpgsql
set search_path = ''
as $$
declare
  v_order public.sales_orders;
  v_terms integer;
  v_inv_number text;
  v_invoice public.invoices;
  v_ar_acct_id bigint;
  v_rev_acct_id bigint;
  v_tax_acct_id bigint;
  v_net_rev numeric(12,2);
begin
  select * into v_order
  from public.sales_orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'Sales order % not found', p_order_id;
  end if;

  if v_order.status not in ('confirmed', 'fulfilled') then
    raise exception 'Sales order % must be confirmed or fulfilled to invoice (current: %)', p_order_id, v_order.status;
  end if;

  select payment_terms_days into v_terms
  from public.customers
  where id = v_order.customer_id;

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
  select
    soi.company_id, v_invoice.id, soi.item_id, i.name, soi.quantity, soi.unit_price, soi.discount_amount, soi.tax_rate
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
set search_path = ''
as $$
declare
  v_invoice public.invoices;
  v_pay_number text;
  v_payment public.payments;
  v_cash_acct_id bigint;
  v_ar_acct_id bigint;
begin
  select * into v_invoice
  from public.invoices
  where id = p_invoice_id
  for update;

  if not found then
    raise exception 'Invoice % not found', p_invoice_id;
  end if;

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

-- Updated-at triggers
create or replace trigger companies_set_updated_at before update on public.companies for each row execute function public.set_updated_at();
create or replace trigger users_set_updated_at before update on public.users for each row execute function public.set_updated_at();
create or replace trigger customers_set_updated_at before update on public.customers for each row execute function public.set_updated_at();
create or replace trigger suppliers_set_updated_at before update on public.suppliers for each row execute function public.set_updated_at();
create or replace trigger warehouses_set_updated_at before update on public.warehouses for each row execute function public.set_updated_at();
create or replace trigger items_set_updated_at before update on public.items for each row execute function public.set_updated_at();
create or replace trigger warehouse_stock_set_updated_at before update on public.warehouse_stock for each row execute function public.set_updated_at();
create or replace trigger sales_orders_set_updated_at before update on public.sales_orders for each row execute function public.set_updated_at();
create or replace trigger invoices_set_updated_at before update on public.invoices for each row execute function public.set_updated_at();
create or replace trigger purchase_orders_set_updated_at before update on public.purchase_orders for each row execute function public.set_updated_at();
create or replace trigger accounts_set_updated_at before update on public.accounts for each row execute function public.set_updated_at();
create or replace trigger payments_set_updated_at before update on public.payments for each row execute function public.set_updated_at();

-- Append-only ledger immutability guards
create or replace trigger stock_ledger_immutable before update or delete on public.stock_ledger_entries for each row execute function public.prevent_immutable_mutation();
create or replace trigger gl_entries_immutable before update or delete on public.gl_entries for each row execute function public.prevent_immutable_mutation();
create or replace trigger audit_logs_immutable before update or delete on public.audit_logs for each row execute function public.prevent_immutable_mutation();

-- Operational sync triggers
create or replace trigger stock_ledger_apply_balance before insert on public.stock_ledger_entries for each row execute function public.apply_stock_ledger_entry();
create or replace trigger sales_order_items_recalc_totals after insert or update or delete on public.sales_order_items for each row execute function public.recalc_sales_order_totals();
create or replace trigger invoice_items_recalc_totals after insert or update or delete on public.invoice_items for each row execute function public.recalc_invoice_totals();
create or replace trigger purchase_order_items_recalc_totals after insert or update or delete on public.purchase_order_items for each row execute function public.recalc_purchase_order_totals();
create or replace trigger payments_sync_invoice after insert or update of status, amount on public.payments for each row execute function public.sync_invoice_payment();

-- Audit trail triggers
create or replace trigger audit_customers after insert or update or delete on public.customers for each row execute function public.log_audit_event();
create or replace trigger audit_suppliers after insert or update or delete on public.suppliers for each row execute function public.log_audit_event();
create or replace trigger audit_items after insert or update or delete on public.items for each row execute function public.log_audit_event();
create or replace trigger audit_sales_orders after insert or update or delete on public.sales_orders for each row execute function public.log_audit_event();
create or replace trigger audit_invoices after insert or update or delete on public.invoices for each row execute function public.log_audit_event();
create or replace trigger audit_purchase_orders after insert or update or delete on public.purchase_orders for each row execute function public.log_audit_event();
create or replace trigger audit_payments after insert or update or delete on public.payments for each row execute function public.log_audit_event();

insert into public.schema_migrations (version, name)
values ('002', 'triggers_functions_and_audit')
on conflict (version) do nothing;

commit;
