import { listAuditLogs } from "@/lib/erp";
import { parseLimit, respond } from "@/lib/api";

export async function GET(request: Request) {
  return respond(() => listAuditLogs(parseLimit(request)));
}
