import { getSalesOrder } from "@/lib/erp";
import { parseId, respond } from "@/lib/api";

export async function GET(_request: Request, { params }: { params: Promise<{ id: string }> }) {
  return respond(async () => getSalesOrder(parseId((await params).id)));
}
