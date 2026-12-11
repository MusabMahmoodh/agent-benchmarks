import { NextResponse } from "next/server";
import { readDb } from "@/lib/db";
import { createSession, dummyVerify, publicUser, verifyPassword } from "@/lib/auth";

const refused = () => NextResponse.json({ error: "Wrong username or password." }, { status: 401 });

export async function POST(req: Request) {
  const body = await req.json().catch(() => null);
  const username = body?.username, password = body?.password;
  if (typeof username !== "string" || typeof password !== "string" || password.length > 200) return refused();
  const user = readDb().users.find((u) => u.username.toLowerCase() === username.toLowerCase());
  if (!user) {
    dummyVerify(password);
    return refused();
  }
  if (!verifyPassword(password, user.passwordHash)) return refused();
  await createSession(user.id);
  return NextResponse.json({ user: publicUser(user) });
}
