"use client";
import Link from "next/link";
import { useCallback, useEffect, useState, type FormEvent, type ReactNode } from "react";
import { call, explain, type User } from "@/lib/client";

/** Page frame: loads the session, shows who is logged in. `me` is undefined while loading, null when logged out. */
export function useSession() {
  const [me, setMe] = useState<User | null | undefined>(undefined);
  const refresh = useCallback(async () => {
    const r = await call<{ user?: User }>("GET", "/api/me");
    setMe(r.status === 200 && r.json.user ? r.json.user : null);
  }, []);
  useEffect(() => { refresh(); }, [refresh]);
  const logout = useCallback(async () => { await call("POST", "/api/logout", {}); setMe(null); }, []);
  return { me, setMe, logout };
}

export function Shell({ me, logout, children }: { me: User | null | undefined; logout: () => void; children: ReactNode }) {
  return (
    <>
      <header className="top">
        <Link href="/" className="brand">Drop</Link>
        <span className="muted">tickets for limited events</span>
        <span className="spacer" />
        {me ? (
          <>
            <span>Signed in as <strong data-testid="current-user">{me.username}</strong></span>
            <button className="secondary" data-testid="logout" onClick={logout}>Log out</button>
          </>
        ) : null}
      </header>
      <main>{children}</main>
    </>
  );
}

function AuthForm({ kind, onDone }: { kind: "signup" | "login"; onDone: (u: User) => void }) {
  const [username, setUsername] = useState(""); const [password, setPassword] = useState("");
  const [error, setError] = useState(""); const [busy, setBusy] = useState(false);
  async function submit(e: FormEvent) {
    e.preventDefault();
    if (busy) return;
    setBusy(true); setError("");
    const r = await call<{ user: User }>("POST", `/api/${kind}`, { username: username.trim(), password });
    setBusy(false);
    if (r.status === 200 || r.status === 201) onDone(r.json.user); else setError(explain(r.json.error));
  }
  const title = kind === "signup" ? "Create an account" : "Log in";
  return (
    <form className="card" onSubmit={submit}>
      <h2>{title}</h2>
      <label htmlFor={`${kind}-u`}>Username</label>
      <input id={`${kind}-u`} data-testid={`${kind}-username`} value={username} onChange={(e) => setUsername(e.target.value)} autoComplete="username" autoCapitalize="none" spellCheck={false} />
      <label htmlFor={`${kind}-p`}>Password</label>
      <input id={`${kind}-p`} data-testid={`${kind}-password`} type="password" value={password} onChange={(e) => setPassword(e.target.value)} autoComplete={kind === "signup" ? "new-password" : "current-password"} />
      {kind === "signup" ? <div className="muted" style={{ fontSize: 12, marginTop: 6 }}>3–32 characters (a-z, 0-9, _); password at least 8 characters.</div> : null}
      <button type="submit" data-testid={`${kind}-submit`} disabled={busy}>{kind === "signup" ? "Sign up" : "Log in"}</button>
      {error ? <div className="error" data-testid="error" role="alert">{error}</div> : null}
    </form>
  );
}

export function AuthForms({ onDone }: { onDone: (u: User) => void }) {
  return (
    <div className="grid2" style={{ marginTop: 18 }}>
      <AuthForm kind="signup" onDone={onDone} />
      <AuthForm kind="login" onDone={onDone} />
    </div>
  );
}
