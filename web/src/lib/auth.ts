import { createHash, timingSafeEqual } from "node:crypto";

// HTTP Basic auth check shared by proxy.ts and every Server Action.
// Fails closed when credentials are not configured. Deliberately has no
// `server-only` import because proxy.ts does not run in the react-server layer.
export function isAuthorized(authorizationHeader: string | null): boolean {
  const user = process.env.DASHBOARD_USER;
  const password = process.env.DASHBOARD_PASSWORD;
  if (!user || !password || !authorizationHeader?.startsWith("Basic ")) return false;

  const supplied = Buffer.from(authorizationHeader.slice("Basic ".length), "base64").toString("utf8");
  const expected = `${user}:${password}`;

  // Hash both sides so timingSafeEqual always compares equal-length buffers.
  const a = createHash("sha256").update(supplied).digest();
  const b = createHash("sha256").update(expected).digest();
  return timingSafeEqual(a, b);
}
