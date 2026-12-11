import { NextResponse } from "next/server";
import { mutate, User } from "@/lib/db";
import { createSession, hashPassword, publicUser, validateCredentials } from "@/lib/auth";

export async function POST(req: Request) {
  const body = await req.json().catch(() => null);
  const username = body?.username, password = body?.password;
  const err = validateCredentials(username, password);
  if (err) return NextResponse.json({ error: err }, { status: 400 });
  const passwordHash = hashPassword(password);
  const user = mutate((d): User | null => {
    const lower = (username as string).toLowerCase();
    if (d.users.some((u) => u.username.toLowerCase() === lower)) return null;
    const u: User = { id: d.nextUserId++, username, passwordHash, createdAt: Date.now(), best: null, bestAt: null };
    d.users.push(u);
    return u;
  });
  if (!user) return NextResponse.json({ error: "That username is already taken." }, { status: 409 });
  await createSession(user.id);
  return NextResponse.json({ user: publicUser(user) }, { status: 201 });
}
