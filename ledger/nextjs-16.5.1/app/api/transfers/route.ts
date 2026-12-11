import { body, handle, json, requireUser } from "@/lib/http";
import { transfer } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const POST = handle(async (req) => { const u = requireUser(req); const b = await body(req); const r = transfer(u, b); return json(r.body, r.status); });
