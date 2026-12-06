"use server";

import { headers } from "next/headers";
import { revalidatePath } from "next/cache";
import { isAuthorized } from "@/lib/auth";
import { toErpError } from "@/lib/errors";
import {
  createCustomer,
  createItem,
  createPurchaseOrder,
  createSalesOrder,
  recordPayment,
  runPurchaseOrderAction,
  runSalesOrderAction,
  voidPayment,
} from "@/lib/erp";
import {
  customerCreateSchema,
  formLines,
  formToObject,
  idSchema,
  itemCreateSchema,
  optionalReasonSchema,
  parseInput,
  paymentCreateSchema,
  purchaseOrderActions,
  purchaseOrderCreateSchema,
  reasonSchema,
  salesOrderActions,
  salesOrderCreateSchema,
} from "@/lib/validation";
import { z } from "zod";

export type ActionState = { ok: boolean; message: string } | null;

// Every Server Action re-checks auth (proxy coverage alone is not relied on),
// maps DB errors to safe messages, and refreshes all dashboard data on success.
async function run(fn: () => Promise<string>): Promise<ActionState> {
  try {
    if (!isAuthorized((await headers()).get("authorization"))) {
      return { ok: false, message: "Not authorized" };
    }
    const message = await fn();
    revalidatePath("/", "layout");
    return { ok: true, message };
  } catch (error) {
    return { ok: false, message: toErpError(error).message };
  }
}

export async function createCustomerAction(_prev: ActionState, formData: FormData): Promise<ActionState> {
  return run(async () => {
    const customer = await createCustomer(parseInput(customerCreateSchema, formToObject(formData)));
    return `Created customer ${String(customer.customer_code)}`;
  });
}

export async function createItemAction(_prev: ActionState, formData: FormData): Promise<ActionState> {
  return run(async () => {
    const item = await createItem(parseInput(itemCreateSchema, formToObject(formData)));
    return `Created item ${String(item.item_code)}`;
  });
}

export async function createSalesOrderAction(_prev: ActionState, formData: FormData): Promise<ActionState> {
  return run(async () => {
    const fields = formToObject(formData);
    const order = await createSalesOrder(
      parseInput(salesOrderCreateSchema, {
        ...fields,
        lines: formLines(fields, ["item_id", "quantity", "unit_price", "discount_amount"]),
      }),
    );
    return `Created draft ${String(order.order_number)} (total ${String(order.total_amount)})`;
  });
}

export async function salesOrderAction(_prev: ActionState, formData: FormData): Promise<ActionState> {
  return run(async () => {
    const fields = formToObject(formData);
    const id = parseInput(idSchema, fields.id);
    const action = parseInput(z.enum(salesOrderActions), fields.action);
    const { reason } = parseInput(optionalReasonSchema, fields);
    const result = await runSalesOrderAction(id, action, reason);
    return action === "invoice"
      ? `Issued ${String(result.invoice_number)} for ${String(result.total_amount)}`
      : `${String(result.order_number)} is now ${String(result.status)}`;
  });
}

export async function recordPaymentAction(_prev: ActionState, formData: FormData): Promise<ActionState> {
  return run(async () => {
    const fields = formToObject(formData);
    const payment = await recordPayment(parseInput(idSchema, fields.invoice_id), parseInput(paymentCreateSchema, fields));
    return `Recorded ${String(payment.payment_number)} for ${String(payment.amount)}`;
  });
}

export async function voidPaymentAction(_prev: ActionState, formData: FormData): Promise<ActionState> {
  return run(async () => {
    const fields = formToObject(formData);
    const { reason } = parseInput(reasonSchema, fields);
    const payment = await voidPayment(parseInput(idSchema, fields.payment_id), reason);
    return `${String(payment.payment_number)} voided; GL reversal posted`;
  });
}

export async function createPurchaseOrderAction(_prev: ActionState, formData: FormData): Promise<ActionState> {
  return run(async () => {
    const fields = formToObject(formData);
    const po = await createPurchaseOrder(
      parseInput(purchaseOrderCreateSchema, {
        ...fields,
        lines: formLines(fields, ["item_id", "quantity", "unit_cost"]),
      }),
    );
    return `Created draft ${String(po.po_number)} (total ${String(po.total_amount)})`;
  });
}

export async function purchaseOrderAction(_prev: ActionState, formData: FormData): Promise<ActionState> {
  return run(async () => {
    const fields = formToObject(formData);
    const action = parseInput(z.enum(purchaseOrderActions), fields.action);
    const po = await runPurchaseOrderAction(parseInput(idSchema, fields.id), action);
    return `${String(po.po_number)} is now ${String(po.status)}`;
  });
}
