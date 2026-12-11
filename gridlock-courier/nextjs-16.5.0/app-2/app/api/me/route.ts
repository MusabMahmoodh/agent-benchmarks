import { NextResponse } from "next/server";
import { currentUser } from "@/lib/session";
export const dynamic = "force-dynamic";
export async function GET() {
  const u = await currentUser();
  return NextResponse.json(u ? { username: u.username, best: u.best } : null, { headers: { "cache-control": "no-store" } });
}
