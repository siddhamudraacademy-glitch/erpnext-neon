import { Suspense } from "react";
import { connection } from "next/server";
import { getReport } from "@/lib/erp";
import { Card, PageHeader, Skeleton, Status, Table, Td, date, money } from "@/components/ui";

export default function ReportsPage() {
  return (
    <>
      <PageHeader title="Reports" description="Trial balance, receivables aging and monthly sales from security_invoker views (RLS applies)." />
      <Suspense fallback={<Skeleton rows={12} />}>
        <Reports />
      </Suspense>
    </>
  );
}

async function Reports() {
  await connection();
  const [trialBalance, aging, sales] = await Promise.all([
    getReport("trial-balance"),
    getReport("ar-aging"),
    getReport("sales-summary"),
  ]);
  const totalDr = trialBalance.reduce((s, r) => s + Number(r.total_debit), 0);
  const totalCr = trialBalance.reduce((s, r) => s + Number(r.total_credit), 0);
  const balanced = Math.abs(totalDr - totalCr) < 0.005;

  return (
    <>
      <Card title={`Trial balance · ${balanced ? "balanced" : "UNBALANCED"}`}>
        <Table headers={["Account", "Name", "Type", "Debit", "Credit", "Net"]} empty={trialBalance.length === 0}>
          {trialBalance.map((r) => (
            <tr key={String(r.account_code)}>
              <Td className="font-mono">{String(r.account_code)}</Td>
              <Td>{String(r.account_name)}</Td>
              <Td>{String(r.account_type)}</Td>
              <Td className="text-right">{money(r.total_debit)}</Td>
              <Td className="text-right">{money(r.total_credit)}</Td>
              <Td className="text-right font-medium">{money(r.net_balance)}</Td>
            </tr>
          ))}
          <tr className="bg-slate-50 font-semibold">
            <Td>Total</Td>
            <Td>{""}</Td>
            <Td>{""}</Td>
            <Td className="text-right">{money(totalDr)}</Td>
            <Td className="text-right">{money(totalCr)}</Td>
            <Td className={`text-right ${balanced ? "text-emerald-700" : "text-rose-700"}`}>{money(totalDr - totalCr)}</Td>
          </tr>
        </Table>
      </Card>

      <Card title={`Accounts receivable aging (${aging.length})`}>
        <Table headers={["Invoice", "Customer", "Issued", "Due", "Total", "Paid", "Balance", "Days overdue", "Bucket"]} empty={aging.length === 0}>
          {aging.map((r) => (
            <tr key={String(r.invoice_number)}>
              <Td className="font-medium">{String(r.invoice_number)}</Td>
              <Td>{String(r.customer_name)}</Td>
              <Td>{date(r.issue_date)}</Td>
              <Td>{date(r.due_date)}</Td>
              <Td className="text-right">{money(r.total_amount)}</Td>
              <Td className="text-right">{money(r.paid_amount)}</Td>
              <Td className="text-right font-medium">{money(r.balance_due)}</Td>
              <Td>{String(r.days_overdue)}</Td>
              <Td><Status value={String(r.aging_bucket) === "current" ? "issued" : "overdue"} /> {String(r.aging_bucket)}</Td>
            </tr>
          ))}
        </Table>
      </Card>

      <Card title="Monthly sales summary">
        <Table headers={["Month", "Invoices", "Gross", "Discounts", "Tax", "Invoiced", "Collected", "Outstanding"]} empty={sales.length === 0}>
          {sales.map((r) => (
            <tr key={String(r.month_start)}>
              <Td>{date(r.month_start)}</Td>
              <Td>{String(r.invoice_count)}</Td>
              <Td className="text-right">{money(r.gross_sales)}</Td>
              <Td className="text-right">{money(r.total_discounts)}</Td>
              <Td className="text-right">{money(r.total_tax)}</Td>
              <Td className="text-right">{money(r.total_invoiced)}</Td>
              <Td className="text-right">{money(r.total_collected)}</Td>
              <Td className="text-right font-medium">{money(r.total_outstanding)}</Td>
            </tr>
          ))}
        </Table>
      </Card>
    </>
  );
}
