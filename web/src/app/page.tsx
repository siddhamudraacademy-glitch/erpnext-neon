import { Suspense } from "react";
import Link from "next/link";
import { connection } from "next/server";
import { getDashboard } from "@/lib/erp";
import { Card, Kpi, PageHeader, Skeleton, Status, Table, Td, date, money, qty } from "@/components/ui";

export default function OverviewPage() {
  return (
    <>
      <PageHeader title="Overview" description="Live KPIs computed from RLS-scoped reporting views." />
      <Suspense fallback={<Skeleton rows={8} />}>
        <Overview />
      </Suspense>
    </>
  );
}

async function Overview() {
  await connection();
  const { kpis, recentOrders, lowStock } = await getDashboard();
  const balanced = String(kpis.gl_total_debit) === String(kpis.gl_total_credit);

  return (
    <>
      <div className="mb-6 grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <Kpi label="Total invoiced" value={money(kpis.total_invoiced)} hint={`Collected ${money(kpis.total_collected)}`} />
        <Kpi
          label="AR outstanding"
          value={money(kpis.ar_outstanding)}
          hint={`${String(kpis.overdue_invoices)} overdue invoice(s)`}
          tone={Number(kpis.overdue_invoices) > 0 ? "warn" : "default"}
        />
        <Kpi
          label="Inventory value"
          value={money(kpis.stock_value)}
          hint={`${String(kpis.reorder_items)} item(s) at reorder level`}
          tone={Number(kpis.reorder_items) > 0 ? "warn" : "default"}
        />
        <Kpi
          label="General ledger"
          value={balanced ? "Balanced" : "UNBALANCED"}
          hint={`Dr ${money(kpis.gl_total_debit)} · Cr ${money(kpis.gl_total_credit)}`}
          tone={balanced ? "good" : "warn"}
        />
      </div>

      <div className="grid gap-6 lg:grid-cols-2">
        <Card
          title={`Recent sales orders · ${String(kpis.open_sales_orders)} open`}
          actions={<Link href="/sales-orders" className="text-xs text-indigo-600 hover:underline">View all</Link>}
        >
          <Table headers={["Order", "Customer", "Date", "Status", "Total"]} empty={recentOrders.length === 0}>
            {recentOrders.map((o) => (
              <tr key={String(o.id)}>
                <Td className="font-medium">{String(o.order_number)}</Td>
                <Td>{String(o.customer_name)}</Td>
                <Td>{date(o.order_date)}</Td>
                <Td><Status value={o.status} /></Td>
                <Td className="text-right">{money(o.total_amount)}</Td>
              </tr>
            ))}
          </Table>
        </Card>

        <Card
          title={`Reorder alerts · ${String(kpis.open_purchase_orders)} open PO(s)`}
          actions={<Link href="/purchase-orders" className="text-xs text-indigo-600 hover:underline">Create PO</Link>}
        >
          <Table headers={["Item", "Warehouse", "Available", "Reorder at"]} empty={lowStock.length === 0}>
            {lowStock.map((s) => (
              <tr key={`${String(s.item_code)}-${String(s.warehouse_name)}`}>
                <Td className="font-medium">{String(s.item_code)} · {String(s.item_name)}</Td>
                <Td>{String(s.warehouse_name)}</Td>
                <Td className="text-amber-700">{qty(s.qty_available)}</Td>
                <Td>{qty(s.reorder_level)}</Td>
              </tr>
            ))}
          </Table>
        </Card>
      </div>
    </>
  );
}
