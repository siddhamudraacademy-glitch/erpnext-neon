import "server-only";
import { z } from "zod";

const envSchema = z.object({
  DATABASE_URL: z
    .string()
    .min(1, "DATABASE_URL is required")
    .refine((v) => !v.includes("neondb_owner"), {
      message: "DATABASE_URL must use the least-privilege erp_backend role, not neondb_owner",
    }),
  ERP_COMPANY_ID: z.coerce.number().int().positive(),
  ERP_USER_ID: z.coerce.number().int().positive(),
  DASHBOARD_USER: z.string().min(1),
  DASHBOARD_PASSWORD: z.string().min(12, "DASHBOARD_PASSWORD must be at least 12 characters"),
});

export type Env = z.infer<typeof envSchema>;

let cached: Env | undefined;

export function getEnv(): Env {
  if (!cached) {
    const parsed = envSchema.safeParse(process.env);
    if (!parsed.success) {
      const issues = parsed.error.issues.map((i) => `${i.path.join(".")}: ${i.message}`).join("; ");
      throw new Error(`Invalid environment configuration: ${issues}`);
    }
    cached = parsed.data;
  }
  return cached;
}
