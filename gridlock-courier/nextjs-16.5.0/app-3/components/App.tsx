"use client";

import { FormEvent, useCallback, useEffect, useRef, useState } from "react";
import { Game, H, W, WORLD_W, WORLD_H, toKey } from "./engine";

const MINI_W = 256;
const MINI_H = Math.round((MINI_W * WORLD_H) / WORLD_W);

export interface PublicUser { username: string; best: number | null }
export interface BoardRow { username: string; score: number }


declare global {
  interface Window {
    game?: {
      start(): void;
      press(key: string | string[], ms: number): Promise<void>;
      state(): ReturnType<Game["state"]>;
      finish(): void;
      debugCatch(): void;
      submitScore(n: unknown): Promise<number>;
      terrain(x: number, y: number): string;
      minimap(): { kind: string; x: number; y: number }[];
      debugTeleport(x: number, y: number, heading: number): void;
      debugPickup(): void;
      debugWanted(n: number): void;
    };
  }
}

function readSeed(): number {
  const raw = new URLSearchParams(window.location.search).get("seed");
  if (raw !== null && /^-?\d+$/.test(raw.trim())) {
    const n = Number(raw.trim());
    if (Number.isSafeInteger(n)) return (n >>> 0) ^ Math.floor(n / 4294967296);
  }
  return Math.floor(Math.random() * 4294967296);
}

async function postJson(url: string, body: unknown): Promise<Response> {
  return fetch(url, {
    method: "POST",
    headers: { "content-type": "application/json" },
    credentials: "same-origin",
    cache: "no-store",
    body: JSON.stringify(body),
  });
}

