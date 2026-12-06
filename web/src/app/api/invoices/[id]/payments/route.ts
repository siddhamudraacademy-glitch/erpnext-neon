import { recordPayment } from "@/lib/erp";
import { parseId, readJson, respond } from "@/lib/api";
import { parseInput, paymentCreateSchema } from "@/lib/validation";

// POST /api/invoices/:id/payments  { amount, payment_method, reference_no? }
export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }) {
  return respond(async () => {
    const invoiceId = parseId((await params).id);
    return recordPayment(invoiceId, parseInput(paymentCreateSchema, await readJson(request)));
  }, 201);
}
