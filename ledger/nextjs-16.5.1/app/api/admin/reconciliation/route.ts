import { handle, json, requireAdmin } from "@/lib/http";
import { lastReconciliation, reconcile } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const GET = handle(async (req) => { requireAdmin(req); return json(lastReconciliation()); });
export const POST = handle(async (req) => { requireAdmin(req); return json(reconcile()); });
