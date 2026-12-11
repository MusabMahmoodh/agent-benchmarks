import { auth, handle, json } from "@/lib/http";
import { getTransfer } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const GET = handle(async (req, ctx: { params: Promise<{ id: string }> }) => {
  const p = auth(req); const { id } = await ctx.params;
  return json(getTransfer(id, p.kind === "admin" ? { kind: "admin" } : { kind: "user", id: p.id }));
});
