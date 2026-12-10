"use client";
import { useCallback, useEffect, useState, type FormEvent } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { AuthGate } from "@/components/Auth";
import { api, type Session } from "@/lib/client";

function Boards({ session, logout }: { session: Session; logout: () => void }) {
  const [boards, setBoards] = useState<{ id: string; name: string }[] | null>(null);
  const [name, setName] = useState(""), [openId, setOpenId] = useState(""), [error, setError] = useState("");
  const router = useRouter();
  const refresh = useCallback(async () => {
    const r = await api("GET", "/api/boards", undefined, session.token);
    if (r.status === 401) return logout();
    if (r.status === 200) setBoards(r.json.boards); else setError(r.json?.error || "the board list could not be loaded");
  }, [session.token, logout]);
  useEffect(() => { refresh(); }, [refresh]);
  const create = async (e: FormEvent) => {
    e.preventDefault(); setError("");
    const r = await api("POST", "/api/boards", { name }, session.token);
    if (r.status === 201) { setName(""); setBoards((b) => [...(b || []), r.json]); }
    else if (r.status === 401) logout();
    else setError(r.json?.error || "the board could not be created");
  };
  const open = (e: FormEvent) => { e.preventDefault(); const id = openId.trim().replace(/^.*\/boards\//, ""); if (id) router.push("/boards/" + encodeURIComponent(id)); };
  return (
    <main className="home">
      <h1>Your boards</h1>
      <form className="row" onSubmit={create}>
        <input data-testid="new-board-name" placeholder="New board name" maxLength={100} value={name} onChange={(e) => setName(e.target.value)} />
        <button data-testid="new-board-submit" type="submit">Create board</button>
      </form>
      <form className="row" onSubmit={open}>
        <input placeholder="Open a board by its id" value={openId} onChange={(e) => setOpenId(e.target.value)} />
        <button type="submit">Open</button>
      </form>
      {error && <div className="error" data-testid="error">{error}</div>}
      <ul data-testid="board-list" className="boards">
        {(boards || []).map((b) => (
          <li key={b.id}><Link data-testid="board-item" href={"/boards/" + b.id}>{b.name}</Link> <code className="muted">{b.id}</code></li>
        ))}
      </ul>
      {boards && boards.length === 0 && <p className="muted">No boards yet. Create one above.</p>}
    </main>
  );
}

export default function Home() {
  return <AuthGate>{(s, logout) => <Boards session={s} logout={logout} />}</AuthGate>;
}
