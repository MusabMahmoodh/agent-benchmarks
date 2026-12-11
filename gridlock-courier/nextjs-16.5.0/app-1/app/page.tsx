import { cookies } from "next/headers";
import { leaderboard, sessionUser } from "@/lib/db";
import { COOKIE } from "@/lib/session";
import App from "@/components/App";

export const dynamic = "force-dynamic";

export default async function Page() {
  const jar = await cookies();
  const user = sessionUser(jar.get(COOKIE)?.value);
  return <App initialUser={user} initialBoard={leaderboard()} />;
}
