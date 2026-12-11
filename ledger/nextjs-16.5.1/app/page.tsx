"use client";
import { useCallback, useEffect, useRef, useState } from "react";

type User = { id: number; username: string };
type Entry = { id: string; transferId: string; account: string; amount: number; currency: string; balanceAfter: number; counterparty: string; at: string };

const fmt = (cents: number) => {
  const neg = cents < 0, abs = Math.abs(cents);
  const s = Math.floor(abs / 100).toLocaleString("en-US") + "." + String(abs % 100).padStart(2, "0");
  return (neg ? "-" : "") + s;
};
/** "12.34" -> 1234; null when not a valid amount of dollars with at most two decimals */
const toCents = (s: string): number | null => {
  const m = /^\s*(\d+)(?:\.(\d{1,2}))?\s*$/.exec(s.replace(/,/g, ""));
  if (!m) return null;
  const c = parseInt(m[1], 10) * 100 + parseInt((m[2] || "0").padEnd(2, "0"), 10);
  return Number.isSafeInteger(c) ? c : null;
};
const newKey = () => "ui_" + Array.from(crypto.getRandomValues(new Uint8Array(18)), (b) => b.toString(16).padStart(2, "0")).join("");
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

async function api(path: string, token: string | null, init: { method?: string; body?: unknown } = {}) {
  const r = await fetch(path, {
    method: init.method || "GET",
    headers: { ...(token ? { authorization: "Bearer " + token } : {}), ...(init.body !== undefined ? { "content-type": "application/json" } : {}) },
    body: init.body !== undefined ? JSON.stringify(init.body) : undefined,
    cache: "no-store",
  });
  let json: any = null;
  try { json = await r.json(); } catch {}
  return { status: r.status, json };
}

const MESSAGES: Record<string, string> = {
  insufficient_funds: "Your balance is too low for this transfer.",
  user_not_found: "There is no user with that username.",
  self_transfer: "You cannot send money to yourself.",
  invalid_credentials: "Wrong username or password.",
  username_taken: "That username is taken.",
  key_reused: "This request conflicts with an earlier one. Please try again.",
};
const errText = (j: any, status: number) => (j && (MESSAGES[j.error] || j.message || j.error)) || `Request failed (${status})`;

export default function Home() {
  const [token, setToken] = useState<string | null>(null);
  const [user, setUser] = useState<User | null>(null);
  const [ready, setReady] = useState(false);

  useEffect(() => {
    const t = localStorage.getItem("ledger.token"), u = localStorage.getItem("ledger.user");
    if (t && u) { setToken(t); setUser(JSON.parse(u)); }
    setReady(true);
  }, []);

  const onAuth = (t: string, u: User) => { localStorage.setItem("ledger.token", t); localStorage.setItem("ledger.user", JSON.stringify(u)); setToken(t); setUser(u); };
  const logout = () => { localStorage.removeItem("ledger.token"); localStorage.removeItem("ledger.user"); setToken(null); setUser(null); };

  return (
    <main>
      <header>
        <h1>Ledger</h1>
        {user && (<div style={{ display: "flex", gap: 12, alignItems: "center" }}>
          <span>Signed in as <strong data-testid="current-user">{user.username}</strong></span>
          <button className="secondary" data-testid="logout" onClick={logout}>Log out</button>
        </div>)}
      </header>
      {!ready ? null : token && user ? <Wallet token={token} user={user} onUnauthorized={logout} /> : <AuthForms onAuth={onAuth} />}
    </main>
  );
}

function AuthForms({ onAuth }: { onAuth: (t: string, u: User) => void }) {
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const submit = async (kind: "signup" | "login", e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    setBusy(true); setError("");
    try {
      const r = await api(`/api/${kind}`, null, { method: "POST", body: { username: String(f.get("username") || ""), password: String(f.get("password") || "") } });
      if ((r.status === 200 || r.status === 201) && r.json?.token) onAuth(r.json.token, r.json.user);
      else setError(errText(r.json, r.status));
    } catch { setError("Could not reach the server. Please try again."); }
    finally { setBusy(false); }
  };
  return (
    <>
      <div className="grid">
        <form className="card" onSubmit={(e) => submit("login", e)}>
          <h2>Log in</h2>
          <label htmlFor="li-u">Username</label><input id="li-u" name="username" data-testid="login-username" autoComplete="username" />
          <label htmlFor="li-p">Password</label><input id="li-p" name="password" type="password" data-testid="login-password" autoComplete="current-password" />
          <button type="submit" data-testid="login-submit" disabled={busy}>Log in</button>
        </form>
        <form className="card" onSubmit={(e) => submit("signup", e)}>
          <h2>Sign up</h2>
          <label htmlFor="su-u">Username</label><input id="su-u" name="username" data-testid="signup-username" autoComplete="off" />
          <div className="muted">3 to 32 of a-z, 0-9 and _</div>
          <label htmlFor="su-p">Password</label><input id="su-p" name="password" type="password" data-testid="signup-password" autoComplete="new-password" />
          <div className="muted">At least 8 characters</div>
          <button type="submit" data-testid="signup-submit" disabled={busy}>Create account</button>
        </form>
      </div>
      {error && <div className="error" data-testid="error" role="alert">{error}</div>}
    </>
  );
}

