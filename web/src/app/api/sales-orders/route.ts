import { createSalesOrder, listSalesOrders } from "@/lib/erp";
import { parseLimit, readJson, respond } from "@/lib/api";
import { parseInput, salesOrderCreateSchema } from "@/lib/validation";

export async function GET(request: Request) {
  return respond(() => listSalesOrders(parseLimit(request)));
}

export async function POST(request: Request) {
  return respond(async () => createSalesOrder(parseInput(salesOrderCreateSchema, await readJson(request))), 201);
}
