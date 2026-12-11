import { NextResponse } from "next/server";
import { cookies } from "next/headers";
import { recordScore, sessionUser, MAX_SCORE } from "@/lib/db";
import { COOKIE, readJson } from "@/lib/session";
export const dynamic = "force-dynamic";
export async function POST(req: Request) {
  const jar = await cookies();
  const token = jar.get(COOKIE)?.value;
  if (!sessionUser(token)) return NextResponse.json({ error: "Sign in to save scores." }, { status: 401 });
  const b = await readJson(req);
  const score = b?.score;
  if (typeof score !== "number" || !Number.isInteger(score))
    return NextResponse.json({ error: "Score must be a whole number." }, { status: 400 });
  if (score < 0) return NextResponse.json({ error: "Score cannot be negative." }, { status: 400 });
  if (score > MAX_SCORE) return NextResponse.json({ error: `Score cannot exceed ${MAX_SCORE}.` }, { status: 400 });
  const r = recordScore(token, score);
  if (!r) return NextResponse.json({ error: "Sign in to save scores." }, { status: 401 });
  return NextResponse.json({ ok: true, best: r.best });
}
