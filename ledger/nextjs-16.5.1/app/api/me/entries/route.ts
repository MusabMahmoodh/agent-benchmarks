import { cursorParam, handle, intParam, json, requireUser } from "@/lib/http";
import { myEntries } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const GET = handle(async (req) => {
  const u = requireUser(req); const url = new URL(req.url);
  return json(myEntries(u.id, intParam(url, "limit", 50, 500), cursorParam(url, "before")));
});
