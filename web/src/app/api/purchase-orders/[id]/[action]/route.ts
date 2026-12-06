import { runPurchaseOrderAction } from "@/lib/erp";
import { parseEnum, parseId, respond } from "@/lib/api";
import { purchaseOrderActions } from "@/lib/validation";

// POST /api/purchase-orders/:id/submit | receive
export async function POST(_request: Request, { params }: { params: Promise<{ id: string; action: string }> }) {
  return respond(async () => {
    const { id, action } = await params;
    return runPurchaseOrderAction(parseId(id), parseEnum(purchaseOrderActions, action, "purchase order action"));
  });
}
