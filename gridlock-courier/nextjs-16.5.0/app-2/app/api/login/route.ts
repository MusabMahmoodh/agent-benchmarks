import { NextResponse } from "next/server";
import { verifyUser, createSession } from "@/lib/db";
import { COOKIE, cookieOpts } from "@/lib/session";
export async function POST(req: Request) {
  const body = await req.json().catch(() => null);
  const username = typeof body?.username === "string" ? body.username : "";
  const password = typeof body?.password === "string" ? body.password : "";
  const u = verifyUser(username, password);
  if (!u) return NextResponse.json({ error: "Wrong username or password." }, { status: 401 });
  const res = NextResponse.json({ username: u.username, best: u.best });
  res.cookies.set(COOKIE, createSession(u.username), cookieOpts);
  return res;
}
