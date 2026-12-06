import "server-only";
import { Pool, types, type PoolClient } from "pg";
import { getEnv } from "./env";

// Return Postgres DATE (OID 1082) as the raw 'YYYY-MM-DD' string. The default
// parser builds a local-midnight JS Date, which shifts the day in UTC output.
types.setTypeParser(1082, (value) => value);

// One pool per server instance. Connect as the least-privilege `erp_backend`
// login role (never `neondb_owner`) so Postgres RLS and column grants apply.
const globalForPool = globalThis as unknown as { erpPool?: Pool };

function getPool(): Pool {
  if (!globalForPool.erpPool) {
    globalForPool.erpPool = new Pool({
      connectionString: getEnv().DATABASE_URL,
      max: 5,
      idleTimeoutMillis: 10_000,
      connectionTimeoutMillis: 10_000,
    });
  }
  return globalForPool.erpPool;
}

export type Db = PoolClient;

/**
 * Runs `fn` inside a single transaction with the tenant context set via
 * `SET LOCAL`-equivalent `set_config(..., true)`. Every RLS policy and every
 * SECURITY DEFINER workflow (`assert_tenant_access`) reads these settings.
 */
export async function withTenant<T>(fn: (db: Db) => Promise<T>): Promise<T> {
  const { ERP_COMPANY_ID, ERP_USER_ID } = getEnv();
  const client = await getPool().connect();
  try {
    await client.query("begin");
    await client.query(
      "select set_config('app.company_id', $1, true), set_config('app.user_id', $2, true)",
      [String(ERP_COMPANY_ID), String(ERP_USER_ID)],
    );
    const result = await fn(client);
    await client.query("commit");
    return result;
  } catch (error) {
    await client.query("rollback").catch(() => undefined);
    throw error;
  } finally {
    client.release();
  }
}

/** Connectivity check that does not need tenant context. */
export async function ping(): Promise<boolean> {
  const { rows } = await getPool().query<{ ok: number }>("select 1 as ok");
  return rows[0]?.ok === 1;
}
