import { leaderboard } from "@/lib/db";
import { currentUser } from "@/lib/session";
import App from "./App";
export const dynamic = "force-dynamic";
export default async function Page() {
  const u = await currentUser();
  return <App initialUser={u ? { username: u.username, best: u.best } : null} initialBoard={leaderboard()} />;
}
