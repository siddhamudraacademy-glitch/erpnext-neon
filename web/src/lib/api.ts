import "server-only";
import { connection } from "next/server";
import { ErpError, toErpError } from "./errors";
import { idSchema, parseInput } from "./validation";

/** Wraps a route handler body: `{ data }` on success, `{ error }` with a mapped status on failure. */
export async function respond(fn: () => Promise<unknown>, successStatus = 200): Promise<Response> {
  // Outside the try: Next.js uses this promise to stop build-time prerendering,
  // so it must not be swallowed by our error mapping.
  await connection();
  try {
    const data = await fn();
    return Response.json({ data }, { status: successStatus, headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    const err = toErpError(error);
    return Response.json({ error: err.message }, { status: err.status, headers: { "Cache-Control": "no-store" } });
  }
}

export async function readJson(request: Request): Promise<unknown> {
  try {
    return await request.json();
  } catch {
    throw new ErpError(400, "Request body must be valid JSON");
  }
}

export function parseId(value: string): number {
  return parseInput(idSchema, value);
}

export function parseEnum<T extends readonly string[]>(allowed: T, value: string, label: string): T[number] {
  if (!(allowed as readonly string[]).includes(value)) {
    throw new ErpError(404, `Unknown ${label} '${value}'. Allowed: ${allowed.join(", ")}`);
  }
  return value as T[number];
}

export function parseLimit(request: Request): number {
  const raw = new URL(request.url).searchParams.get("limit");
  if (!raw) return 100;
  const n = Number(raw);
  if (!Number.isInteger(n) || n < 1 || n > 500) throw new ErpError(422, "limit must be an integer between 1 and 500");
  return n;
}
