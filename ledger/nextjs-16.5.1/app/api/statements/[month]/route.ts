import { handle, json, requireUser } from "@/lib/http";
import { statement } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const GET = handle(async (req, ctx: { params: Promise<{ month: string }> }) => {
  const u = requireUser(req); const { month } = await ctx.params; const url = new URL(req.url);
  return json(statement(u.id, month, url.searchParams.get("currency")));
});
