import { Suspense } from "react";
import { connection } from "next/server";
import { listCustomers } from "@/lib/erp";
import { createCustomerAction } from "@/app/actions";
import { ActionForm } from "@/components/action-form";
import { Card, Field, PageHeader, Skeleton, Table, Td, inputClass, money } from "@/components/ui";

export default function CustomersPage() {
  return (
    <>
      <PageHeader title="Customers" description="Tenant-scoped customer master. Records from other companies are invisible via RLS." />
      <Card title="New customer">
        <ActionForm action={createCustomerAction} submitLabel="Create customer" className="space-y-4">
          <div className="grid gap-4 sm:grid-cols-3">
            <Field label="Customer code"><input name="customer_code" required maxLength={40} placeholder="CUST-003" className={inputClass} /></Field>
            <Field label="Name"><input name="name" required maxLength={200} className={inputClass} /></Field>
            <Field label="Email"><input name="email" type="email" maxLength={200} className={inputClass} /></Field>
            <Field label="Phone"><input name="phone" maxLength={40} className={inputClass} /></Field>
            <Field label="Credit limit"><input name="credit_limit" type="number" min="0" step="0.01" defaultValue="0" className={inputClass} /></Field>
            <Field label="Payment terms (days)"><input name="payment_terms_days" type="number" min="0" max="365" defaultValue="30" className={inputClass} /></Field>
          </div>
          <Field label="Billing address"><input name="billing_address" maxLength={500} className={inputClass} /></Field>
        </ActionForm>
      </Card>
      <Suspense fallback={<Skeleton rows={5} />}>
        <CustomerList />
      </Suspense>
    </>
  );
}

async function CustomerList() {
  await connection();
  const customers = await listCustomers();
  return (
    <Card title={`Customers (${customers.length})`}>
      <Table headers={["Code", "Name", "Email", "Phone", "Credit limit", "Terms", "Active"]} empty={customers.length === 0}>
        {customers.map((c) => (
          <tr key={String(c.id)}>
            <Td className="font-medium">{String(c.customer_code)}</Td>
            <Td>{String(c.name)}</Td>
            <Td>{c.email ? String(c.email) : "—"}</Td>
            <Td>{c.phone ? String(c.phone) : "—"}</Td>
            <Td>{money(c.credit_limit)}</Td>
            <Td>{String(c.payment_terms_days)} days</Td>
            <Td>{c.is_active ? "Yes" : "No"}</Td>
          </tr>
        ))}
      </Table>
    </Card>
  );
}
