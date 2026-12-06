import { createCustomer, listCustomers } from "@/lib/erp";
import { readJson, respond } from "@/lib/api";
import { customerCreateSchema, parseInput } from "@/lib/validation";

export async function GET() {
  return respond(() => listCustomers());
}

export async function POST(request: Request) {
  return respond(async () => createCustomer(parseInput(customerCreateSchema, await readJson(request))), 201);
}