function Wallet({ token, user, onUnauthorized }: { token: string; user: User; onUnauthorized: () => void }) {
  const [balance, setBalance] = useState<number | null>(null);
  const [entries, setEntries] = useState<Entry[]>([]);
  const [to, setTo] = useState("");
  const [amount, setAmount] = useState("");
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [sending, setSending] = useState(false);
  const inFlight = useRef(false);
  // One key per intended transfer. Automatic retries after a lost connection, and presses of Send before the
  // answer arrived, carry the same key, so the server applies the transfer once. Editing the form or a
  // definite answer starts a new transfer.
  const pending = useRef<{ to: string; amount: number; key: string } | null>(null);

  const refresh = useCallback(async () => {
    try {
      const [m, e] = await Promise.all([api("/api/me", token), api("/api/me/entries?limit=50", token)]);
      if (m.status === 401 || e.status === 401) { onUnauthorized(); return; }
      if (m.status === 200) setBalance(m.json.balances.USD);
      if (e.status === 200) setEntries(e.json.entries);
    } catch {}
  }, [token, onUnauthorized]);

  useEffect(() => {
    refresh();
    const t = setInterval(refresh, 2000);
    return () => clearInterval(t);
  }, [refresh]);

  const send = async (ev: React.FormEvent) => {
    ev.preventDefault();
    if (inFlight.current) return;
    setError(""); setNotice("");
    const recipient = to.trim().toLowerCase(), cents = toCents(amount);
    if (!recipient) { setError("Enter who to send to."); return; }
    if (cents === null || cents < 1) { setError("Enter an amount in dollars, like 12.34."); return; }
    if (!pending.current || pending.current.to !== recipient || pending.current.amount !== cents) pending.current = { to: recipient, amount: cents, key: newKey() };
    const req = pending.current;
    inFlight.current = true; setSending(true);
    try {
      for (let attempt = 0; ; attempt++) {
        let r: { status: number; json: any } | null = null;
        try { r = await api("/api/transfers", token, { method: "POST", body: { to: req.to, amount: req.amount, currency: "USD", key: req.key } }); } catch { r = null; }
        if (r && r.status !== 502 && r.status !== 503 && r.status !== 504) {
          if (r.status === 200 || r.status === 201) {
            setBalance(r.json.balance);
            setNotice(`Sent ${fmt(req.amount)} USD to ${req.to}.`);
            pending.current = null; setAmount("");
            refresh();
          } else {
            if (r.status === 401) { onUnauthorized(); return; }
            // a refusal uses up no key; the next press starts a fresh request
            pending.current = null;
            setError(errText(r.json, r.status));
          }
          return;
        }
        if (attempt >= 8) { setError("Could not reach the server. Your transfer will not be sent twice; press Send to try again."); return; }
        await sleep(Math.min(3000, 300 * (attempt + 1)));
      }
    } finally { inFlight.current = false; setSending(false); }
  };

  return (
    <>
      <div className="grid">
        <section className="card">
          <h2>Balance</h2>
          <div className="balance"><span data-testid="balance">{balance === null ? "…" : fmt(balance)}</span> <span className="muted">USD</span></div>
        </section>
        <form className="card" onSubmit={send}>
          <h2>Send money</h2>
          <label htmlFor="to">To (username)</label>
          <input id="to" data-testid="send-to" value={to} onChange={(e) => { pending.current = null; setTo(e.target.value); }} autoComplete="off" />
          <label htmlFor="amt">Amount (USD)</label>
          <input id="amt" data-testid="send-amount" value={amount} onChange={(e) => { pending.current = null; setAmount(e.target.value); }} inputMode="decimal" placeholder="0.00" autoComplete="off" />
          <button type="submit" data-testid="send-submit" disabled={sending}>{sending ? "Sending…" : "Send"}</button>
          {notice && <div className="ok">{notice}</div>}
          {error && <div className="error" data-testid="error" role="alert">{error}</div>}
        </form>
      </div>
      <section className="card">
        <h2>History</h2>
        {entries.length === 0 ? <div className="muted">No entries yet.</div> : (
          <table>
            <thead><tr><th>When</th><th>With</th><th className="num">Amount</th><th className="num">Balance after</th></tr></thead>
            <tbody>
              {entries.map((e) => (
                <tr key={e.id} data-testid="entry" data-transfer-id={e.transferId} data-amount={e.amount} data-balance-after={e.balanceAfter}>
                  <td>{new Date(e.at).toLocaleString()}</td>
                  <td>{e.amount < 0 ? "to " : "from "}{e.counterparty}</td>
                  <td className={"num " + (e.amount < 0 ? "neg" : "pos")}>{e.amount > 0 ? "+" : ""}{fmt(e.amount)}</td>
                  <td className="num">{fmt(e.balanceAfter)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </section>
    </>
  );
}
