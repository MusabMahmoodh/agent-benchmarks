import { cookies } from "next/headers";
import { leaderboard, readDb } from "@/lib/db";
import { SESSION_COOKIE, publicUser, userForToken } from "@/lib/auth";
import App from "@/components/App";

export const dynamic = "force-dynamic";

export default async function Page() {
  const jar = await cookies();
  const d = readDb();
  const u = userForToken(d, jar.get(SESSION_COOKIE)?.value);
  return <App initialUser={u ? publicUser(u) : null} initialBoard={leaderboard(d)} />;
}
