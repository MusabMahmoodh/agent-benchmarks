import { NextResponse } from "next/server";
import { recordScore } from "@/lib/db";
import { currentUser } from "@/lib/session";
const MAX_SCORE = 4500;
export async function POST(req: Request) {
  const u = await currentUser();
  if (!u) return NextResponse.json({ error: "Sign in to save scores." }, { status: 401 });
  const body = await req.json().catch(() => null);
  const score = body?.score;
  if (typeof score !== "number" || !Number.isInteger(score) || score < 0 || score > MAX_SCORE)
    return NextResponse.json({ error: "Invalid score." }, { status: 400 });
  recordScore(u, score);
  return NextResponse.json({ best: u.best });
}
