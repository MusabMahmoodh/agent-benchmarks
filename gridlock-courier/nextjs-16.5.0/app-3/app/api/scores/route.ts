import { NextResponse } from "next/server";
import { mutate } from "@/lib/db";
import { sessionToken, userForToken } from "@/lib/auth";

const MAX_SCORE = 4500;

type Result = { status: number; error?: string; best?: number | null };

export async function POST(req: Request) {
  const token = await sessionToken();
  const body = await req.json().catch(() => undefined);
  const result = mutate((d): Result => {
    const user = userForToken(d, token);
    if (!user) return { status: 401, error: "Sign in to save scores." };
    const score = body && typeof body === "object" ? (body as { score?: unknown }).score : undefined;
    if (typeof score !== "number" || !Number.isInteger(score))
      return { status: 400, error: "Score must be a whole number." };
    if (score < 0) return { status: 400, error: "Score cannot be negative." };
    if (score > MAX_SCORE) return { status: 400, error: `Score cannot be above ${MAX_SCORE}.` };
    if (user.best === null || score > user.best) {
      user.best = score;
      user.bestAt = Date.now();
    }
    return { status: 200, best: user.best };
  });
  if (result.status !== 200) return NextResponse.json({ error: result.error }, { status: result.status });
  return NextResponse.json({ ok: true, best: result.best });
}
