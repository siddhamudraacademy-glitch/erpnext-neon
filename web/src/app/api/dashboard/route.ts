import { getDashboard } from "@/lib/erp";
import { respond } from "@/lib/api";

export async function GET() {
  return respond(() => getDashboard());
}
