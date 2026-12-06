import "server-only";
import { withTenant, type Db } from "./db";
import { ErpError } from "./errors";
import type { z } from "zod";
import type {
  customerCreateSchema,
  itemCreateSchema,
  paymentCreateSchema,
  purchaseOrderActions,
  purchaseOrderCreateSchema,
  reportNames,
  salesOrderActions,
  salesOrderCreateSchema,
} from "./validation";

// Tenant + actor always come from the transaction-local settings applied by
// withTenant(); never from request input.
const TENANT = "current_setting('app.company_id')::bigint";
const ACTOR = "current_setting('app.user_id')::bigint";

type Row = Record<string, unknown>;

async function rows<T extends Row = Row>(db: Db, sql: string, params: unknown[] = []): Promise<T[]> {
  return (await db.query<T>(sql, params)).rows;
}

async function one<T extends Row = Row>(db: Db, sql: string, params: unknown[] = []): Promise<T> {
  const result = await rows<T>(db, sql, params);
  if (!result[0]) throw new ErpError(404, "Record not found");
  return result[0];
}

// ---------- Dashboard ----------

export function getDashboard() {
  return withTenant(async (db) => {
    const kpis = await one(
      db,
      `select
         (select coalesce(sum(total_invoiced), 0) from v_sales_summary_monthly) as total_invoiced,
         (select coalesce(sum(total_collected), 0) from v_sales_summary_monthly) as total_collected,
         (select coalesce(sum(balance_due), 0) from v_accounts_receivable_aging) as ar_outstanding,
         (select count(*) from v_accounts_receivable_aging where days_overdue > 0) as overdue_invoices,
         (select coalesce(sum(stock_value), 0) from v_inventory_valuation) as stock_value,
         (select count(*) from v_inventory_valuation where needs_reorder) as reorder_items,
         (select count(*) from sales_orders where status in ('draft', 'confirmed')) as open_sales_orders,
         (select count(*) from purchase_orders where status in ('draft', 'submitted', 'partially_received')) as open_purchase_orders,
         (select coalesce(sum(total_debit), 0) from v_trial_balance) as gl_total_debit,
         (select coalesce(sum(total_credit), 0) from v_trial_balance) as gl_total_credit`,
    );
    const recentOrders = await rows(
      db,
      `select so.id, so.order_number, so.status, so.order_date, so.total_amount, c.name as customer_name
         from sales_orders so join customers c on c.id = so.customer_id
        order by so.id desc limit 5`,
    );
    const lowStock = await rows(
      db,
      `select item_code, item_name, warehouse_name, qty_available, reorder_level
         from v_inventory_valuation where needs_reorder order by qty_available asc limit 5`,
    );
    return { kpis, recentOrders, lowStock };
  });
}

// ---------- Master data ----------

export function listCustomers() {
  return withTenant((db) =>
    rows(
      db,
      `select id, customer_code, name, email, phone, credit_limit, payment_terms_days, is_active, created_at
         from customers where deleted_at is null order by name`,
    ),
  );
}

export function createCustomer(input: z.infer<typeof customerCreateSchema>) {
  return withTenant((db) =>
    one(
      db,
      `insert into customers (company_id, customer_code, name, email, phone, billing_address, credit_limit, payment_terms_days)
       values (${TENANT}, $1, $2, $3, $4, $5, $6, $7)
       returning id, customer_code, name`,
      [
        input.customer_code,
        input.name,
        input.email ?? null,
        input.phone ?? null,
        input.billing_address ?? null,
        input.credit_limit,
        input.payment_terms_days,
      ],
    ),
  );
}

export function listItems() {
  return withTenant((db) =>
    rows(
      db,
      `select id, item_code, sku, name, category, unit_of_measure, cost_price, unit_price, tax_rate,
              stock_qty, reorder_level, track_inventory, is_active
         from items where deleted_at is null order by item_code`,
    ),
  );
}

export function createItem(input: z.infer<typeof itemCreateSchema>) {
  return withTenant((db) =>
    one(
      db,
      `insert into items (company_id, item_code, sku, name, description, category, unit_of_measure,
                          cost_price, unit_price, tax_rate, reorder_level, track_inventory)
       values (${TENANT}, $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
       returning id, item_code, name`,
      [
        input.item_code,
        input.sku ?? null,
        input.name,
        input.description ?? null,
        input.category,
        input.unit_of_measure,
        input.cost_price,
        input.unit_price,
        input.tax_rate,
        input.reorder_level,
        input.track_inventory,
      ],
    ),
  );
}

