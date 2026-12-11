import { NextResponse } from "next/server";
import { checkUser, createSession, sessionUser } from "@/lib/db";
import { readJson, setSessionCookie, isSecure } from "@/lib/session";
export const dynamic = "force-dynamic";
export async function POST(req: Request) {
  const b = await readJson(req);
  const username = b?.username, password = b?.password;
  const name = typeof username === "string" && typeof password === "string" ? checkUser(username, password) : null;
  if (!name) return NextResponse.json({ error: "Wrong username or password." }, { status: 401 });
  const token = createSession(name);
  const res = NextResponse.json(sessionUser(token));
  setSessionCookie(res, token, isSecure(req));
  return res;
}
