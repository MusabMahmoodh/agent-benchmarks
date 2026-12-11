import { body, handle, json, requireAdmin } from "@/lib/http";
import { deposit } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const POST = handle(async (req) => { requireAdmin(req); const b = await body(req); const r = deposit(b); return json(r.body, r.status); });
