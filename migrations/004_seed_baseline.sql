-- Migration 004: Baseline Reference Seed & End-to-End Verification Script

begin;

do $$
declare
  v_company_id bigint;
  v_admin_id bigint;
  v_wh_id bigint;
  v_assets_id bigint;
  v_liab_id bigint;
  v_equity_id bigint;
  v_income_id bigint;
  v_exp_id bigint;
  v_cust1_id bigint;
  v_item1_id bigint;
  v_item2_id bigint;
  v_order_id bigint;
  v_inv public.invoices;
  v_pay public.payments;
begin
  insert into public.companies (company_code, name, currency_code, tax_id, address)
  values ('COMP-001', 'Primary ERP Company', 'INR', '33AABCU9603R1ZM', 'Chennai, Tamil Nadu, India')
  on conflict (company_code) do update set name = excluded.name
  returning id into v_company_id;

  insert into public.users (company_id, email, full_name, role)
  values (v_company_id, 'admin@erp.local', 'ERP Administrator', 'admin')
  on conflict (company_id, lower(email)) do update set full_name = excluded.full_name
  returning id into v_admin_id;

  perform set_config('app.user_id', v_admin_id::text, true);

  insert into public.warehouses (company_id, warehouse_code, name, location, is_default)
  values (v_company_id, 'WH-MAIN', 'Main Warehouse', 'Central Hub', true)
  on conflict (company_id, warehouse_code) do update set name = excluded.name
  returning id into v_wh_id;

  insert into public.accounts (company_id, account_code, name, account_type, is_group)
  values (v_company_id, '1000', 'Assets', 'asset', true)
  on conflict (company_id, account_code) do update set name = excluded.name
  returning id into v_assets_id;

  insert into public.accounts (company_id, account_code, name, account_type, is_group)
  values (v_company_id, '2000', 'Liabilities', 'liability', true)
  on conflict (company_id, account_code) do update set name = excluded.name
  returning id into v_liab_id;

  insert into public.accounts (company_id, account_code, name, account_type, is_group)
  values (v_company_id, '3000', 'Equity', 'equity', true)
  on conflict (company_id, account_code) do update set name = excluded.name
  returning id into v_equity_id;

  insert into public.accounts (company_id, account_code, name, account_type, is_group)
  values (v_company_id, '4000', 'Income', 'income', true)
  on conflict (company_id, account_code) do update set name = excluded.name
  returning id into v_income_id;

  insert into public.accounts (company_id, account_code, name, account_type, is_group)
  values (v_company_id, '5000', 'Expenses', 'expense', true)
  on conflict (company_id, account_code) do update set name = excluded.name
  returning id into v_exp_id;

  insert into public.accounts (company_id, account_code, name, account_type, parent_account_id, is_group)
  values
    (v_company_id, '1110', 'Cash & Bank', 'asset', v_assets_id, false),
    (v_company_id, '1120', 'Accounts Receivable', 'asset', v_assets_id, false),
    (v_company_id, '1130', 'Inventory Asset', 'asset', v_assets_id, false),
    (v_company_id, '2110', 'Accounts Payable', 'liability', v_liab_id, false),
    (v_company_id, '2120', 'Tax Payable (GST)', 'liability', v_liab_id, false),
    (v_company_id, '3100', 'Owner Equity', 'equity', v_equity_id, false),
    (v_company_id, '4100', 'Sales Revenue', 'income', v_income_id, false),
    (v_company_id, '5100', 'Cost of Goods Sold', 'expense', v_exp_id, false),
    (v_company_id, '5200', 'Operating Expenses', 'expense', v_exp_id, false)
  on conflict (company_id, account_code) do nothing;

  if not exists (select 1 from public.customers where company_id = v_company_id) then
    insert into public.customers (company_id, customer_code, name, email, phone, billing_address, credit_limit, payment_terms_days)
    values (v_company_id, 'CUST-001', 'Acme Retail Pvt Ltd', 'billing@acmeretail.example', '+91-98400-11111', 'Anna Salai, Chennai', 500000.00, 30)
    returning id into v_cust1_id;

    insert into public.customers (company_id, customer_code, name, email, phone, billing_address, credit_limit, payment_terms_days)
    values (v_company_id, 'CUST-002', 'South Star Distributors', 'orders@southstar.example', '+91-98400-22222', 'RS Puram, Coimbatore', 250000.00, 15);

    insert into public.suppliers (company_id, supplier_code, name, email, phone, billing_address, payment_terms_days)
    values (v_company_id, 'SUP-001', 'Global Components Supply', 'sales@globalcomp.example', '+91-98400-33333', 'Peenya, Bengaluru', 30);

    insert into public.items (company_id, item_code, sku, name, description, category, unit_of_measure, cost_price, unit_price, tax_rate, reorder_level)
    values (v_company_id, 'ITEM-001', 'SKU-ERP-PRO', 'Industrial Barcode Scanner', 'Wireless 2D QR/barcode scanner with USB cradle', 'Hardware', 'Nos', 3200.00, 4500.00, 18.00, 10)
    returning id into v_item1_id;

    insert into public.items (company_id, item_code, sku, name, description, category, unit_of_measure, cost_price, unit_price, tax_rate, reorder_level)
    values (v_company_id, 'ITEM-002', 'SKU-LBL-100', 'Thermal Label Roll (1000 pcs)', '4x6 inch direct thermal shipping labels', 'Consumables', 'Roll', 280.00, 450.00, 12.00, 25)
    returning id into v_item2_id;

    insert into public.items (company_id, item_code, sku, name, description, category, unit_of_measure, cost_price, unit_price, tax_rate, reorder_level, track_inventory)
    values (v_company_id, 'ITEM-003', 'SKU-SVC-SET', 'ERP Onboarding & Training', 'Remote setup and staff onboarding package', 'Services', 'Hrs', 0.00, 2500.00, 18.00, 0, false);

    insert into public.stock_ledger_entries (company_id, item_id, warehouse_id, voucher_type, qty_change, valuation_rate, notes, created_by)
    values
      (v_company_id, v_item1_id, v_wh_id, 'opening', 50, 3200.00, 'Initial opening stock', v_admin_id),
      (v_company_id, v_item2_id, v_wh_id, 'opening', 200, 280.00, 'Initial opening stock', v_admin_id);

    insert into public.sales_orders (company_id, order_number, customer_id, warehouse_id, status, notes, created_by)
    values (v_company_id, public.next_doc_number(v_company_id, 'SO'), v_cust1_id, v_wh_id, 'draft', 'Initial launch order', v_admin_id)
    returning id into v_order_id;

    insert into public.sales_order_items (company_id, sales_order_id, item_id, quantity, unit_price, discount_amount, tax_rate)
    values
      (v_company_id, v_order_id, v_item1_id, 4, 4500.00, 500.00, 18.00),
      (v_company_id, v_order_id, v_item2_id, 10, 450.00, 0.00, 12.00);

    perform public.confirm_sales_order(v_order_id, v_admin_id);
    perform public.deliver_sales_order(v_order_id, v_admin_id);
    v_inv := public.create_invoice_from_order(v_order_id, v_admin_id);
    v_pay := public.record_invoice_payment(v_inv.id, v_inv.total_amount, 'bank_transfer', 'UTR-20261205-001', v_admin_id);
  end if;
end $$;

insert into public.schema_migrations (version, name)
values ('004', 'baseline_seed_and_workflow_test')
on conflict (version) do nothing;

commit;
