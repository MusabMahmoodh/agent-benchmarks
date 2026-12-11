"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { Game, W, H, SPEED_LIMIT, WORLD_W, WORLD_H } from "@/lib/game";

const MINI_SCALE = 0.11; // minimap pixels per map unit
const MINI_W = Math.round(WORLD_W * MINI_SCALE);
const MINI_H = Math.round(WORLD_H * MINI_SCALE);

type User = { username: string; best: number | null } | null;
type Row = { username: string; score: number };

declare global {
  interface Window {
    game?: {
      start: () => void;
      press: (key: string | string[], ms: number) => Promise<void>;
      state: () => ReturnType<Game["state"]>;
      finish: () => void;
      debugCatch: () => void;
      submitScore: (n: unknown) => Promise<number>;
      terrain: (x: number, y: number) => ReturnType<Game["terrain"]>;
      minimap: () => ReturnType<Game["minimap"]>;
      debugTeleport: (x: number, y: number, heading: number) => void;
      debugPickup: () => void;
      debugWanted: (n: number) => void;
    };
  }
}

function readSeed(): number {
  const raw = new URLSearchParams(window.location.search).get("seed");
  if (raw !== null && /^-?\d+$/.test(raw.trim())) return Number(raw.trim());
  return Math.floor(Math.random() * 2 ** 31);
}

