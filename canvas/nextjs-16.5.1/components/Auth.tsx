"use client";
import { useEffect, useState, type FormEvent, type ReactNode } from "react";
import Link from "next/link";
import { api, getSession, setSession, type Session } from "@/lib/client";

function Form({ kind, onDone }: { kind: "signup" | "login"; onDone: (s: Session) => void }) {
  const [username, setUsername] = useState(""), [password, setPassword] = useState(""), [error, setError] = useState(""), [busy, setBusy] = useState(false);
  const submit = async (e: FormEvent) => {
    e.preventDefault(); if (busy) return; setBusy(true); setError("");
    const r = await api("POST", "/api/" + kind, { username: username.trim(), password }, "");
    setBusy(false);
    if ((r.status === 200 || r.status === 201) && r.json?.token) onDone({ token: r.json.token, user: r.json.user });
    else setError(r.json?.error || (r.status === 0 ? "the server cannot be reached" : "failed (" + r.status + ")"));
  };
  return (
    <form className="card" onSubmit={submit}>
      <h2>{kind === "signup" ? "Sign up" : "Log in"}</h2>
      <input data-testid={kind + "-username"} placeholder="username" autoComplete="username" value={username} onChange={(e) => setUsername(e.target.value)} />
      <input data-testid={kind + "-password"} placeholder="password" type="password" autoComplete={kind === "signup" ? "new-password" : "current-password"} value={password} onChange={(e) => setPassword(e.target.value)} />
      <button data-testid={kind + "-submit"} type="submit" disabled={busy}>{kind === "signup" ? "Create account" : "Log in"}</button>
      {error && <div className="error" data-testid="error">{error}</div>}
    </form>
  );
}

/** Shows the login and signup forms until someone is logged in, then the children. */
export function AuthGate({ children, bar }: { children: (s: Session, logout: () => void) => ReactNode; bar?: boolean }) {
  const [ready, setReady] = useState(false), [session, setS] = useState<Session | null>(null);
  useEffect(() => { setS(getSession()); setReady(true); }, []);
  const logout = () => { setSession(null); setS(null); };
  const login = (s: Session) => { setSession(s); setS(s); };
  if (!ready) return <div className="center muted">Loading…</div>;
  if (!session) return (
    <div className="center">
      <h1>Canvas</h1>
      <p className="muted">A shared whiteboard. Log in or create an account.</p>
      <div className="forms"><Form kind="login" onDone={login} /><Form kind="signup" onDone={login} /></div>
    </div>
  );
  return <>{bar !== false && <UserBar session={session} logout={logout} />}{children(session, logout)}</>;
}

export function UserBar({ session, logout, children }: { session: Session; logout: () => void; children?: ReactNode }) {
  return (
    <div className="userbar">
      <Link href="/" className="brand">Canvas</Link>
      {children}
      <span className="spacer" />
      <span data-testid="current-user" className="who">{session.user.username}</span>
      <button data-testid="logout" onClick={logout}>Log out</button>
    </div>
  );
}
