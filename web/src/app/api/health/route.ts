import { ping } from "@/lib/db";
import { respond } from "@/lib/api";

// Public liveness probe (excluded from auth in proxy.ts). Reveals nothing but up/down.
export async function GET() {
  return respond(async () => ({ status: "ok", database: (await ping()) ? "up" : "down" }));
}
