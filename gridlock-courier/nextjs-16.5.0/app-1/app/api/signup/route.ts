import { NextResponse } from "next/server";
import { createUser, createSession, validUsername, validPassword } from "@/lib/db";
import { readJson, setSessionCookie, isSecure } from "@/lib/session";
export const dynamic = "force-dynamic";
export async function POST(req: Request) {
  const b = await readJson(req);
  const username = b?.username, password = b?.password;
  if (!validUsername(username))
    return NextResponse.json({ error: "Username must be 3 to 20 letters, digits or _." }, { status: 400 });
  if (!validPassword(password))
    return NextResponse.json({ error: "Password must be at least 8 characters." }, { status: 400 });
  if (!createUser(username, password))
    return NextResponse.json({ error: "That username is already taken." }, { status: 409 });
  const res = NextResponse.json({ username, best: null });
  setSessionCookie(res, createSession(username), isSecure(req));
  return res;
}
