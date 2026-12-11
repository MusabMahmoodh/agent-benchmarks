import { NextResponse } from "next/server";
import { leaderboard } from "@/lib/db";

export const dynamic = "force-dynamic";
export async function GET() {
  return NextResponse.json({ rows: leaderboard() }, { headers: { "cache-control": "no-store" } });
}
