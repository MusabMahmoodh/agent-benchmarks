import { cursorParam, handle, intParam, json, requireAdmin } from "@/lib/http";
import { allAccounts } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const GET = handle(async (req) => { requireAdmin(req); const url = new URL(req.url); return json(allAccounts(intParam(url, "limit", 100, 1000), cursorParam(url, "after"))); });
