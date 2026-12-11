import { handle, json, requireUser } from "@/lib/http";
import { me } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const GET = handle(async (req) => { const u = requireUser(req); return json(me(u.id, u.username)); });
