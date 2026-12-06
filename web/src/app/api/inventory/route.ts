import { getInventory } from "@/lib/erp";
import { respond } from "@/lib/api";

export async function GET() {
  return respond(() => getInventory());
}
