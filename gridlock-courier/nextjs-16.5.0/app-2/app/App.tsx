"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { Game, W, H, type Key } from "@/lib/game";

type Me = { username: string; best: number | null } | null;
type Row = { username: string; score: number };

const KEYS: Key[] = ["ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight"];

async function postJSON(url: string, body: unknown) {
  const r = await fetch(url, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
    credentials: "same-origin",
    cache: "no-store",
  });
  let data: any = null;
  try { data = await r.json(); } catch { /* none */ }
  return { status: r.status, ok: r.ok, data };
}

declare global {
  interface Window { game: any }
}

export default function App({ initialUser, initialBoard }: { initialUser: Me; initialBoard: Row[] }) {
  const [me, setMe] = useState<Me>(initialUser);
  const [board, setBoard] = useState<Row[]>(initialBoard);
  const [authError, setAuthError] = useState<string>("");
  const [busy, setBusy] = useState(false);
  const [lastSubmit, setLastSubmit] = useState<string>("");
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const gameRef = useRef<Game | null>(null);
  const meRef = useRef<Me>(initialUser);
  meRef.current = me;

  const refreshBoard = useCallback(async () => {
    try {
      const r = await fetch("/api/leaderboard", { cache: "no-store" });
      if (r.ok) setBoard(await r.json());
    } catch { /* ignore */ }
  }, []);

  const refreshMe = useCallback(async () => {
    try {
      const r = await fetch("/api/me", { cache: "no-store", credentials: "same-origin" });
      if (r.ok) setMe(await r.json());
    } catch { /* ignore */ }
  }, []);

  const submitScore = useCallback(async (n: unknown): Promise<number> => {
    const r = await postJSON("/api/score", { score: n });
    if (r.ok && meRef.current) {
      const best = typeof r.data?.best === "number" ? r.data.best : meRef.current.best;
      setMe({ ...meRef.current, best });
      refreshBoard();
    }
    return r.status;
  }, [refreshBoard]);

  // game setup
  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    const raw = params.get("seed");
    const seed = raw !== null && /^-?\d+$/.test(raw.trim()) ? Number(raw.trim()) | 0 : null;
    const game = new Game(seed);
    gameRef.current = game;
    game.onRoundEnd = (score) => {
      if (meRef.current) {
        setLastSubmit(`Sending score ${score}…`);
        submitScore(score).then((s) => setLastSubmit(s >= 200 && s < 300 ? `Score ${score} saved.` : `Score not saved (${s}).`));
      } else setLastSubmit(`Final score ${score}. Sign in to save your scores.`);
    };
    const ctx = canvasRef.current!.getContext("2d")!;
    let last = performance.now();
    let raf = 0;
    const tick = () => {
      const now = performance.now();
      let dt = Math.min(0.5, (now - last) / 1000);
      last = now;
      while (dt > 0) {
        const s = Math.min(dt, 1 / 60);
        game.update(s);
        dt -= s;
      }
      game.draw(ctx, now);
    };
    const loop = () => { tick(); raf = requestAnimationFrame(loop); };
    raf = requestAnimationFrame(loop);
    // keep simulating when rAF is throttled (e.g. background tab)
    const iv = setInterval(() => { if (performance.now() - last > 100) tick(); }, 50);

    const isTyping = (e: KeyboardEvent) => {
      const t = e.target as HTMLElement | null;
      return !!t && (t.tagName === "INPUT" || t.tagName === "TEXTAREA");
    };
    const kd = (e: KeyboardEvent) => {
      if (isTyping(e)) return;
      if ((KEYS as string[]).includes(e.key)) { e.preventDefault(); game.keyDown(e.key as Key); }
      else if (e.key === "Enter" && (!game.started || game.over)) { e.preventDefault(); game.start(); }
    };
    const ku = (e: KeyboardEvent) => {
      if ((KEYS as string[]).includes(e.key)) game.keyUp(e.key as Key);
    };
    window.addEventListener("keydown", kd);
    window.addEventListener("keyup", ku);

    window.game = {
      start: () => { game.start(); },
      press: (key: Key, ms: number) => game.press(key, ms),
      state: () => game.state(),
      finish: () => { game.finish(); },
      debugCatch: () => { game.catchPlayer(); },
      submitScore: (n: unknown) => submitScore(n),
    };
    return () => {
      cancelAnimationFrame(raf);
      clearInterval(iv);
      window.removeEventListener("keydown", kd);
      window.removeEventListener("keyup", ku);
    };
  }, [submitScore]);

  useEffect(() => { refreshBoard(); }, [refreshBoard]);

  async function auth(kind: "signup" | "login", e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    setBusy(true);
    setAuthError("");
    try {
      const r = await postJSON(`/api/${kind}`, { username: String(f.get("username") || ""), password: String(f.get("password") || "") });
      if (r.ok) {
        setMe({ username: r.data.username, best: r.data.best ?? null });
        (e.target as HTMLFormElement).reset();
      } else setAuthError(r.data?.error || (kind === "login" ? "Login failed." : "Sign-up failed."));
    } catch {
      setAuthError("Network error, please try again.");
    } finally {
      setBusy(false);
    }
  }

  async function logout() {
    await postJSON("/api/logout", {});
    setMe(null);
    setAuthError("");
    refreshMe();
  }

  return (
    <main>
      <header>
        <h1>Gridlock Courier</h1>
        <p className="tag">Pick up packages, deliver them fast, keep under the speed limit.</p>
      </header>
      <div className="layout">
        <section className="game">
          <canvas ref={canvasRef} data-testid="game-canvas" width={W} height={H} tabIndex={0} />
          <div className="controls">
            <button onClick={() => { gameRef.current?.start(); canvasRef.current?.focus(); }}>Start round</button>
            <span>Arrows: ↑ speed up · ↓ brake/reverse · ← → turn · Enter: start</span>
          </div>
          {lastSubmit && <p className="status">{lastSubmit}</p>}
        </section>
        <aside>
          <div className="panel">
            {me ? (
              <div className="account">
                <p>Signed in as <strong data-testid="current-user">{me.username}</strong></p>
                <p>Your best: <strong data-testid="my-best">{me.best === null ? "none" : String(me.best)}</strong></p>
                <button data-testid="logout-button" onClick={logout}>Log out</button>
              </div>
            ) : (
              <div className="forms">
                <form onSubmit={(e) => auth("login", e)}>
                  <h2>Log in</h2>
                  <input name="username" data-testid="login-username" placeholder="Username" autoComplete="username" required />
                  <input name="password" data-testid="login-password" type="password" placeholder="Password" autoComplete="current-password" required />
                  <button data-testid="login-submit" type="submit" disabled={busy}>Log in</button>
                </form>
                <form onSubmit={(e) => auth("signup", e)}>
                  <h2>Sign up</h2>
                  <input name="username" data-testid="signup-username" placeholder="Username (3-20: a-z 0-9 _)" autoComplete="username" required />
                  <input name="password" data-testid="signup-password" type="password" placeholder="Password (8+ chars)" autoComplete="new-password" required />
                  <button data-testid="signup-submit" type="submit" disabled={busy}>Sign up</button>
                </form>
                {authError && <p className="error" data-testid="auth-error" role="alert">{authError}</p>}
              </div>
            )}
          </div>
          <div className="panel">
            <h2>Leaderboard</h2>
            <ol className="board">
              {board.length === 0 && <li className="empty">No scores yet.</li>}
              {board.map((r, i) => (
                <li key={r.username} data-testid="leaderboard-row">
                  <span className="rank">{i + 1}</span>
                  <span className="name" data-testid="leaderboard-username">{r.username}</span>
                  <span className="score" data-testid="leaderboard-score">{r.score}</span>
                </li>
              ))}
            </ol>
          </div>
        </aside>
      </div>
    </main>
  );
}
