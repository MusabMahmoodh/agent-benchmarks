import { NextResponse } from "next/server";
import { cookies } from "next/headers";
import { deleteSession } from "@/lib/db";
import { COOKIE } from "@/lib/session";
export const dynamic = "force-dynamic";
export async function POST() {
  const jar = await cookies();
  deleteSession(jar.get(COOKIE)?.value);
  const res = NextResponse.json({ ok: true });
  res.cookies.set(COOKIE, "", { path: "/", maxAge: 0 });
  return res;
}
