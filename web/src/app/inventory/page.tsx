import { Suspense } from "react";
import { connection } from "next/server";
import { getInventory } from "@/lib/erp";
import { Card, PageHeader, Skeleton, Table, Td, money, qty } from "@/components/ui";

export default function InventoryPage() {
  return (
    <>
      <PageHeader
        title="Inventory"
        description="Per-warehouse stock derived from the append-only stock ledger. Stock cannot be edited directly — only via receipts and deliveries."
      />
      <Suspense fallback={<Skeleton rows={8} />}>
        <Inventory />
      </Suspense>
    </>
  );
}

async function Inventory() {
  await connection();
  const rows = await getInventory();
  const total = rows.reduce((sum, r) => sum + Number(r.stock_value), 0);

  return (
    <Card title={`Stock valuation · ${money(total)}`}>
      <Table headers={["Item", "Category", "Warehouse", "On hand", "Reserved", "Available", "Reorder at", "Unit cost", "Value"]} empty={rows.length === 0}>
        {rows.map((r) => (
          <tr key={`${String(r.item_id)}-${String(r.warehouse_code)}`}>
            <Td className="font-medium">{String(r.item_code)} · {String(r.item_name)}</Td>
            <Td>{String(r.category)}</Td>
            <Td>{String(r.warehouse_name)}</Td>
            <Td>{qty(r.qty_on_hand)} {String(r.unit_of_measure)}</Td>
            <Td>{qty(r.qty_reserved)}</Td>
            <Td className={r.needs_reorder ? "font-medium text-amber-700" : ""}>{qty(r.qty_available)}</Td>
            <Td>{qty(r.reorder_level)}</Td>
            <Td>{money(r.cost_price)}</Td>
            <Td className="text-right">{money(r.stock_value)}</Td>
          </tr>
        ))}
      </Table>
    </Card>
  );
}