export function getLookups() {
  return withTenant(async (db) => ({
    customers: await rows(db, `select id, customer_code, name from customers where deleted_at is null and is_active order by name`),
    suppliers: await rows(db, `select id, supplier_code, name from suppliers where deleted_at is null and is_active order by name`),
    warehouses: await rows(db, `select id, warehouse_code, name, is_default from warehouses where is_active order by is_default desc, name`),
    items: await rows(
      db,
      `select id, item_code, name, unit_price, cost_price, tax_rate from items where deleted_at is null and is_active order by item_code`,
    ),
  }));
}

// ---------- Sales ----------

export function listSalesOrders(limit = 100) {
  return withTenant((db) =>
    rows(
      db,
      `select so.id, so.order_number, so.status, so.order_date, so.subtotal_amount, so.discount_amount,
              so.tax_amount, so.total_amount, so.currency_code, c.name as customer_name, w.name as warehouse_name,
              (select i.invoice_number from invoices i
                where i.sales_order_id = so.id and i.status <> 'cancelled' limit 1) as invoice_number
         from sales_orders so
         join customers c on c.id = so.customer_id
         left join warehouses w on w.id = so.warehouse_id
        order by so.id desc
        limit $1`,
      [limit],
    ),
  );
}

export function getSalesOrder(id: number) {
  return withTenant(async (db) => {
    const order = await one(
      db,
      `select so.*, c.name as customer_name from sales_orders so
         join customers c on c.id = so.customer_id where so.id = $1`,
      [id],
    );
    const lines = await rows(
      db,
      `select soi.id, soi.item_id, i.item_code, i.name as item_name, soi.quantity, soi.delivered_qty,
              soi.unit_price, soi.discount_amount, soi.tax_rate, soi.tax_amount, soi.net_total
         from sales_order_items soi join items i on i.id = soi.item_id
        where soi.sales_order_id = $1 order by soi.id`,
      [id],
    );
    return { ...order, lines };
  });
}

export function createSalesOrder(input: z.infer<typeof salesOrderCreateSchema>) {
  return withTenant(async (db) => {
    const order = await one<{ id: string; order_number: string }>(
      db,
      `insert into sales_orders (company_id, order_number, customer_id, warehouse_id, notes, created_by)
       values (${TENANT}, next_doc_number(${TENANT}, 'SO'), $1, $2, $3, ${ACTOR})
       returning id, order_number`,
      [input.customer_id, input.warehouse_id, input.notes ?? null],
    );
    for (const line of input.lines) {
      const inserted = await rows(
        db,
        `insert into sales_order_items (company_id, sales_order_id, item_id, quantity, unit_price, discount_amount, tax_rate)
         select i.company_id, $1, i.id, $3, coalesce($4::numeric, i.unit_price), $5, coalesce($6::numeric, i.tax_rate)
           from items i where i.id = $2 and i.deleted_at is null and i.is_active
         returning id`,
        [order.id, line.item_id, line.quantity, line.unit_price ?? null, line.discount_amount, line.tax_rate ?? null],
      );
      if (inserted.length === 0) throw new ErpError(422, `Item ${line.item_id} not found or inactive`);
    }
    return one(db, `select id, order_number, status, total_amount from sales_orders where id = $1`, [order.id]);
  });
}

export type SalesOrderAction = (typeof salesOrderActions)[number];

export function runSalesOrderAction(id: number, action: SalesOrderAction, reason?: string) {
  return withTenant((db) => {
    switch (action) {
      case "confirm":
        return one(db, `select id, order_number, status from confirm_sales_order($1::bigint, ${ACTOR})`, [id]);
      case "deliver":
        return one(db, `select id, order_number, status from deliver_sales_order($1::bigint, ${ACTOR})`, [id]);
      case "invoice":
        return one(
          db,
          `select id, invoice_number, status, total_amount, due_date from create_invoice_from_order($1::bigint, ${ACTOR})`,
          [id],
        );
      case "cancel":
        return one(
          db,
          `select id, order_number, status from cancel_sales_order($1::bigint, $2::text, ${ACTOR})`,
          [id, reason ?? null],
        );
    }
  });
}

// ---------- Billing ----------

export function listInvoices(limit = 100) {
  return withTenant((db) =>
    rows(
      db,
      `select inv.id, inv.invoice_number, inv.status, inv.issue_date, inv.due_date, inv.total_amount,
              inv.paid_amount, inv.balance_due, inv.currency_code, c.name as customer_name, so.order_number
         from invoices inv
         join customers c on c.id = inv.customer_id
         left join sales_orders so on so.id = inv.sales_order_id
        order by inv.id desc
        limit $1`,
      [limit],
    ),
  );
}

