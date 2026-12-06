-- Complete 24-Test Non-Destructive ERP Security & Workflow Audit Suite (v2)
-- Run via: psql "$DATABASE_URL" -f tests/security_audit.sql
-- Exercises real least-privilege login roles erp_backend and erp_analytics inside rolled-back subtransactions.

begin;

create or replace function pg_temp.run_complete_audit_v2()
returns table (
  out_id text,
  out_severity text,
  out_test text,
  out_result text,
  out_evidence text
)
language plpgsql
as $$
declare
  v_comp2_id bigint;
  v_cust2_id bigint;
  v_user2_id bigint;
  v_wh1_id bigint;
  v_cust1_id bigint;
  v_sup1_id bigint;
  v_item1_id bigint;
  v_admin1_id bigint;
  v_acct_cash bigint;
  v_acct_exp bigint;
  v_pay_id bigint;
  v_order_id bigint;
  v_po_id bigint;
  v_doc text;
  v_cnt integer;
  v_gl_ar numeric;
  v_inv_due numeric;
  v_sum_dr numeric;
  v_sum_cr numeric;
  v_res_before numeric;
  v_res_after numeric;
  v_stock_before numeric;
  v_stock_after numeric;
  v_inv public.invoices;
  v_pay public.payments;
  v_po public.purchase_orders;
