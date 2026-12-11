"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { Game, SPEED_LIMIT, WORLD_W, WORLD_H } from "@/lib/game";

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
      debugCrash: () => void;
      sceneStats: () => ReturnType<Game["sceneStats"]>;
      debugView: (kind: string | null) => void;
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
  const [ov, setOv] = useState<ReturnType<Game["overlay"]>>({ arrow: null, bonus: null, running: false, over: false, score: 0, flash: 0, webgl: true, wanted: 0, weapon: null, damage: 0, pursuit: null, inCar: true, ammo: 0, prompt: "" });
  const [menuOpen, setMenuOpen] = useState(true);
  const autoClosed = useRef(false);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const miniRef = useRef<HTMLCanvasElement | null>(null);
  const userRef = useRef<User>(initialUser);
  userRef.current = user;

  // a player starting a round (Enter or the Start button): the menu gets out of the way until the round ends
  const playRef = useRef(() => {});
  playRef.current = () => {
    if (menuOpen) {
      autoClosed.current = true;
      setMenuOpen(false);
    }
    window.game?.start();
    canvasRef.current?.focus();
  };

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
    // keep the drawing buffer at the size the canvas is shown, in device pixels
    // Render quality: 1 draws every device pixel. Where the browser cannot keep up (no graphics card), the
    // picture is drawn a little coarser (never below 65% of the size shown) so that driving stays smooth.
    let quality = 1;
    const fitCanvas = () => {
      const dpr = Math.min(2, Math.max(1, window.devicePixelRatio || 1)) * quality;
      const w = Math.max(1, Math.ceil(canvas.clientWidth * dpr));
      const h = Math.max(1, Math.ceil(canvas.clientHeight * dpr));
      if (canvas.width !== w || canvas.height !== h) {
        canvas.width = w;
        canvas.height = h;
        game.draw();
      }
    };
    let qRaf = 0, qLast = 0;
    const qTimes: number[] = [];
    const watchFrames = (t: number) => {
      qRaf = requestAnimationFrame(watchFrames);
      const dt = t - qLast;
      qLast = t;
      if (!(dt > 0) || dt > 400 || document.hidden) { qTimes.length = 0; return; } // a hitch or a hidden tab says nothing
      qTimes.push(dt);
      if (qTimes.length < 3) return;
      const sorted = [...qTimes].sort((x, y) => x - y);
      const median = sorted[sorted.length >> 1];
      if (median > 45 && quality > 0.65) quality = 0.65;
      else if (median > 30 && quality > 0.8) quality = 0.8;
      else { if (qTimes.length > 8) qTimes.shift(); return; }
      qTimes.length = 0;
      fitCanvas();
    };
    qRaf = requestAnimationFrame((t) => { qLast = t; qRaf = requestAnimationFrame(watchFrames); });
    fitCanvas();
    game.attach(canvas);
    window.addEventListener("resize", fitCanvas);
    const ro = typeof ResizeObserver !== "undefined" ? new ResizeObserver(fitCanvas) : null;
    ro?.observe(canvas);
    const fitIv = setInterval(fitCanvas, 500); // also catches a change of zoom or screen
    if (miniRef.current) game.attachMinimap(miniRef.current);
    game.onRoundEnd = (score) => {
      if (autoClosed.current) {
        autoClosed.current = false;
        setMenuOpen(true);
      }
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
        // the menu gets out of the way of the round, as it does for the Start button; it comes back when the round ends
        setMenuOpen((open) => {
          if (open) autoClosed.current = true;
          return false;
        });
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
      debugCrash: () => game.debugCrash(),
      sceneStats: () => game.sceneStats(),
      debugView: (kind) => game.debugView(kind),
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
      } else if ((e.key === "e" || e.key === "E" || e.key === "c" || e.key === "C" || e.key === "f" || e.key === "F") && !e.ctrlKey && !e.metaKey && !e.altKey) {
        e.preventDefault();
        game.setKey(e.key, true, e.repeat);
      } else if (e.key === "Enter" && !game.isRunning()) {
        e.preventDefault();
        playRef.current();
      } else if ((e.key === "m" || e.key === "M" || e.key === "Escape") && !e.ctrlKey && !e.metaKey && !e.altKey && !e.repeat) {
        autoClosed.current = false;
        setMenuOpen((o) => !o);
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
      setHud({ t: Math.max(0, st.timeLeft), score: st.score, del: Math.min(30, st.deliveries), lives: st.lives, speed: Math.round(Math.abs(st.speed)), running: game.isRunning() });
      setOv(game.overlay());
    }, 100);
    return () => {
      game.detach();
      window.removeEventListener("resize", fitCanvas);
      ro?.disconnect();
      cancelAnimationFrame(qRaf);
      clearInterval(fitIv);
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

  const tenths = Math.floor(hud.t * 10 + 1e-6);
  const clock = `${Math.floor(tenths / 600)}:${String(Math.floor(tenths / 10) % 60).padStart(2, "0")}`;
  const speeding = hud.speed > SPEED_LIMIT;
  const lowTime = hud.running && hud.t <= 15;

  return (
    <main className="game">
      <canvas ref={canvasRef} className="scene" data-testid="game-canvas" tabIndex={0} />

      {ov.webgl && (
        <div className="overlay" aria-hidden="true">
          {ov.flash > 0 && <div className="flash" style={{ opacity: Math.min(1, ov.flash) }} />}
          {!ov.running && !menuOpen && (
            <div className="banner">
              <div className="big">{ov.over ? "Round over" : <>Gridlock <span>Courier</span></>}</div>
              {ov.over && <div className="final">{ov.score} points</div>}
              <div className="sub"><kbd>Enter</kbd> to drive &nbsp;&middot;&nbsp; <kbd>M</kbd> for the menu</div>
            </div>
          )}
        </div>
      )}

      <div className={`hud${hud.running ? "" : " idle"}`} data-testid="hud">
        <div className="hud-top">
          <div className="stat">
            <span className="label">Score</span>
            <span className="value">{hud.score}</span>
          </div>
          <div className={`stat clock${lowTime ? " low" : ""}`}>
            <span className="label">Time</span>
            <span className="value">{clock}<small>.{tenths % 10}</small></span>
          </div>
          <div className="stat">
            <span className="label">Deliveries</span>
            <span className="value">{hud.del}<small>/30</small></span>
          </div>
        </div>

        {ov.bonus && <div className="toast bonus">{ov.bonus}</div>}
        <div className="toast hint" data-testid="prompt" style={ov.prompt ? undefined : { display: "none" }}>{ov.prompt}</div>

        <div className="hud-left">
          <div className="row">
            <span className="label">Lives</span>
            <span className="lives">
              {[0, 1, 2].map((i) => <i key={i} className={i < hud.lives ? "on" : ""}>{"♥"}</i>)}
            </span>
          </div>
          <div className={`row wanted${ov.wanted > 0 ? " on" : ""}`} data-testid="wanted-level" title={`Wanted level ${ov.wanted} of 5`}>
            <span className="label">Wanted</span>
            <span className="stars">
              {[0, 1, 2, 3, 4].map((i) => <i key={i} className={i < ov.wanted ? "on" : ""}>{"★"}</i>)}
            </span>
          </div>
          <div className={`row damage${ov.damage >= 100 ? " wrecked" : ov.damage >= 60 ? " bad" : ""}`} data-testid="damage" title={`Car damage ${Math.round(ov.damage)}%`}>
            <span className="label">Damage</span>
            {ov.damage >= 100 ? <span className="wreck">Wrecked</span> : <span className="dmgbar"><i style={{ width: `${ov.inCar ? Math.round(ov.damage) : 0}%` }} /></span>}
          </div>
          <div className="row">
            <span className="label">Weapon</span>
            <span className={`weapon${ov.weapon ? " held" : ""}`}>{ov.weapon ? `${ov.weapon} · ${ov.ammo}` : "None"}</span>
          </div>
        </div>

        <div className={`hud-right${speeding || ov.pursuit ? " over" : ""}`}>
          <div className="speedo">
            <span className="value">{hud.speed}</span>
            <span className="label">Speed<br />Limit {SPEED_LIMIT}</span>
          </div>
          <div className="bar"><i style={{ width: `${Math.min(100, (hud.speed / (SPEED_LIMIT * 1.6)) * 100)}%` }} /><b style={{ left: `${100 / 1.6}%` }} /></div>
          <div className="warn" data-testid="pursuit">{ov.pursuit ? `Pursuit: ${ov.pursuit.reason} ${ov.pursuit.secondsLeft}s` : " "}</div>
        </div>
      </div>

      <div className="map">
        <canvas ref={miniRef} className="minimap" width={MINI_W} height={MINI_H} data-testid="minimap" aria-label="City map" />
        {ov.arrow && (
          <div className={`objective ${ov.arrow.kind}`} aria-hidden="true">
            <span className="arrow" style={{ transform: `rotate(${ov.arrow.angle}rad)` }}>{"▲"}</span>
            <span className="what">{ov.arrow.kind === "pickup" ? "Package" : "Drop-off"}</span>
            <span className="dist">{ov.arrow.dist} m</span>
          </div>
        )}
      </div>

      <button
        type="button"
        className="menu-toggle"
        data-testid="menu-toggle"
        aria-expanded={menuOpen}
        aria-controls="menu"
        onClick={(e) => { autoClosed.current = false; setMenuOpen((o) => !o); e.currentTarget.blur(); }}
      >
        <span className="icon" aria-hidden="true">{menuOpen ? "✕" : "☰"}</span>
        {menuOpen ? "Close" : "Menu"}
      </button>

      <section id="menu" className="menu" data-testid="menu" hidden={!menuOpen} aria-label="Menu">
        <header>
          <h1>Gridlock <span>Courier</span></h1>
          {user ? (
            <div className="user">
              <span className="label">Driver</span>
              <strong data-testid="current-user">{user.username}</strong>
              <span className="label">Best</span>
              <strong data-testid="my-best">{user.best === null ? "none" : String(user.best)}</strong>
              <button className="secondary" data-testid="logout-button" onClick={logout}>Log out</button>
            </div>
          ) : (
            <span className="muted">Sign in to save your scores to the leaderboard.</span>
          )}
        </header>
        <div className="menu-cols">
          <div className="col">
            <button type="button" className="play" onClick={() => playRef.current()}>
              {hud.running ? "Restart round" : ov.over ? "Play again" : "Start round"}
            </button>
            <div className="status" role="status">{status}</div>
            {!user && (
              <div className="card">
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
            <div className="card help">
              <h2>How to play</h2>
              <ul>
                <li><kbd>&uarr;</kbd> speed up, <kbd>&darr;</kbd> brake / reverse, <kbd>&larr;</kbd> <kbd>&rarr;</kbd> turn</li>
                <li><kbd>E</kbd> get out of or into a car (any free car can be stolen); on foot hold <kbd>Shift</kbd> to run</li>
                <li><kbd>F</kbd> fire a held weapon (it makes you more wanted; three hits put a police car out of action)</li>
                <li><kbd>C</kbd> chase or first-person camera, <kbd>M</kbd> this menu</li>
                <li>Grab the orange package and drop it at the green ring. Faster is worth more.</li>
                <li>The car has weight: it takes time to speed up, coasts when you lift off, and turns wider at speed. Crashes bounce it back and damage it; a wrecked car will not drive, so get out and find another.</li>
                <li>Speeding, hitting a car or hitting a person starts a police pursuit of about a minute. Wreck your car and officers walk up and arrest you.</li>
                <li>Stealing a car or robbing the weapons store (red diamond on the map) makes you wanted. Police arrest you on foot or stopped; from 3 stars helicopters join in. Keep away from police to lose the stars.</li>
              </ul>
            </div>
          </div>
          <div className="col">
            <div className="card">
              <h2>Leaderboard <small>Top 10</small></h2>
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
      </section>
    </main>
  );
}
