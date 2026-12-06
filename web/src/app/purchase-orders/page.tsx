import { Suspense } from "react";
import { connection } from "next/server";
import { getLookups, listPurchaseOrders } from "@/lib/erp";
import { createPurchaseOrderAction, purchaseOrderAction } from "@/app/actions";
import { ActionForm } from "@/components/action-form";
import { Card, Field, PageHeader, Skeleton, Status, Table, Td, date, inputClass, money } from "@/components/ui";

const LINE_ROWS = 3;

export default function PurchaseOrdersPage() {
  return (
    <>
      <PageHeader
        title="Purchase Orders"
        description="Draft → Submit → Receive. Receiving appends to the immutable stock ledger and posts Inventory/AP GL entries."
      />
      <Suspense fallback={<Skeleton rows={10} />}>
        <PurchaseOrders />
      </Suspense>
    </>
  );
}

async function PurchaseOrders() {
  await connection();
  const [lookups, pos] = await Promise.all([getLookups(), listPurchaseOrders()]);

  return (
    <>
      <Card title="New purchase order">
        <ActionForm action={createPurchaseOrderAction} submitLabel="Create draft PO" className="space-y-4">
          <div className="grid gap-4 sm:grid-cols-4">
            <Field label="Supplier">
              <select name="supplier_id" required className={inputClass}>
                {lookups.suppliers.map((s) => (
                  <option key={String(s.id)} value={String(s.id)}>{String(s.supplier_code)} · {String(s.name)}</option>
                ))}
              </select>
            </Field>
            <Field label="Receiving warehouse">
              <select name="warehouse_id" required className={inputClass}>
                {lookups.warehouses.map((w) => (
                  <option key={String(w.id)} value={String(w.id)}>{String(w.name)}</option>
                ))}
              </select>
            </Field>
            <Field label="Expected date">
              <input name="expected_date" type="date" className={inputClass} />
            </Field>
            <Field label="Notes">
              <input name="notes" maxLength={500} className={inputClass} />
            </Field>
          </div>
          {Array.from({ length: LINE_ROWS }, (_, i) => (
            <div key={i} className="grid gap-3 sm:grid-cols-3">
              <Field label={`Line ${i + 1} item${i === 0 ? "" : " (optional)"}`}>
                <select name={`item_id_${i}`} required={i === 0} defaultValue="" className={inputClass}>
                  <option value="">—</option>
                  {lookups.items.map((it) => (
                    <option key={String(it.id)} value={String(it.id)}>
                      {String(it.item_code)} · {String(it.name)} (cost {money(it.cost_price)})
                    </option>
                  ))}
                </select>
              </Field>
              <Field label="Quantity">
                <input name={`quantity_${i}`} type="number" min="0.001" step="0.001" className={inputClass} />
              </Field>
              <Field label="Unit cost (default: item cost)">
                <input name={`unit_cost_${i}`} type="number" min="0" step="0.01" className={inputClass} />
              </Field>
            </div>
          ))}
        </ActionForm>
      </Card>

      <Card title={`Purchase orders (${pos.length})`}>
        <Table headers={["PO", "Supplier", "Warehouse", "Ordered", "Expected", "Status", "Total", "Actions"]} empty={pos.length === 0}>
          {pos.map((po) => {
            const status = String(po.status);
            const next = status === "draft" ? "submit" : status === "submitted" || status === "partially_received" ? "receive" : null;
            return (
              <tr key={String(po.id)}>
                <Td className="font-medium">{String(po.po_number)}</Td>
                <Td>{String(po.supplier_name)}</Td>
                <Td>{String(po.warehouse_name)}</Td>
                <Td>{date(po.order_date)}</Td>
                <Td>{date(po.expected_date)}</Td>
                <Td><Status value={po.status} /></Td>
                <Td className="text-right">{money(po.total_amount)}</Td>
                <Td>
                  {next ? (
                    <ActionForm action={purchaseOrderAction} submitLabel={next === "submit" ? "Submit" : "Receive all"}>
                      <input type="hidden" name="id" value={String(po.id)} />
                      <input type="hidden" name="action" value={next} />
                    </ActionForm>
                  ) : (
                    <span className="text-xs text-slate-400">—</span>
                  )}
                </Td>
              </tr>
            );
          })}
        </Table>
      </Card>
    </>
  );
}
