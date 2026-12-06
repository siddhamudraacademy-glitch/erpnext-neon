import { Suspense } from "react";
import { connection } from "next/server";
import { getLookups, listSalesOrders } from "@/lib/erp";
import { createSalesOrderAction, salesOrderAction } from "@/app/actions";
import { ActionForm } from "@/components/action-form";
import { Card, Field, PageHeader, Skeleton, Status, Table, Td, date, inputClass, money } from "@/components/ui";

const LINE_ROWS = 3;

export default function SalesOrdersPage() {
  return (
    <>
      <PageHeader
        title="Sales Orders"
        description="Draft → Confirm (reserves stock) → Deliver (posts stock ledger) → Invoice (posts GL). All transitions run as audited database workflows."
      />
      <Suspense fallback={<Skeleton rows={10} />}>
        <SalesOrders />
      </Suspense>
    </>
  );
}

async function SalesOrders() {
  await connection();
  const [lookups, orders] = await Promise.all([getLookups(), listSalesOrders()]);

  return (
    <>
      <Card title="New sales order">
        <ActionForm action={createSalesOrderAction} submitLabel="Create draft order" className="space-y-4">
          <div className="grid gap-4 sm:grid-cols-3">
            <Field label="Customer">
              <select name="customer_id" required className={inputClass}>
                {lookups.customers.map((c) => (
                  <option key={String(c.id)} value={String(c.id)}>{String(c.customer_code)} · {String(c.name)}</option>
                ))}
              </select>
            </Field>
            <Field label="Warehouse">
              <select name="warehouse_id" required className={inputClass}>
                {lookups.warehouses.map((w) => (
                  <option key={String(w.id)} value={String(w.id)}>{String(w.name)}</option>
                ))}
              </select>
            </Field>
            <Field label="Notes">
              <input name="notes" maxLength={500} className={inputClass} />
            </Field>
          </div>
          {Array.from({ length: LINE_ROWS }, (_, i) => (
            <div key={i} className="grid gap-3 sm:grid-cols-4">
              <Field label={`Line ${i + 1} item${i === 0 ? "" : " (optional)"}`}>
                <select name={`item_id_${i}`} required={i === 0} defaultValue="" className={inputClass}>
                  <option value="">—</option>
                  {lookups.items.map((it) => (
                    <option key={String(it.id)} value={String(it.id)}>
                      {String(it.item_code)} · {String(it.name)} ({money(it.unit_price)})
                    </option>
                  ))}
                </select>
              </Field>
              <Field label="Quantity">
                <input name={`quantity_${i}`} type="number" min="0.001" step="0.001" className={inputClass} />
              </Field>
              <Field label="Unit price (default: list price)">
                <input name={`unit_price_${i}`} type="number" min="0" step="0.01" className={inputClass} />
              </Field>
              <Field label="Discount">
                <input name={`discount_amount_${i}`} type="number" min="0" step="0.01" className={inputClass} />
              </Field>
            </div>
          ))}
        </ActionForm>
      </Card>

      <Card title={`Orders (${orders.length})`}>
        <Table headers={["Order", "Customer", "Date", "Status", "Total", "Invoice", "Actions"]} empty={orders.length === 0}>
          {orders.map((o) => {
            const status = String(o.status);
            const invoiced = Boolean(o.invoice_number);
            const actions: { action: string; label: string; variant: "primary" | "secondary" | "danger"; confirm?: string }[] = [];
            if (status === "draft") actions.push({ action: "confirm", label: "Confirm", variant: "primary" });
            if (status === "confirmed") actions.push({ action: "deliver", label: "Deliver", variant: "primary" });
            if ((status === "confirmed" || status === "fulfilled") && !invoiced)
              actions.push({ action: "invoice", label: "Invoice", variant: "secondary" });
            if ((status === "draft" || status === "confirmed") && !invoiced)
              actions.push({ action: "cancel", label: "Cancel", variant: "danger", confirm: `Cancel ${String(o.order_number)}?` });

            return (
              <tr key={String(o.id)}>
                <Td className="font-medium">{String(o.order_number)}</Td>
                <Td>{String(o.customer_name)}</Td>
                <Td>{date(o.order_date)}</Td>
                <Td><Status value={o.status} /></Td>
                <Td className="text-right">{money(o.total_amount)}</Td>
                <Td>{invoiced ? String(o.invoice_number) : "—"}</Td>
                <Td>
                  <div className="flex flex-wrap gap-2">
                    {actions.map((a) => (
                      <ActionForm key={a.action} action={salesOrderAction} submitLabel={a.label} variant={a.variant} confirmMessage={a.confirm}>
                        <input type="hidden" name="id" value={String(o.id)} />
                        <input type="hidden" name="action" value={a.action} />
                      </ActionForm>
                    ))}
                  </div>
                </Td>
              </tr>
            );
          })}
        </Table>
      </Card>
    </>
  );
}
