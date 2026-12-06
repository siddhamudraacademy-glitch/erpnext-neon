import { runSalesOrderAction } from "@/lib/erp";
import { parseEnum, parseId, readJson, respond } from "@/lib/api";
import { optionalReasonSchema, parseInput, salesOrderActions } from "@/lib/validation";

// POST /api/sales-orders/:id/confirm | deliver | invoice | cancel
export async function POST(request: Request, { params }: { params: Promise<{ id: string; action: string }> }) {
  return respond(async () => {
    const { id, action } = await params;
    const parsedAction = parseEnum(salesOrderActions, action, "sales order action");
    let reason: string | undefined;
    if (parsedAction === "cancel") {
      const body = request.headers.get("content-type")?.includes("application/json") ? await readJson(request) : {};
      reason = parseInput(optionalReasonSchema, body).reason;
    }
    return runSalesOrderAction(parseId(id), parsedAction, reason);
  });
}
