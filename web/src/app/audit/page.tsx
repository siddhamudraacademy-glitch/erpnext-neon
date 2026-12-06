import { Suspense } from "react";
import { connection } from "next/server";
import { listAuditLogs } from "@/lib/erp";
import { Card, PageHeader, Skeleton, Table, Td, dateTime } from "@/components/ui";

export default function AuditPage() {
  return (
    <>
      <PageHeader
        title="Audit Log"
        description="Append-only change history written by database triggers. UPDATE/DELETE on this table is blocked for every role."
      />
      <Suspense fallback={<Skeleton rows={10} />}>
        <AuditLog />
      </Suspense>
    </>
  );
}

async function AuditLog() {
  await connection();
  const logs = await listAuditLogs(200);
  return (
    <Card title={`Latest ${logs.length} events`}>
      <Table headers={["When", "Table", "Record", "Action", "DB role", "App user", "Changed fields"]} empty={logs.length === 0}>
        {logs.map((l) => (
          <tr key={String(l.id)}>
            <Td>{dateTime(l.occurred_at)}</Td>
            <Td className="font-mono">{String(l.table_name)}</Td>
            <Td>{String(l.record_id)}</Td>
            <Td>{String(l.action)}</Td>
            <Td className="font-mono">{String(l.actor_role)}</Td>
            <Td>{l.actor_user_id ? String(l.actor_user_id) : "—"}</Td>
            <Td className="max-w-md truncate whitespace-normal text-xs">
              {Array.isArray(l.changed_fields) ? (l.changed_fields as string[]).join(", ") : "—"}
            </Td>
          </tr>
        ))}
      </Table>
    </Card>
  );
}