export default function App({ initialUser, initialBoard }: { initialUser: User; initialBoard: Row[] }) {
  const [user, setUser] = useState<User>(initialUser);
  const [board, setBoard] = useState<Row[]>(initialBoard);
  const [authError, setAuthError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState("");
  const [hud, setHud] = useState<{ t: number; score: number; del: number; lives: number; speed: number; running: boolean }>({
    t: 120, score: 0, del: 0, lives: 3, speed: 0, running: false,
  });
  const [ov, setOv] = useState<ReturnType<Game["overlay"]>>({ arrow: null, bonus: null, running: false, over: false, score: 0, flash: 0, webgl: true, wanted: 0, weapon: null, store: false });
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const miniRef = useRef<HTMLCanvasElement | null>(null);
  const userRef = useRef<User>(initialUser);
  userRef.current = user;

  const refreshBoard = useCallback(async () => {
    try {
      const r = await fetch("/api/leaderboard", { cache: "no-store" });
      if (r.ok) setBoard((await r.json()).rows);
    } catch {}
  }, []);

  const refreshMe = useCallback(async () => {
    try {
      const r = await fetch("/api/me", { cache: "no-store" });
      if (r.ok) setUser((await r.json()).user);
    } catch {}
  }, []);

  const submitScore = useCallback(
    async (n: unknown): Promise<number> => {
      let status = 0;
      try {
        const r = await fetch("/api/scores", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ score: n }),
          keepalive: true,
        });
        status = r.status;
        if (r.ok) {
          const body = await r.json().catch(() => null);
          if (body && typeof body.best === "number")
            setUser((u) => (u ? { ...u, best: body.best } : u));
          refreshBoard();
        }
      } catch {
        status = 0;
      }
      return status;
    },
    [refreshBoard],
  );

  useEffect(() => {
    const game = new Game(readSeed());
    const canvas = canvasRef.current!;
    game.attach(canvas);
    if (miniRef.current) game.attachMinimap(miniRef.current);
    game.onRoundEnd = (score) => {
      if (userRef.current) {
        setStatus(`Round over: ${score} points. Saving score...`);
        submitScore(score).then((s) =>
          setStatus(s >= 200 && s < 300 ? `Round over: ${score} points. Score saved.` : `Round over: ${score} points. Score not saved (${s}).`),
        );
      } else {
        setStatus(`Round over: ${score} points. Sign in to save your scores.`);
      }
    };
    window.game = {
      start: () => {
        setStatus("");
        game.start();
      },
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
      return !!t && (t.tagName === "INPUT" || t.tagName === "TEXTAREA");
    };
    const unlock = () => game.unlockSound();
    window.addEventListener("pointerdown", unlock);
    window.addEventListener("click", unlock);
    const onDown = (e: KeyboardEvent) => {
      unlock();
      if (isTyping(e)) return;
      if (e.key.startsWith("Arrow") || e.key === "Shift") {
        e.preventDefault();
        game.setKey(e.key, true);
      } else if ((e.key === "e" || e.key === "E" || e.key === "c" || e.key === "C") && !e.ctrlKey && !e.metaKey && !e.altKey) {
        e.preventDefault();
        game.setKey(e.key, true, e.repeat);
      } else if (e.key === "Enter" && !game.isRunning()) {
        e.preventDefault();
        window.game?.start();
      }
    };
    const onUp = (e: KeyboardEvent) => {
      if (e.key.startsWith("Arrow") || e.key === "Shift") game.setKey(e.key, false);
    };
    const onBlur = () => game.releaseAll();
    window.addEventListener("keydown", onDown);
    window.addEventListener("keyup", onUp);
    window.addEventListener("blur", onBlur);
    const iv = setInterval(refreshBoard, 20000);
    const hudIv = setInterval(() => {
      const st = game.state();
      setHud({ t: Math.ceil(st.timeLeft), score: st.score, del: Math.min(30, st.deliveries), lives: st.lives, speed: Math.round(Math.abs(st.speed)), running: game.isRunning() });
      setOv(game.overlay());
    }, 100);
    return () => {
      game.detach();
      window.removeEventListener("keydown", onDown);
      window.removeEventListener("keyup", onUp);
      window.removeEventListener("blur", onBlur);
      window.removeEventListener("pointerdown", unlock);
      window.removeEventListener("click", unlock);
      game.sound.silence();
      clearInterval(iv);
      clearInterval(hudIv);
      delete window.game;
    };
  }, [submitScore, refreshBoard]);

  async function auth(kind: "signup" | "login", e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const fd = new FormData(e.currentTarget);
    setBusy(true);
    setAuthError(null);
    try {
      const r = await fetch(`/api/${kind}`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ username: String(fd.get("username") || ""), password: String(fd.get("password") || "") }),
      });
      const body = await r.json().catch(() => ({}));
      if (!r.ok) {
        setAuthError(body.error || (kind === "login" ? "Login failed." : "Sign-up failed."));
        return;
      }
      await refreshMe();
    } catch {
      setAuthError("Could not reach the server.");
    } finally {
      setBusy(false);
    }
  }

  async function logout() {
    await fetch("/api/logout", { method: "POST" }).catch(() => {});
    setUser(null);
    setAuthError(null);
  }

  return (
    <main>
      <header>
        <h1>
          Gridlock <span>Courier</span>
        </h1>
        {user ? (
          <div className="user">
            <span>
              Driver: <strong data-testid="current-user">{user.username}</strong>
            </span>
            <span>
              Best: <strong data-testid="my-best">{user.best === null ? "none" : String(user.best)}</strong>
            </span>
            <button className="secondary" data-testid="logout-button" onClick={logout}>
              Log out
            </button>
          </div>
        ) : (
          <span className="muted">Sign in to save your scores to the leaderboard.</span>
        )}
      </header>
      <div className="layout">
        <div className="stage">
          <div className="hud">
            <span>Time <b>{hud.t}s</b></span>
            <span>Score <b>{hud.score}</b></span>
            <span>Deliveries <b>{hud.del}/30</b></span>
            <span>Lives <b className="lives">{"\u2665".repeat(hud.lives)}{"\u2661".repeat(Math.max(0, 3 - hud.lives))}</b></span>
            <span className={ov.wanted > 0 ? "wanted on" : "wanted"} data-testid="wanted-level" title={`Wanted level ${ov.wanted} of 5`}>
              Wanted <b>{"\u2605".repeat(ov.wanted)}<i>{"\u2606".repeat(Math.max(0, 5 - ov.wanted))}</i></b>
            </span>
            <span>Weapon <b>{ov.weapon ?? "none"}</b></span>
            <span className={hud.speed > SPEED_LIMIT ? "over" : "ok"}>Speed <b>{hud.speed}</b> / limit {SPEED_LIMIT}{hud.speed > SPEED_LIMIT ? " POLICE CHASING!" : ""}</span>
          </div>
          <div className="canvas-wrap">
            <canvas ref={canvasRef} width={W} height={H} data-testid="game-canvas" tabIndex={0} />
            <canvas ref={miniRef} className="minimap" width={MINI_W} height={MINI_H} data-testid="minimap" aria-label="City map" />
            {ov.arrow && (
              <div className={`objective ${ov.arrow.kind}`} aria-hidden="true">
                <span className="arrow" style={{ transform: `rotate(${ov.arrow.angle}rad)` }}>{"\u25B2"}</span>
                <span>{ov.arrow.kind === "pickup" ? "Package" : "Drop-off"} {ov.arrow.dist} m</span>
              </div>
            )}
            {!ov.webgl && ov.store && ov.running && <div className="overlay" aria-hidden="true"><div className="hint">Press E to steal a weapon</div></div>}
            {ov.webgl && (
              <div className="overlay" aria-hidden="true">
                {ov.flash > 0 && <div className="flash" style={{ opacity: Math.min(1, ov.flash) }} />}
                {ov.bonus && <div className="bonus">{ov.bonus}</div>}
                {ov.store && ov.running && <div className="hint">Press E to steal a weapon</div>}
                {!ov.running && (
                  <div className="banner">
                    <div className="big">{ov.over ? `ROUND OVER: ${ov.score} POINTS` : "GRIDLOCK COURIER"}</div>
                    <div>Press Enter or click Start to drive</div>
                  </div>
                )}
              </div>
            )}
          </div>
          <div className="controls">
            <button onClick={() => { window.game?.start(); canvasRef.current?.focus(); }}>Start round</button>
            <span>Arrows: Up speeds up, Down brakes/reverses, Left/Right turn. E: get out of / into a car (any free car can be stolen). On foot, hold Shift to run. C: chase or first-person camera. Grab the orange package, drop it at the green ring. Stay under the speed limit or the police will chase you. Stealing a car raises your wanted level (stars); robbing a weapons store (red diamond on the map) raises it more. While wanted, police hunt you and arrest you if they catch you on foot or stopped, and from 3 stars helicopters join in. Stay away from police cars to lose the stars.</span>
          </div>
          <div className="status">{status}</div>
        </div>
        <div className="side">
          {!user && (
            <div className="panel">
              {authError && (
                <div className="error" data-testid="auth-error" role="alert">
                  {authError}
                </div>
              )}
              <h2>Sign up</h2>
              <form onSubmit={(e) => auth("signup", e)}>
                <input name="username" data-testid="signup-username" placeholder="Username (3-20: letters, digits, _)" autoComplete="username" />
                <input name="password" data-testid="signup-password" type="password" placeholder="Password (8+ characters)" autoComplete="new-password" />
                <button type="submit" data-testid="signup-submit" disabled={busy}>Sign up</button>
              </form>
              <h2>Log in</h2>
              <form onSubmit={(e) => auth("login", e)}>
                <input name="username" data-testid="login-username" placeholder="Username" autoComplete="username" />
                <input name="password" data-testid="login-password" type="password" placeholder="Password" autoComplete="current-password" />
                <button type="submit" data-testid="login-submit" disabled={busy}>Log in</button>
              </form>
            </div>
          )}
          <div className="panel">
            <h2>Leaderboard: top 10</h2>
            {board.length === 0 ? (
              <p className="muted">No scores yet.</p>
            ) : (
              <table>
                <thead>
                  <tr><th>#</th><th>Driver</th><th className="num">Best</th></tr>
                </thead>
                <tbody>
                  {board.map((r, i) => (
                    <tr key={r.username} data-testid="leaderboard-row">
                      <td>{i + 1}</td>
                      <td data-testid="leaderboard-username">{r.username}</td>
                      <td className="num" data-testid="leaderboard-score">{r.score}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </div>
        </div>
      </div>
    </main>
  );
}
