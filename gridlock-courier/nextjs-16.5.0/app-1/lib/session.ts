import { NextResponse } from "next/server";
export const COOKIE = "gc_session";
export function setSessionCookie(res: NextResponse, token: string, secure: boolean) {
  res.cookies.set(COOKIE, token, { httpOnly: true, sameSite: "lax", path: "/", secure, maxAge: 60 * 60 * 24 * 30 });
}
export function isSecure(req: Request) {
  return (req.headers.get("x-forwarded-proto") || "").includes("https");
}
export async function readJson(req: Request): Promise<Record<string, unknown> | null> {
  try {
    const b = await req.json();
    return b && typeof b === "object" ? (b as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}
