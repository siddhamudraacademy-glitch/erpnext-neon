import { Suspense } from "react";
import { connection } from "next/server";
import { listInvoices, listPayments } from "@/lib/erp";
import { recordPaymentAction, voidPaymentAction } from "@/app/actions";
import { ActionForm } from "@/components/action-form";
import { Card, PageHeader, Skeleton, Status, Table, Td, date, inputClass, money } from "@/components/ui";
import { paymentMethods } from "@/lib/validation";

export default function InvoicesPage() {
  return (
    <>
      <PageHeader
        title="Invoices & Payments"
        description="Payments post Cash/AR GL entries automatically; voiding posts a balanced reversal so AR always reconciles with the ledger."
      />
      <Suspense fallback={<Skeleton rows={10} />}>
        <Billing />
      </Suspense>
    </>
  );
}

async function Billing() {
  await connection();
  const [invoices, payments] = await Promise.all([listInvoices(), listPayments()]);

  return (
    <>
      <Card title={`Invoices (${invoices.length})`}>
        <Table headers={["Invoice", "Customer", "Order", "Issued", "Due", "Status", "Total", "Balance", "Record payment"]} empty={invoices.length === 0}>
          {invoices.map((inv) => {
            const payable = ["issued", "overdue"].includes(String(inv.status)) && Number(inv.balance_due) > 0;
            return (
              <tr key={String(inv.id)}>
                <Td className="font-medium">{String(inv.invoice_number)}</Td>
                <Td>{String(inv.customer_name)}</Td>
                <Td>{inv.order_number ? String(inv.order_number) : "—"}</Td>
                <Td>{date(inv.issue_date)}</Td>
                <Td>{date(inv.due_date)}</Td>
                <Td><Status value={inv.status} /></Td>
                <Td className="text-right">{money(inv.total_amount)}</Td>
                <Td className="text-right font-medium">{money(inv.balance_due)}</Td>
                <Td>
                  {payable ? (
                    <ActionForm action={recordPaymentAction} submitLabel="Pay" className="flex items-start gap-2">
                      <input type="hidden" name="invoice_id" value={String(inv.id)} />
                      <input name="amount" type="number" min="0.01" step="0.01" max={String(inv.balance_due)} defaultValue={String(inv.balance_due)} required className={`${inputClass} w-28`} aria-label="Amount" />
                      <select name="payment_method" defaultValue="bank_transfer" className={`${inputClass} w-32`} aria-label="Method">
                        {paymentMethods.map((m) => (
                          <option key={m} value={m}>{m.replace("_", " ")}</option>
                        ))}
                      </select>
                      <input name="reference_no" placeholder="Ref / UTR" maxLength={100} className={`${inputClass} w-28`} aria-label="Reference" />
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

      <Card title={`Payments (${payments.length})`}>
        <Table headers={["Payment", "Invoice", "Customer", "Date", "Method", "Reference", "Status", "Amount", "Void"]} empty={payments.length === 0}>
          {payments.map((p) => (
            <tr key={String(p.id)}>
              <Td className="font-medium">{String(p.payment_number)}</Td>
              <Td>{p.invoice_number ? String(p.invoice_number) : "—"}</Td>
              <Td>{p.customer_name ? String(p.customer_name) : "—"}</Td>
              <Td>{date(p.payment_date)}</Td>
              <Td>{String(p.payment_method).replace("_", " ")}</Td>
              <Td>{p.reference_no ? String(p.reference_no) : "—"}</Td>
              <Td><Status value={p.status} /></Td>
              <Td className="text-right">{money(p.amount)}</Td>
              <Td>
                {String(p.status) === "posted" ? (
                  <ActionForm
                    action={voidPaymentAction}
                    submitLabel="Void"
                    variant="danger"
                    className="flex items-start gap-2"
                    confirmMessage={`Void ${String(p.payment_number)}? A reversing GL entry will be posted.`}
                  >
                    <input type="hidden" name="payment_id" value={String(p.id)} />
                    <input name="reason" placeholder="Reason" minLength={3} maxLength={200} required className={`${inputClass} w-36`} aria-label="Reason" />
                  </ActionForm>
                ) : (
                  <span className="text-xs text-slate-400">—</span>
                )}
              </Td>
            </tr>
          ))}
        </Table>
      </Card>
    </>
  );
}
