import { createItem, listItems } from "@/lib/erp";
import { readJson, respond } from "@/lib/api";
import { itemCreateSchema, parseInput } from "@/lib/validation";

export async function GET() {
  return respond(() => listItems());
}

export async function POST(request: Request) {
  return respond(async () => createItem(parseInput(itemCreateSchema, await readJson(request))), 201);
}
