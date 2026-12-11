import { body, handle, json, requireAdmin } from "@/lib/http";
import { reverse } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const POST = handle(async (req, ctx: { params: Promise<{ id: string }> }) => {
  requireAdmin(req); const { id } = await ctx.params; const b = await body(req); const r = reverse(id, b); return json(r.body, r.status);
});
