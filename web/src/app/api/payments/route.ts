import { listPayments } from "@/lib/erp";
import { parseLimit, respond } from "@/lib/api";

export async function GET(request: Request) {
  return respond(() => listPayments(parseLimit(request)));
}
