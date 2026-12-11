import { body, handle, json, requireAdmin } from "@/lib/http";
import { adminCreateUsers } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const POST = handle(async (req) => { requireAdmin(req); const b = await body(req); return json(adminCreateUsers(b.users), 201); });
