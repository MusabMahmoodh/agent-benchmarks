"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { CURRENCIES, api, errText, fmt, newKey, sendWithRetry, toMinor } from "@/lib/client";

type User = { id: number; username: string };
type Entry = { id: string; transferId: string; account: string; amount: number; currency: string; balanceAfter: number; counterparty: string; at: string };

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

type HeldTransfer = { id: string; from: string; to: string; amount: number; currency: string; status: string; createdAt: string };

function Wallet({ token, user, onUnauthorized }: { token: string; user: User; onUnauthorized: () => void }) {
  const [balances, setBalances] = useState<Record<string, number> | null>(null);
  const [entries, setEntries] = useState<Entry[]>([]);
  const [held, setHeld] = useState<HeldTransfer[]>([]);
  const [to, setTo] = useState("");
  const [amount, setAmount] = useState("");
  const [currency, setCurrency] = useState("USD");
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [sending, setSending] = useState(false);
  const inFlight = useRef(false);
  // One key per intended transfer. Automatic retries after a lost connection, and presses of Send before the
  // answer arrived, carry the same key, so the server applies the transfer once. Editing the form or a
  // definite answer starts a new transfer.
  const pending = useRef<{ to: string; amount: number; currency: string; key: string } | null>(null);

  const refresh = useCallback(async () => {
    try {
      const [m, e, h] = await Promise.all([api("/api/me", token), api("/api/me/entries?limit=50", token), api("/api/me/held", token)]);
      if (m.status === 401 || e.status === 401) { onUnauthorized(); return; }
      if (m.status === 200) setBalances(m.json.balances);
      if (e.status === 200) setEntries(e.json.entries);
      if (h.status === 200) setHeld(h.json.transfers);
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
    const recipient = to.trim().toLowerCase(), cents = toMinor(amount, currency);
    if (!recipient) { setError("Enter who to send to."); return; }
    if (cents === null || cents < 1) { setError(currency === "JPY" ? "Enter a whole amount of yen." : "Enter an amount like 12.34."); return; }
    const p = pending.current;
    if (!p || p.to !== recipient || p.amount !== cents || p.currency !== currency) pending.current = { to: recipient, amount: cents, currency, key: newKey() };
    const req = pending.current!;
    inFlight.current = true; setSending(true);
    try {
      const r = await sendWithRetry("/api/transfers", token, { to: req.to, amount: req.amount, currency: req.currency, key: req.key });
      if (!r) { setError("Could not reach the server. Your transfer will not be sent twice; press Send to try again."); return; }
      if (r.status === 202) {
        setNotice(`Your transfer of ${fmt(req.amount, req.currency)} ${req.currency} to ${req.to} is held for review because it comes from a new device.`);
        pending.current = null; setAmount("");
        refresh();
      } else if (r.status === 200 || r.status === 201) {
        setNotice(`Sent ${fmt(req.amount, req.currency)} ${req.currency} to ${req.to}.`);
        pending.current = null; setAmount("");
        refresh();
      } else {
        if (r.status === 401) { onUnauthorized(); return; }
        // a refusal uses up no key; the next press starts a fresh request
        pending.current = null;
        setError(errText(r.json, r.status));
      }
    } finally { inFlight.current = false; setSending(false); }
  };

  return (
    <>
      <div className="grid">
        <section className="card">
          <h2>Balances</h2>
          <div className="balance"><span data-testid="balance">{balances === null ? "…" : fmt(balances.USD ?? 0, "USD")}</span> <span className="muted">USD</span></div>
          <table>
            <tbody>
              {CURRENCIES.map((c) => (
                <tr key={c}><td>{c}</td><td className="num" data-testid={`balance-${c}`}>{balances === null ? "…" : fmt(balances[c] ?? 0, c)}</td></tr>
              ))}
            </tbody>
          </table>
        </section>
        <form className="card" onSubmit={send}>
          <h2>Send money</h2>
          <label htmlFor="to">To (username)</label>
          <input id="to" data-testid="send-to" value={to} onChange={(e) => { pending.current = null; setTo(e.target.value); }} autoComplete="off" />
          <label htmlFor="cur">Currency</label>
          <select id="cur" data-testid="send-currency" value={currency} onChange={(e) => { pending.current = null; setCurrency(e.target.value); }}>
            {CURRENCIES.map((c) => <option key={c} value={c}>{c}</option>)}
          </select>
          <label htmlFor="amt">Amount ({currency})</label>
          <input id="amt" data-testid="send-amount" value={amount} onChange={(e) => { pending.current = null; setAmount(e.target.value); }} inputMode="decimal" placeholder={currency === "JPY" ? "0" : "0.00"} autoComplete="off" />
          <button type="submit" data-testid="send-submit" disabled={sending}>{sending ? "Sending…" : "Send"}</button>
          {notice && <div className="ok">{notice}</div>}
        </form>
      </div>
      {error && <div className="error" data-testid="error" role="alert">{error}</div>}
      <div className="grid">
        <Exchange token={token} user={user} onDone={refresh} setError={setError} onUnauthorized={onUnauthorized} />
        <Statement token={token} setError={setError} />
      </div>
      {held.length > 0 && (
        <section className="card">
          <h2>Held for review</h2>
          <ul>
            {held.map((t) => (
              <li key={t.id} data-testid="held-transfer" data-transfer-id={t.id}>
                {fmt(t.amount, t.currency)} {t.currency} to <strong>{t.to}</strong> <span className="muted">({new Date(t.createdAt).toLocaleString()}, waiting for approval)</span>
              </li>
            ))}
          </ul>
        </section>
      )}
      <section className="card">
        <h2>History</h2>
        {entries.length === 0 ? <div className="muted">No entries yet.</div> : (
          <table>
            <thead><tr><th>When</th><th>With</th><th className="num">Amount</th><th className="num">Balance after</th></tr></thead>
            <tbody>
              {entries.map((e) => (
                <tr key={e.id} data-testid="entry" data-transfer-id={e.transferId} data-amount={e.amount} data-balance-after={e.balanceAfter} data-currency={e.currency}>
                  <td>{new Date(e.at).toLocaleString()}</td>
                  <td>{e.amount < 0 ? "to " : "from "}{e.counterparty}</td>
                  <td className={"num " + (e.amount < 0 ? "neg" : "pos")}>{e.amount > 0 ? "+" : ""}{fmt(e.amount, e.currency)} {e.currency}</td>
                  <td className="num">{fmt(e.balanceAfter, e.currency)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </section>
    </>
  );
}

type Quote = { id: string; from: string; to: string; amount: number; rate: string; receive: number; expiresAt: string };

function Exchange({ token, user, onDone, setError, onUnauthorized }: { token: string; user: User; onDone: () => void; setError: (s: string) => void; onUnauthorized: () => void }) {
  const [from, setFrom] = useState("USD");
  const [toCur, setToCur] = useState("EUR");
  const [amount, setAmount] = useState("");
  const [toUser, setToUser] = useState("");
  const [quote, setQuote] = useState<Quote | null>(null);
  const [now, setNow] = useState(() => Date.now());
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  const inFlight = useRef(false);
  const quoteKey = useRef<{ quoteId: string; to: string; key: string } | null>(null);

  useEffect(() => {
    if (!quote) return;
    const t = setInterval(() => setNow(Date.now()), 250);
    return () => clearInterval(t);
  }, [quote]);

  const askQuote = async () => {
    if (inFlight.current) return;
    setError(""); setNotice("");
    if (from === toCur) { setError("Choose two different currencies."); return; }
    const minor = toMinor(amount, from);
    if (minor === null || minor < 1) { setError(from === "JPY" ? "Enter a whole amount of yen." : "Enter an amount like 12.34."); return; }
    inFlight.current = true; setBusy(true);
    try {
      const r = await api("/api/fx/quotes", token, { method: "POST", body: { from, to: toCur, amount: minor } });
      if (r.status === 401) { onUnauthorized(); return; }
      if (r.status === 201) { setQuote(r.json); setNow(Date.now()); quoteKey.current = null; }
      else { setQuote(null); setError(errText(r.json, r.status)); }
    } catch { setError("Could not reach the server. Please try again."); }
    finally { inFlight.current = false; setBusy(false); }
  };

  const confirm = async () => {
    if (inFlight.current || !quote) return;
    setError(""); setNotice("");
    const receiver = toUser.trim().toLowerCase() || user.username;
    if (!quoteKey.current || quoteKey.current.quoteId !== quote.id || quoteKey.current.to !== receiver) quoteKey.current = { quoteId: quote.id, to: receiver, key: newKey() };
    const k = quoteKey.current;
    inFlight.current = true; setBusy(true);
    try {
      const r = await sendWithRetry("/api/transfers", token, { to: receiver, amount: quote.amount, currency: quote.from, key: k.key, quoteId: quote.id });
      if (!r) { setError("Could not reach the server. Press Confirm to try again; the exchange will not happen twice."); return; }
      if (r.status === 401) { onUnauthorized(); return; }
      if (r.status === 200 || r.status === 201) {
        setNotice(`Exchanged ${fmt(quote.amount, quote.from)} ${quote.from} for ${fmt(quote.receive, quote.to)} ${quote.to}${receiver !== user.username ? " to " + receiver : ""}.`);
        setQuote(null); setAmount(""); quoteKey.current = null;
        onDone();
      } else {
        quoteKey.current = null;
        setError(errText(r.json, r.status));
      }
    } finally { inFlight.current = false; setBusy(false); }
  };

  const left = quote ? Math.max(0, Math.ceil((Date.parse(quote.expiresAt) - now) / 1000)) : 0;
  return (
    <section className="card">
      <h2>Exchange</h2>
      <label htmlFor="fx-from">From</label>
      <select id="fx-from" data-testid="fx-from" value={from} onChange={(e) => { setFrom(e.target.value); setQuote(null); }}>
        {CURRENCIES.map((c) => <option key={c} value={c}>{c}</option>)}
      </select>
      <label htmlFor="fx-to">To</label>
      <select id="fx-to" data-testid="fx-to" value={toCur} onChange={(e) => { setToCur(e.target.value); setQuote(null); }}>
        {CURRENCIES.map((c) => <option key={c} value={c}>{c}</option>)}
      </select>
      <label htmlFor="fx-amount">Amount ({from})</label>
      <input id="fx-amount" data-testid="fx-amount" value={amount} onChange={(e) => { setAmount(e.target.value); setQuote(null); }} inputMode="decimal" autoComplete="off" />
      <label htmlFor="fx-to-user">Receiver (empty for your own wallet)</label>
      <input id="fx-to-user" data-testid="fx-to-user" value={toUser} onChange={(e) => setToUser(e.target.value)} autoComplete="off" />
      <button type="button" data-testid="fx-quote" onClick={askQuote} disabled={busy}>Get quote</button>
      {quote && (
        <div className="quote">
          <div>Rate {quote.rate}: you get <strong data-testid="fx-receive">{fmt(quote.receive, quote.to)}</strong> {quote.to}</div>
          <div>Expires in <span data-testid="fx-expires">{left}</span> s</div>
          <button type="button" data-testid="fx-confirm" onClick={confirm} disabled={busy}>Confirm exchange</button>
        </div>
      )}
      {notice && <div className="ok">{notice}</div>}
    </section>
  );
}

type Statement = { month: string; currency: string; opening: number; closing: number; credits: number; debits: number; entries: Entry[] };

function Statement({ token, setError }: { token: string; setError: (s: string) => void }) {
  const [month, setMonth] = useState(() => new Date().toISOString().slice(0, 7));
  const [currency, setCurrency] = useState("USD");
  const [st, setSt] = useState<Statement | null>(null);
  const open = async () => {
    setError("");
    if (!/^\d{4}-\d{2}$/.test(month.trim())) { setError("Enter a month as yyyy-mm."); return; }
    try {
      const r = await api(`/api/statements/${encodeURIComponent(month.trim())}?currency=${currency}`, token);
      if (r.status === 200) setSt(r.json); else { setSt(null); setError(errText(r.json, r.status)); }
    } catch { setError("Could not reach the server. Please try again."); }
  };
  return (
    <section className="card">
      <h2>Statement</h2>
      <label htmlFor="st-month">Month</label>
      <input id="st-month" data-testid="statement-month" value={month} onChange={(e) => setMonth(e.target.value)} placeholder="yyyy-mm" autoComplete="off" />
      <label htmlFor="st-cur">Currency</label>
      <select id="st-cur" data-testid="statement-currency" value={currency} onChange={(e) => setCurrency(e.target.value)}>
        {CURRENCIES.map((c) => <option key={c} value={c}>{c}</option>)}
      </select>
      <button type="button" data-testid="statement-open" onClick={open}>Show statement</button>
      {st && (
        <div>
          <div>Opening: <span data-testid="statement-opening">{fmt(st.opening, st.currency)}</span> {st.currency}</div>
          <div>Closing: <span data-testid="statement-closing">{fmt(st.closing, st.currency)}</span> {st.currency}</div>
          <div className="muted">In {fmt(st.credits, st.currency)}, out {fmt(-st.debits, st.currency)}</div>
          {st.entries.length === 0 ? <div className="muted">No entries this month.</div> : (
            <table>
              <tbody>
                {st.entries.map((e) => (
                  <tr key={e.id} data-testid="statement-entry" data-transfer-id={e.transferId} data-amount={e.amount} data-balance-after={e.balanceAfter}>
                    <td>{new Date(e.at).toISOString().slice(0, 10)}</td>
                    <td>{e.amount < 0 ? "to " : "from "}{e.counterparty}</td>
                    <td className={"num " + (e.amount < 0 ? "neg" : "pos")}>{e.amount > 0 ? "+" : ""}{fmt(e.amount, e.currency)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
      )}
    </section>
  );
}
