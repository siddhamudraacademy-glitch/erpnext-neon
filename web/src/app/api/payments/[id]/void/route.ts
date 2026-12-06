import { voidPayment } from "@/lib/erp";
import { parseId, readJson, respond } from "@/lib/api";
import { parseInput, reasonSchema } from "@/lib/validation";

// POST /api/payments/:id/void  { reason }  -> posts reversing GL entries
export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }) {
  return respond(async () => {
    const paymentId = parseId((await params).id);
    const { reason } = parseInput(reasonSchema, await readJson(request));
    return voidPayment(paymentId, reason);
  });
}