export default function App({ initialUser, initialBoard }: { initialUser: PublicUser | null; initialBoard: BoardRow[] }) {
  const [user, setUser] = useState<PublicUser | null>(initialUser);
  const [board, setBoard] = useState<BoardRow[]>(initialBoard);
  const [authError, setAuthError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const miniRef = useRef<HTMLCanvasElement>(null);
  const gameRef = useRef<Game | null>(null);
  const userRef = useRef<PublicUser | null>(initialUser);
  userRef.current = user;

  const refreshBoard = useCallback(async () => {
    try {
      const r = await fetch("/api/leaderboard", { cache: "no-store" });
      if (r.ok) setBoard((await r.json()).rows);
    } catch { /* ignore */ }
  }, []);

  const refreshMe = useCallback(async () => {
    try {
      const r = await fetch("/api/me", { cache: "no-store", credentials: "same-origin" });
      if (r.ok) setUser((await r.json()).user);
    } catch { /* ignore */ }
  }, []);

  // Sends a score exactly as given; returns the HTTP status.
  const submitScore = useCallback(async (n: unknown): Promise<number> => {
    let status = 0;
    try {
      const r = await postJson("/api/scores", { score: n });
      status = r.status;
      if (r.ok) {
        const data = await r.json().catch(() => null);
        if (data && typeof data.best === "number") {
          setUser((u) => (u ? { ...u, best: data.best } : u));
        }
      }
    } catch {
      status = 0;
    }
    await Promise.all([refreshMe(), refreshBoard()]);
    return status;
  }, [refreshMe, refreshBoard]);

  // Game setup
  useEffect(() => {
    const canvas = canvasRef.current!;
    const game = new Game(readSeed());
    gameRef.current = game;
    game.onRoundEnd = (score) => {
      if (userRef.current) {
        void submitScore(score).then((s) => {
          setNotice(s >= 200 && s < 300 ? `Round over: score ${score} saved.` : `Round over: score ${score} could not be saved (${s}).`);
        });
      } else {
        setNotice(`Round over: score ${score}. Sign in to save your scores.`);
      }
    };
    game.attach(canvas);
    game.attachMinimap(miniRef.current);
    window.game = {
      start: () => { setNotice(null); game.start(); },
      press: (key, ms) => game.press(key, ms),
      state: () => game.state(),
      finish: () => game.finish(),
      debugCatch: () => game.catchPlayer(),
      submitScore: (n) => submitScore(n),
      terrain: (x, y) => game.terrain(x, y),
      minimap: () => game.minimap(),
      debugTeleport: (x, y, heading) => game.debugTeleport(x, y, heading),
      debugPickup: () => game.debugPickup(),
      debugWanted: (n) => game.debugWanted(n),
    };

    const isTyping = (e: KeyboardEvent) => {
      const t = e.target as HTMLElement | null;
      return !!t && (t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.isContentEditable);
    };
    const onDown = (e: KeyboardEvent) => {
      game.unlockSound();
      if (isTyping(e)) return;
      const k = toKey(e.key);
      if (k) {
        // E and C with Ctrl/Alt/Meta are browser shortcuts: leave them alone
        if ((k === "e" || k === "c") && (e.ctrlKey || e.altKey || e.metaKey)) return;
        e.preventDefault();
        game.setKey(k, true);
      } else if (e.key === "Enter" && (!game.started || game.over)) {
        e.preventDefault();
        window.game!.start();
      }
    };
    const onUp = (e: KeyboardEvent) => {
      const k = toKey(e.key);
      if (k) game.setKey(k, false);
    };
    const onBlur = () => game.releaseKeyboard();
    const onPointer = () => game.unlockSound();
    window.addEventListener("pointerdown", onPointer);
    window.addEventListener("click", onPointer);
    window.addEventListener("keydown", onDown);
    window.addEventListener("keyup", onUp);
    window.addEventListener("blur", onBlur);
    return () => {
      window.removeEventListener("pointerdown", onPointer);
      window.removeEventListener("click", onPointer);
      window.removeEventListener("keydown", onDown);
      window.removeEventListener("keyup", onUp);
      window.removeEventListener("blur", onBlur);
      game.attachMinimap(null);
      game.detach();
      delete window.game;
    };
  }, [submitScore]);

  async function auth(kind: "signup" | "login", e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const fd = new FormData(form);
    setBusy(true);
    setAuthError(null);
    try {
      const r = await postJson(`/api/${kind}`, { username: String(fd.get("username") || ""), password: String(fd.get("password") || "") });
      const data = await r.json().catch(() => null);
      if (!r.ok) {
        setAuthError((data && data.error) || `Request failed (${r.status}).`);
        return;
      }
      form.reset();
      setUser(data.user);
      setNotice(null);
      void refreshBoard();
    } catch {
      setAuthError("Network error. Please try again.");
    } finally {
      setBusy(false);
    }
  }

  async function logout() {
    setBusy(true);
    try {
      await postJson("/api/logout", {});
    } catch { /* ignore */ }
    setUser(null);
    setAuthError(null);
    setNotice(null);
    setBusy(false);
  }

  return (
    <div className="wrap">
      <header className="top">
        <h1>Gridlock <span>Courier</span></h1>
        <div className="tag">Pick up packages, beat the clock, and keep under the speed limit when the police are around.</div>
      </header>
      <div className="layout">
        <div className="game-col">
          <div className="game-frame">
          <canvas
            ref={canvasRef}
            className="game"
            data-testid="game-canvas"
            width={W}
            height={H}
            tabIndex={0}
            aria-label="Game: 3D city seen from behind your delivery car"
          />
          <canvas
            ref={miniRef}
            className="minimap"
            data-testid="minimap"
            width={MINI_W}
            height={MINI_H}
            aria-label="Minimap of the whole city"
          />
          </div>
          <div className="controls">
            <button
              type="button"
              onClick={() => {
                window.game?.start();
                canvasRef.current?.focus();
              }}
            >
              Start round
            </button>
            <span>Arrow keys: ↑ accelerate · ↓ brake / reverse · ← → steer · E: get out / in (steal any car), or rob a weapons store on foot · Shift: run on foot · C: camera · Enter: new round</span>
          </div>
          {notice && <p className="notice">{notice}</p>}
        </div>

        <aside className="side">
          <section className="panel">
            {user ? (
              <div className="me">
                <h2>Signed in</h2>
                <div className="row"><span>Driver</span><strong data-testid="current-user">{user.username}</strong></div>
                <div className="row"><span>Best score</span><strong data-testid="my-best">{user.best === null ? "none" : String(user.best)}</strong></div>
                <button type="button" className="secondary" data-testid="logout-button" onClick={logout} disabled={busy}>
                  Log out
                </button>
              </div>
            ) : (
              <>
                <h2>Account</h2>
                {authError && <div className="error" data-testid="auth-error" role="alert">{authError}</div>}
                <form className="auth" onSubmit={(e) => auth("login", e)}>
                  <h3>Log in</h3>
                  <input name="username" data-testid="login-username" placeholder="Username" autoComplete="username" required />
                  <input name="password" data-testid="login-password" type="password" placeholder="Password" autoComplete="current-password" required />
                  <button type="submit" data-testid="login-submit" disabled={busy}>Log in</button>
                </form>
                <form className="auth" onSubmit={(e) => auth("signup", e)}>
                  <h3>New driver? Sign up</h3>
                  <input name="username" data-testid="signup-username" placeholder="Username (3-20: letters, digits, _)" autoComplete="username" required minLength={3} maxLength={20} pattern="[A-Za-z0-9_]{3,20}" />
                  <input name="password" data-testid="signup-password" type="password" placeholder="Password (8+ characters)" autoComplete="new-password" required minLength={8} />
                  <button type="submit" data-testid="signup-submit" disabled={busy}>Sign up</button>
                </form>
                <p className="muted">Sign in to save your scores to the leaderboard.</p>
              </>
            )}
          </section>

          <section className="panel">
            <h2>Leaderboard</h2>
            {board.length === 0 ? (
              <p className="muted">No scores yet. Be the first!</p>
            ) : (
              <table className="board">
                <thead>
                  <tr><th>#</th><th>Driver</th><th className="num">Score</th></tr>
                </thead>
                <tbody>
                  {board.map((r, i) => (
                    <tr key={r.username} data-testid="leaderboard-row" className={user && user.username === r.username ? "mine" : undefined}>
                      <td>{i + 1}</td>
                      <td data-testid="leaderboard-username">{r.username}</td>
                      <td className="num" data-testid="leaderboard-score">{r.score}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </section>

          <section className="panel">
            <h2>How to play</h2>
            <ul className="help">
              <li>Drive onto the orange package to pick it up, then to the green ring to deliver it.</li>
              <li>Each delivery: 100 points + a speed bonus of 50 minus 5 per second taken.</li>
              <li>Go over the speed limit and the police give chase. Get caught and you lose a life.</li>
              <li>120 seconds, 3 lives. Up to 30 deliveries count.</li>
              <li>Press E to get out and walk (hold Shift to run). Press E next to any car to take it; your package comes with you.</li>
              <li>Press C to switch between the chase camera and the driver&apos;s view.</li>
              <li>Rivers cross the city: drive over the bridges. The minimap shows the whole city.</li>
            </ul>
          </section>
        </aside>
      </div>
    </div>
  );
}