export function recordPayment(invoiceId: number, input: z.infer<typeof paymentCreateSchema>) {
  return withTenant((db) =>
    one(
      db,
      `select id, payment_number, amount, payment_method, status
         from record_invoice_payment($1::bigint, $2::numeric, $3::text, $4::text, ${ACTOR})`,
      [invoiceId, input.amount, input.payment_method, input.reference_no ?? null],
    ),
  );
}

export function listPayments(limit = 100) {
  return withTenant((db) =>
    rows(
      db,
      `select p.id, p.payment_number, p.payment_type, p.amount, p.payment_method, p.reference_no,
              p.payment_date, p.status, inv.invoice_number, c.name as customer_name
         from payments p
         left join invoices inv on inv.id = p.invoice_id
         left join customers c on c.id = p.customer_id
        order by p.id desc
        limit $1`,
      [limit],
    ),
  );
}

export function voidPayment(paymentId: number, reason: string) {
  return withTenant((db) =>
    one(db, `select id, payment_number, status from void_payment($1::bigint, $2::text, ${ACTOR})`, [paymentId, reason]),
  );
}

// ---------- Purchasing ----------

export function listPurchaseOrders(limit = 100) {
  return withTenant((db) =>
    rows(
      db,
      `select po.id, po.po_number, po.status, po.order_date, po.expected_date, po.subtotal_amount,
              po.tax_amount, po.total_amount, s.name as supplier_name, w.name as warehouse_name
         from purchase_orders po
         join suppliers s on s.id = po.supplier_id
         join warehouses w on w.id = po.warehouse_id
        order by po.id desc
        limit $1`,
      [limit],
    ),
  );
}

export function createPurchaseOrder(input: z.infer<typeof purchaseOrderCreateSchema>) {
  return withTenant(async (db) => {
    const po = await one<{ id: string }>(
      db,
      `insert into purchase_orders (company_id, po_number, supplier_id, warehouse_id, expected_date, notes, created_by)
       values (${TENANT}, next_doc_number(${TENANT}, 'PO'), $1, $2, $3::date, $4, ${ACTOR})
       returning id`,
      [input.supplier_id, input.warehouse_id, input.expected_date ?? null, input.notes ?? null],
    );
    for (const line of input.lines) {
      const inserted = await rows(
        db,
        `insert into purchase_order_items (company_id, purchase_order_id, item_id, quantity, unit_cost, tax_rate)
         select i.company_id, $1, i.id, $3, coalesce($4::numeric, i.cost_price), coalesce($5::numeric, i.tax_rate)
           from items i where i.id = $2 and i.deleted_at is null and i.is_active
         returning id`,
        [po.id, line.item_id, line.quantity, line.unit_cost ?? null, line.tax_rate ?? null],
      );
      if (inserted.length === 0) throw new ErpError(422, `Item ${line.item_id} not found or inactive`);
    }
    return one(db, `select id, po_number, status, total_amount from purchase_orders where id = $1`, [po.id]);
  });
}

export type PurchaseOrderAction = (typeof purchaseOrderActions)[number];

export function runPurchaseOrderAction(id: number, action: PurchaseOrderAction) {
  const fn = action === "submit" ? "submit_purchase_order" : "receive_purchase_order";
  return withTenant((db) =>
    one(db, `select id, po_number, status, total_amount from ${fn}($1::bigint, ${ACTOR})`, [id]),
  );
}

// ---------- Inventory, reports & audit ----------

export function getInventory() {
  return withTenant((db) => rows(db, `select * from v_inventory_valuation order by item_code, warehouse_code`));
}

export type ReportName = (typeof reportNames)[number];

export function getReport(report: ReportName) {
  const sql: Record<ReportName, string> = {
    "trial-balance": `select account_code, account_name, account_type, total_debit, total_credit, net_balance
                        from v_trial_balance order by account_code`,
    "ar-aging": `select invoice_number, customer_name, issue_date, due_date, total_amount, paid_amount,
                        balance_due, days_overdue, aging_bucket
                   from v_accounts_receivable_aging order by days_overdue desc, invoice_number`,
    "sales-summary": `select month_start, invoice_count, gross_sales, total_discounts, total_tax,
                             total_invoiced, total_collected, total_outstanding
                        from v_sales_summary_monthly order by month_start desc`,
  };
  return withTenant((db) => rows(db, sql[report]));
}

export function listAuditLogs(limit = 100) {
  return withTenant((db) =>
    rows(
      db,
      `select id, table_name, record_id, action, actor_role, actor_user_id, changed_fields, occurred_at
         from audit_logs order by id desc limit $1`,
      [limit],
    ),
  );
}
