import { getReport } from "@/lib/erp";
import { parseEnum, respond } from "@/lib/api";
import { reportNames } from "@/lib/validation";

// GET /api/reports/trial-balance | ar-aging | sales-summary
export async function GET(_request: Request, { params }: { params: Promise<{ report: string }> }) {
  return respond(async () => getReport(parseEnum(reportNames, (await params).report, "report")));
}
