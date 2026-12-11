import { NextResponse } from "next/server";
import { cookies } from "next/headers";
import { sessionUser } from "@/lib/db";
import { COOKIE } from "@/lib/session";
export const dynamic = "force-dynamic";
export async function GET() {
  const jar = await cookies();
  const u = sessionUser(jar.get(COOKIE)?.value);
  return NextResponse.json({ user: u }, { headers: { "cache-control": "no-store" } });
}
