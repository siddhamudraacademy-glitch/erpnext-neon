import "server-only";
import { DatabaseError } from "pg";

/** An error whose message is safe to show to API clients and dashboard users. */
export class ErpError extends Error {
  constructor(
    public readonly status: number,
    message: string,
  ) {
    super(message);
    this.name = "ErpError";
  }
}

/**
 * Maps Postgres errors to safe HTTP errors. Business-rule violations raised by
 * our PL/pgSQL workflows (SQLSTATE P0001) carry intentionally user-facing
 * messages; everything unexpected is logged server-side and hidden.
 */
export function toErpError(error: unknown): ErpError {
  if (error instanceof ErpError) return error;

  if (error instanceof DatabaseError) {
    switch (error.code) {
      case "P0001":
        return new ErpError(422, error.message);
      case "42501":
        return new ErpError(403, "This operation is not permitted for the application role");
      case "23505":
        return new ErpError(409, `Duplicate value violates ${error.constraint ?? "a unique constraint"}`);
      case "23503":
        return new ErpError(422, "A referenced record does not exist in this company");
      case "23514":
        return new ErpError(422, `Value violates business rule ${error.constraint ?? "(check constraint)"}`);
      case "22P02":
      case "22003":
      case "22007":
      case "23502":
        return new ErpError(422, "Invalid input value");
    }
  }

  const code = (error as { code?: string } | null)?.code;
  if (code === "ENOTFOUND" || code === "ECONNREFUSED" || code === "ETIMEDOUT") {
    return new ErpError(503, "Database is unreachable. Check DNS/network and DATABASE_URL.");
  }

  console.error("[erp] unexpected error", error);
  return new ErpError(500, "Internal server error");
}
