import { body, handle, json, requireUser } from "@/lib/http";
import { createQuote } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const POST = handle(async (req) => { const u = requireUser(req); const b = await body(req); return json(createQuote(u, b), 201); });
