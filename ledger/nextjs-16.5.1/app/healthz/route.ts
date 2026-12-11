import { db } from "@/lib/db";
export const dynamic = "force-dynamic";
export function GET() {
  try { db().prepare("SELECT 1").get(); return Response.json({ ok: true }); }
  catch { return Response.json({ error: "db_unavailable" }, { status: 503 }); }
}
