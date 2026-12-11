import { NextResponse } from "next/server";
import { createUser, createSession } from "@/lib/db";
import { COOKIE, cookieOpts } from "@/lib/session";
export async function POST(req: Request) {
  const body = await req.json().catch(() => null);
  const username = typeof body?.username === "string" ? body.username : "";
  const password = typeof body?.password === "string" ? body.password : "";
  const r = createUser(username, password);
  if (typeof r === "string") return NextResponse.json({ error: r }, { status: r.includes("taken") ? 409 : 400 });
  const res = NextResponse.json({ username: r.username, best: r.best });
  res.cookies.set(COOKIE, createSession(r.username), cookieOpts);
  return res;
}
