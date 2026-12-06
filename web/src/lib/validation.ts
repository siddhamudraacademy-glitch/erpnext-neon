import "server-only";
import { z } from "zod";
import { ErpError } from "./errors";

export const idSchema = z.coerce.number().int().positive();

const code = z
  .string()
  .trim()
  .min(1)
  .max(40)
  .regex(/^[A-Za-z0-9_-]+$/, "Use letters, digits, '-' or '_'");
const name = z.string().trim().min(1).max(200);
const optionalText = (max = 500) => z.string().trim().max(max).optional();
const money = z.coerce.number().min(0).max(1_000_000_000);
const quantity = z.coerce.number().gt(0).max(1_000_000_000);
const taxRate = z.coerce.number().min(0).max(100);

export const customerCreateSchema = z.object({
  customer_code: code,
  name,
  email: z.string().trim().email().max(200).optional(),
  phone: optionalText(40),
  billing_address: optionalText(),
  credit_limit: money.default(0),
  payment_terms_days: z.coerce.number().int().min(0).max(365).default(30),
});

export const itemCreateSchema = z.object({
  item_code: code,
  sku: code.optional(),
  name,
  description: optionalText(),
  category: z.string().trim().min(1).max(80).default("General"),
  unit_of_measure: z.string().trim().min(1).max(20).default("Nos"),
  cost_price: money.default(0),
  unit_price: money.default(0),
  tax_rate: taxRate.default(0),
  reorder_level: z.coerce.number().min(0).max(1_000_000_000).default(0),
  track_inventory: z
    .preprocess((v) => (v === "true" || v === "on" ? true : v === "false" ? false : v), z.boolean())
    .default(true),
});

const salesLineSchema = z.object({
  item_id: idSchema,
  quantity,
  unit_price: money.optional(),
  discount_amount: money.default(0),
  tax_rate: taxRate.optional(),
});

export const salesOrderCreateSchema = z.object({
  customer_id: idSchema,
  warehouse_id: idSchema,
  notes: optionalText(),
  lines: z.array(salesLineSchema).min(1, "Add at least one line item").max(100),
});

const purchaseLineSchema = z.object({
  item_id: idSchema,
  quantity,
  unit_cost: money.optional(),
  tax_rate: taxRate.optional(),
});

export const purchaseOrderCreateSchema = z.object({
  supplier_id: idSchema,
  warehouse_id: idSchema,
  expected_date: z
    .string()
    .regex(/^\d{4}-\d{2}-\d{2}$/, "Use YYYY-MM-DD")
    .optional(),
  notes: optionalText(),
  lines: z.array(purchaseLineSchema).min(1, "Add at least one line item").max(100),
});

export const paymentMethods = ["cash", "bank_transfer", "upi", "card", "cheque", "other"] as const;

export const paymentCreateSchema = z.object({
  amount: z.coerce.number().gt(0).max(1_000_000_000),
  payment_method: z.enum(paymentMethods),
  reference_no: optionalText(100),
});

export const reasonSchema = z.object({
  reason: z.string().trim().min(3, "Give a reason (3+ characters)").max(200),
});

export const optionalReasonSchema = z.object({ reason: optionalText(200) });

export const salesOrderActions = ["confirm", "deliver", "invoice", "cancel"] as const;
export const purchaseOrderActions = ["submit", "receive"] as const;
export const reportNames = ["trial-balance", "ar-aging", "sales-summary"] as const;

export function parseInput<S extends z.ZodType>(schema: S, input: unknown): z.infer<S> {
  const result = schema.safeParse(input);
  if (!result.success) {
    const message = result.error.issues
      .map((issue) => `${issue.path.join(".") || "input"}: ${issue.message}`)
      .join("; ");
    throw new ErpError(422, message);
  }
  return result.data;
}

/** Turns FormData into a plain object, dropping empty strings so optional fields stay undefined. */
export function formToObject(formData: FormData): Record<string, string> {
  const out: Record<string, string> = {};
  for (const [key, value] of formData.entries()) {
    if (typeof value === "string" && value.trim() !== "") out[key] = value;
  }
  return out;
}

/** Reads up to `max` line rows named `item_id_N`, `quantity_N`, ... from a form. */
export function formLines(fields: Record<string, string>, keys: string[], max = 5) {
  const lines: Record<string, string>[] = [];
  for (let i = 0; i < max; i++) {
    if (!fields[`item_id_${i}`]) continue;
    const line: Record<string, string> = {};
    for (const key of keys) {
      const value = fields[`${key}_${i}`];
      if (value !== undefined) line[key] = value;
    }
    lines.push(line);
  }
  return lines;
}
