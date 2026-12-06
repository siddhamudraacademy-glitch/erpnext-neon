import { Suspense } from "react";
import { connection } from "next/server";
import { listItems } from "@/lib/erp";
import { createItemAction } from "@/app/actions";
import { ActionForm } from "@/components/action-form";
import { Card, Field, PageHeader, Skeleton, Table, Td, inputClass, money, qty } from "@/components/ui";

export default function ItemsPage() {
  return (
    <>
      <PageHeader title="Items" description="Product & service catalog. Stock quantity is read-only here and maintained by the stock ledger." />
      <Card title="New item">
        <ActionForm action={createItemAction} submitLabel="Create item" className="space-y-4">
          <div className="grid gap-4 sm:grid-cols-4">
            <Field label="Item code"><input name="item_code" required maxLength={40} placeholder="ITEM-004" className={inputClass} /></Field>
            <Field label="SKU"><input name="sku" maxLength={40} className={inputClass} /></Field>
            <Field label="Name"><input name="name" required maxLength={200} className={inputClass} /></Field>
            <Field label="Category"><input name="category" maxLength={80} defaultValue="General" className={inputClass} /></Field>
            <Field label="Unit of measure"><input name="unit_of_measure" maxLength={20} defaultValue="Nos" className={inputClass} /></Field>
            <Field label="Cost price"><input name="cost_price" type="number" min="0" step="0.01" defaultValue="0" className={inputClass} /></Field>
            <Field label="Selling price"><input name="unit_price" type="number" min="0" step="0.01" defaultValue="0" className={inputClass} /></Field>
            <Field label="Tax rate %"><input name="tax_rate" type="number" min="0" max="100" step="0.01" defaultValue="18" className={inputClass} /></Field>
            <Field label="Reorder level"><input name="reorder_level" type="number" min="0" step="0.001" defaultValue="0" className={inputClass} /></Field>
            <Field label="Track inventory">
              <select name="track_inventory" defaultValue="true" className={inputClass}>
                <option value="true">Yes (stock item)</option>
                <option value="false">No (service)</option>
              </select>
            </Field>
          </div>
          <Field label="Description"><input name="description" maxLength={500} className={inputClass} /></Field>
        </ActionForm>
      </Card>
      <Suspense fallback={<Skeleton rows={5} />}>
        <ItemList />
      </Suspense>
    </>
  );
}

async function ItemList() {
  await connection();
  const items = await listItems();
  return (
    <Card title={`Items (${items.length})`}>
      <Table headers={["Code", "Name", "Category", "UoM", "Cost", "Price", "Tax", "In stock", "Reorder at"]} empty={items.length === 0}>
        {items.map((it) => (
          <tr key={String(it.id)}>
            <Td className="font-medium">{String(it.item_code)}</Td>
            <Td>{String(it.name)}</Td>
            <Td>{String(it.category)}</Td>
            <Td>{String(it.unit_of_measure)}</Td>
            <Td>{money(it.cost_price)}</Td>
            <Td>{money(it.unit_price)}</Td>
            <Td>{String(it.tax_rate)}%</Td>
            <Td>{it.track_inventory ? qty(it.stock_qty) : "service"}</Td>
            <Td>{it.track_inventory ? qty(it.reorder_level) : "—"}</Td>
          </tr>
        ))}
      </Table>
    </Card>
  );
}