begin
  select id into v_wh1_id from public.warehouses where company_id = 1 limit 1;
  select id into v_cust1_id from public.customers where company_id = 1 limit 1;
  select id into v_sup1_id from public.suppliers where company_id = 1 limit 1;
  select id into v_item1_id from public.items where company_id = 1 and item_code = 'ITEM-001';
  select id into v_admin1_id from public.users where company_id = 1 and role = 'admin' limit 1;
  select id into v_acct_cash from public.accounts where company_id = 1 and account_code = '1110';
  select id into v_acct_exp from public.accounts where company_id = 1 and account_code = '5200';

  -- SEC-01
  begin
    insert into public.companies (company_code, name) values ('COMP-V2-01', 'Victim 1') returning id into v_comp2_id;
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    v_doc := public.next_doc_number(v_comp2_id, 'INV');
    execute 'reset role';
    out_id := 'SEC-01'; out_severity := 'CRITICAL'; out_test := 'Cross-tenant sequence hijack (next_doc_number)';
    out_result := 'FAIL'; out_evidence := format('Generated %s for tenant %s', v_doc, v_comp2_id); return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-01'; out_severity := 'CRITICAL'; out_test := 'Cross-tenant sequence hijack (next_doc_number)';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-02A & 02B
  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    update public.invoices set paid_amount = 0, status = 'draft' where id = 1;
    execute 'reset role';
    out_id := 'SEC-02A'; out_severity := 'CRITICAL'; out_test := 'Direct UPDATE invoices.paid_amount/status';
    out_result := 'FAIL'; out_evidence := 'Mutated paid_amount/status'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-02A'; out_severity := 'CRITICAL'; out_test := 'Direct UPDATE invoices.paid_amount/status';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    insert into public.invoices (company_id, invoice_number, customer_id, status, total_amount, paid_amount)
    values (1, 'INV-FORGE-2B', v_cust1_id, 'paid', 1000, 1000);
    execute 'reset role';
    out_id := 'SEC-02B'; out_severity := 'CRITICAL'; out_test := 'Direct INSERT forged paid invoice';
    out_result := 'FAIL'; out_evidence := 'Inserted paid invoice directly'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-02B'; out_severity := 'CRITICAL'; out_test := 'Direct INSERT forged paid invoice';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-03A & 03B
  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    update public.warehouse_stock set qty_on_hand = 99999 where warehouse_id = v_wh1_id and item_id = v_item1_id;
    execute 'reset role';
    out_id := 'SEC-03A'; out_severity := 'CRITICAL'; out_test := 'Direct UPDATE warehouse_stock.qty_on_hand';
    out_result := 'FAIL'; out_evidence := 'Mutated warehouse_stock'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-03A'; out_severity := 'CRITICAL'; out_test := 'Direct UPDATE warehouse_stock.qty_on_hand';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    update public.items set stock_qty = 99999 where id = v_item1_id;
    execute 'reset role';
    out_id := 'SEC-03B'; out_severity := 'CRITICAL'; out_test := 'Direct UPDATE items.stock_qty';
    out_result := 'FAIL'; out_evidence := 'Mutated items.stock_qty'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-03B'; out_severity := 'CRITICAL'; out_test := 'Direct UPDATE items.stock_qty';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-04A & 04B
  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    insert into public.gl_entries (company_id, posting_date, account_id, voucher_type, voucher_id, debit, credit)
    values (1, current_date, v_acct_cash, 'journal', 99999, 100000, 0);
    execute 'reset role';
    out_id := 'SEC-04A'; out_severity := 'HIGH'; out_test := 'Direct INSERT gl_entries blocked';
    out_result := 'FAIL'; out_evidence := 'Inserted directly into gl_entries'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-04A'; out_severity := 'HIGH'; out_test := 'Direct INSERT gl_entries blocked';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    perform public.post_journal_entry(1, current_date, 99998, 'Unbalanced',
      jsonb_build_array(
        jsonb_build_object('account_id', v_acct_exp, 'debit', 500, 'credit', 0),
        jsonb_build_object('account_id', v_acct_cash, 'debit', 0, 'credit', 400)
      ), v_admin1_id);
    execute 'reset role';
    out_id := 'SEC-04B'; out_severity := 'HIGH'; out_test := 'Unbalanced post_journal_entry rejected';
    out_result := 'FAIL'; out_evidence := 'Accepted unbalanced JE'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-04B'; out_severity := 'HIGH'; out_test := 'Unbalanced post_journal_entry rejected';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-05
  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    perform public.create_invoice_from_order(1, v_admin1_id);
    execute 'reset role';
    out_id := 'SEC-05'; out_severity := 'HIGH'; out_test := 'Double-invoicing same Sales Order blocked';
    out_result := 'FAIL'; out_evidence := 'Duplicate invoice created'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-05'; out_severity := 'HIGH'; out_test := 'Double-invoicing same Sales Order blocked';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-06
  begin
    insert into public.companies (company_code, name) values ('COMP-V2-06', 'Victim 6') returning id into v_comp2_id;
    insert into public.customers (company_id, customer_code, name) values (v_comp2_id, 'CUST-V2-6', 'Victim 6') returning id into v_cust2_id;
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    insert into public.sales_orders (company_id, order_number, customer_id, warehouse_id) values (1, 'SO-XT-6', v_cust2_id, v_wh1_id);
    execute 'reset role';
    out_id := 'SEC-06'; out_severity := 'CRITICAL'; out_test := 'Cross-tenant Foreign Key linkage blocked';
    out_result := 'FAIL'; out_evidence := 'Linked cross-tenant customer'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-06'; out_severity := 'CRITICAL'; out_test := 'Cross-tenant Foreign Key linkage blocked';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-07
  begin
    select id into v_pay_id from public.payments where company_id = 1 and status = 'posted' limit 1;
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    perform public.void_payment(v_pay_id, 'Test void', v_admin1_id);
    select coalesce(sum(balance_due), 0) into v_inv_due from public.invoices where company_id = 1 and status <> 'cancelled';
    select coalesce(net_balance, 0) into v_gl_ar from public.v_trial_balance where company_id = 1 and account_code = '1120';
    select sum(total_debit), sum(total_credit) into v_sum_dr, v_sum_cr from public.v_trial_balance where company_id = 1;
    execute 'reset role';
    out_id := 'SEC-07'; out_severity := 'HIGH'; out_test := 'void_payment() reconciles AR & Trial Balance';
    if v_inv_due = v_gl_ar and v_sum_dr = v_sum_cr then
      out_result := 'PASS'; out_evidence := format('AR=%s = GL=%s, TB %s=%s', v_inv_due, v_gl_ar, v_sum_dr, v_sum_cr);
    else
      out_result := 'FAIL'; out_evidence := format('Drift AR=%s GL=%s', v_inv_due, v_gl_ar);
    end if;
    return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-07'; out_severity := 'HIGH'; out_test := 'void_payment() reconciles AR & Trial Balance';
      out_result := 'FAIL'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-08
  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    perform set_config('app.user_id', '', true);
    insert into public.users (company_id, email, full_name, role) values (1, 'rogue8@erp.local', 'Rogue', 'admin');
    execute 'reset role';
    out_id := 'SEC-08'; out_severity := 'MEDIUM'; out_test := 'Unauthenticated admin creation blocked';
    out_result := 'FAIL'; out_evidence := 'Created admin without admin actor'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-08'; out_severity := 'MEDIUM'; out_test := 'Unauthenticated admin creation blocked';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-09
  begin
    insert into public.companies (company_code, name) values ('COMP-V2-09', 'Victim 9') returning id into v_comp2_id;
    insert into public.customers (company_id, customer_code, name) values (v_comp2_id, 'CUST-SEC-9', 'Secret 9') returning id into v_cust2_id;
    execute 'set local role erp_analytics';
    perform set_config('app.company_id', '1', true);
    select count(*) into v_cnt from public.customers where id = v_cust2_id;
    execute 'reset role';
    out_id := 'SEC-09'; out_severity := 'CONTROL'; out_test := 'erp_analytics RLS SELECT isolation';
    out_result := case when v_cnt = 0 then 'PASS' else 'FAIL' end;
    out_evidence := format('Tenant 1 erp_analytics sees %s rows from Tenant 2', v_cnt); return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-09'; out_severity := 'CONTROL'; out_test := 'erp_analytics RLS SELECT isolation';
      out_result := 'FAIL'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-10A & 10B
  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    update public.invoice_items set unit_price = 99999 where invoice_id = 1;
    execute 'reset role';
    out_id := 'SEC-10A'; out_severity := 'CRITICAL'; out_test := 'Posted/paid invoice_items immutability';
    out_result := 'FAIL'; out_evidence := 'Altered posted invoice_items'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-10A'; out_severity := 'CRITICAL'; out_test := 'Posted/paid invoice_items immutability';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    delete from public.sales_order_items where sales_order_id = 1;
    execute 'reset role';
    out_id := 'SEC-10B'; out_severity := 'CRITICAL'; out_test := 'Fulfilled sales_order_items immutability';
    out_result := 'FAIL'; out_evidence := 'Deleted fulfilled sales_order_items'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-10B'; out_severity := 'CRITICAL'; out_test := 'Fulfilled sales_order_items immutability';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-11 & SEC-12
  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    insert into public.sales_orders (company_id, order_number, customer_id, warehouse_id, status, total_amount)
    values (1, 'SO-FORGE-11', v_cust1_id, v_wh1_id, 'fulfilled', 50000);
    execute 'reset role';
    out_id := 'SEC-11'; out_severity := 'CRITICAL'; out_test := 'Forged non-draft sales_order INSERT blocked';
    out_result := 'FAIL'; out_evidence := 'Inserted fulfilled order directly'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-11'; out_severity := 'CRITICAL'; out_test := 'Forged non-draft sales_order INSERT blocked';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    insert into public.purchase_orders (company_id, po_number, supplier_id, warehouse_id, status, total_amount)
    values (1, 'PO-FORGE-12', v_sup1_id, v_wh1_id, 'received', 75000);
    execute 'reset role';
    out_id := 'SEC-12'; out_severity := 'HIGH'; out_test := 'Forged non-draft purchase_order INSERT blocked';
    out_result := 'FAIL'; out_evidence := 'Inserted received PO directly'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-12'; out_severity := 'HIGH'; out_test := 'Forged non-draft purchase_order INSERT blocked';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-13A & 13B
  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    update public.users set is_active = false where id = v_admin1_id;
    execute 'reset role';
    out_id := 'SEC-13A'; out_severity := 'HIGH'; out_test := 'Direct UPDATE users.is_active blocked';
    out_result := 'FAIL'; out_evidence := 'Deactivated admin directly'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-13A'; out_severity := 'HIGH'; out_test := 'Direct UPDATE users.is_active blocked';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    perform set_config('app.user_id', v_admin1_id::text, true);
    perform public.set_user_active(v_admin1_id, false);
    execute 'reset role';
    out_id := 'SEC-13B'; out_severity := 'HIGH'; out_test := 'Last active admin self-lockout blocked';
    out_result := 'FAIL'; out_evidence := 'Deactivated last active admin'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-13B'; out_severity := 'HIGH'; out_test := 'Last active admin self-lockout blocked';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-14
  select count(*) into v_cnt
  from pg_trigger t
  join pg_class c on c.oid = t.tgrelid
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relname in ('companies', 'users', 'accounts', 'warehouses', 'customers', 'suppliers', 'items', 'sales_orders', 'invoices', 'purchase_orders', 'payments')
    and t.tgname like 'audit_%';
  out_id := 'SEC-14'; out_severity := 'MEDIUM'; out_test := 'Immutable audit triggers on all 11 core tables';
  out_result := case when v_cnt = 11 then 'PASS' else 'FAIL' end;
  out_evidence := format('%s/11 core/security tables audited', v_cnt); return next;

  -- SEC-15
  begin
    execute 'set local role erp_analytics';
    perform set_config('app.company_id', '1', true);
    insert into public.customers (company_id, customer_code, name) values (1, 'CUST-RO-FAIL', 'Blocked');
    execute 'reset role';
    out_id := 'SEC-15'; out_severity := 'HIGH'; out_test := 'erp_analytics login role strictly read-only';
    out_result := 'FAIL'; out_evidence := 'erp_analytics wrote to customers'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-15'; out_severity := 'HIGH'; out_test := 'erp_analytics login role strictly read-only';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- SEC-16
  begin
    insert into public.companies (company_code, name) values ('COMP-V2-16', 'Victim 16') returning id into v_comp2_id;
    insert into public.users (company_id, email, full_name, role) values (v_comp2_id, 'u16@victim.local', 'Victim User', 'sales') returning id into v_user2_id;
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    insert into public.sales_orders (company_id, order_number, customer_id, warehouse_id, created_by)
    values (1, 'SO-XT-USER16', v_cust1_id, v_wh1_id, v_user2_id);
    execute 'reset role';
    out_id := 'SEC-16'; out_severity := 'MEDIUM'; out_test := 'Cross-tenant created_by user attribution blocked';
    out_result := 'FAIL'; out_evidence := 'Attributed Tenant 1 order to Tenant 2 user'; return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'SEC-16'; out_severity := 'MEDIUM'; out_test := 'Cross-tenant created_by user attribution blocked';
      out_result := 'PASS'; out_evidence := sqlerrm; return next;
    end if;
  end;

  -- FUNC-01, FUNC-02, FUNC-03
  begin
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    perform set_config('app.user_id', v_admin1_id::text, true);
    insert into public.sales_orders (company_id, order_number, customer_id, warehouse_id, notes, created_by)
    values (1, public.next_doc_number(1, 'SO'), v_cust1_id, v_wh1_id, 'erp_backend O2C test', v_admin1_id)
    returning id into v_order_id;
    insert into public.sales_order_items (company_id, sales_order_id, item_id, quantity, unit_price, tax_rate)
    values (1, v_order_id, v_item1_id, 2, 4500.00, 18.00);
    perform public.confirm_sales_order(v_order_id, v_admin1_id);
    perform public.deliver_sales_order(v_order_id, v_admin1_id);
    v_inv := public.create_invoice_from_order(v_order_id, v_admin1_id);
    v_pay := public.record_invoice_payment(v_inv.id, v_inv.total_amount, 'upi', 'UPI-V2', v_admin1_id);
    select sum(total_debit), sum(total_credit) into v_sum_dr, v_sum_cr from public.v_trial_balance where company_id = 1;
    execute 'reset role';
    out_id := 'FUNC-01'; out_severity := 'REGRESSION'; out_test := 'Order->Deliver->Invoice->Pay as erp_backend';
    out_result := case when v_inv.total_amount = 10620.00 and v_sum_dr = v_sum_cr then 'PASS' else 'FAIL' end;
    out_evidence := format('%s (10620.00) -> %s, TB %s=%s', v_inv.invoice_number, v_pay.payment_number, v_sum_dr, v_sum_cr);
    return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'FUNC-01'; out_severity := 'REGRESSION'; out_test := 'Order->Deliver->Invoice->Pay as erp_backend';
      out_result := 'FAIL'; out_evidence := sqlerrm; return next;
    end if;
  end;

  begin
    select qty_reserved into v_res_before from public.warehouse_stock where warehouse_id = v_wh1_id and item_id = v_item1_id;
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    perform set_config('app.user_id', v_admin1_id::text, true);
    insert into public.sales_orders (company_id, order_number, customer_id, warehouse_id, created_by)
    values (1, public.next_doc_number(1, 'SO'), v_cust1_id, v_wh1_id, v_admin1_id)
    returning id into v_order_id;
    insert into public.sales_order_items (company_id, sales_order_id, item_id, quantity, unit_price, tax_rate)
    values (1, v_order_id, v_item1_id, 5, 4500.00, 18.00);
    perform public.confirm_sales_order(v_order_id, v_admin1_id);
    perform public.cancel_sales_order(v_order_id, 'Customer cancelled', v_admin1_id);
    select qty_reserved into v_res_after from public.warehouse_stock where warehouse_id = v_wh1_id and item_id = v_item1_id;
    execute 'reset role';
    out_id := 'FUNC-02'; out_severity := 'REGRESSION'; out_test := 'cancel_sales_order() releases reserved stock';
    out_result := case when v_res_before = v_res_after then 'PASS' else 'FAIL' end;
    out_evidence := format('qty_reserved before=%s, after cancel=%s', v_res_before, v_res_after);
    return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'FUNC-02'; out_severity := 'REGRESSION'; out_test := 'cancel_sales_order() releases reserved stock';
      out_result := 'FAIL'; out_evidence := sqlerrm; return next;
    end if;
  end;

  begin
    select qty_on_hand into v_stock_before from public.warehouse_stock where warehouse_id = v_wh1_id and item_id = v_item1_id;
    execute 'set local role erp_backend';
    perform set_config('app.company_id', '1', true);
    perform set_config('app.user_id', v_admin1_id::text, true);
    insert into public.purchase_orders (company_id, po_number, supplier_id, warehouse_id, created_by)
    values (1, public.next_doc_number(1, 'PO'), v_sup1_id, v_wh1_id, v_admin1_id)
    returning id into v_po_id;
    insert into public.purchase_order_items (company_id, purchase_order_id, item_id, quantity, unit_cost, tax_rate)
    values (1, v_po_id, v_item1_id, 10, 3200.00, 18.00);
    perform public.submit_purchase_order(v_po_id, v_admin1_id);
    v_po := public.receive_purchase_order(v_po_id, v_admin1_id);
    select qty_on_hand into v_stock_after from public.warehouse_stock where warehouse_id = v_wh1_id and item_id = v_item1_id;
    select sum(total_debit), sum(total_credit) into v_sum_dr, v_sum_cr from public.v_trial_balance where company_id = 1;
    execute 'reset role';
    out_id := 'FUNC-03'; out_severity := 'REGRESSION'; out_test := 'PO->Submit->Receive syncs stock & balanced GL';
    out_result := case when v_po.status = 'received' and v_stock_after = v_stock_before + 10 and v_sum_dr = v_sum_cr then 'PASS' else 'FAIL' end;
    out_evidence := format('%s received: stock %s->%s, TB %s=%s', v_po.po_number, v_stock_before, v_stock_after, v_sum_dr, v_sum_cr);
    return next;
    raise exception 'POC_ROLLBACK';
  exception when others then
    execute 'reset role';
    if sqlerrm <> 'POC_ROLLBACK' then
      out_id := 'FUNC-03'; out_severity := 'REGRESSION'; out_test := 'PO->Submit->Receive syncs stock & balanced GL';
      out_result := 'FAIL'; out_evidence := sqlerrm; return next;
    end if;
  end;
end;
$$;

select * from pg_temp.run_complete_audit_v2();

rollback;
