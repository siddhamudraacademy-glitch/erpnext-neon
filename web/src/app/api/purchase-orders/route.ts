import { createPurchaseOrder, listPurchaseOrders } from "@/lib/erp";
import { parseLimit, readJson, respond } from "@/lib/api";
import { parseInput, purchaseOrderCreateSchema } from "@/lib/validation";

export async function GET(request: Request) {
  return respond(() => listPurchaseOrders(parseLimit(request)));
}

export async function POST(request: Request) {
  return respond(async () => createPurchaseOrder(parseInput(purchaseOrderCreateSchema, await readJson(request))), 201);
}
