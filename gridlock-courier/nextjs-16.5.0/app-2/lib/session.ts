import { cookies } from "next/headers";
import { userForSession } from "./db";
export const COOKIE = "gc_session";
export async function currentUser() {
  const c = await cookies();
  return userForSession(c.get(COOKIE)?.value);
}
export const cookieOpts = { httpOnly: true, sameSite: "lax" as const, path: "/", maxAge: 60 * 60 * 24 * 30 };
