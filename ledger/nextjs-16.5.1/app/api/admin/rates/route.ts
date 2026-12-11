import { body, handle, json, requireAdmin, auth } from "@/lib/http";
import { getRates, setRates } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const PUT = handle(async (req) => { requireAdmin(req); const b = await body(req); return json(setRates(b)); });
export const GET = handle(async (req) => { auth(req); return json(getRates()); });
