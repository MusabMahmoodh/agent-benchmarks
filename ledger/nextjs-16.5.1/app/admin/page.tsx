"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { CURRENCIES, api, errText, fmt, newKey, sendWithRetry } from "@/lib/client";

type Transfer = { id: string; from: string; to: string; amount: number; currency: string; status: string; createdAt: string; reverses?: string; exchange?: { quoteId: string | null; rate: string | null; receive: number; toCurrency: string } };
type Recon = { at: string; accounts: number; transfers: number; drift: Record<string, number>; problems: Record<string, unknown>[] };

export default function Admin() {
  const [token, setToken] = useState<string | null>(null);
  const [input, setInput] = useState("");
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [tid, setTid] = useState("");
  const [transfer, setTransfer] = useState<Transfer | null>(null);
  const [recon, setRecon] = useState<Recon | null>(null);
  const [busy, setBusy] = useState(false);
  const [held, setHeld] = useState<Transfer[]>([]);
  const [acting, setActing] = useState<string | null>(null);
  const inFlight = useRef(false);
  const reverseKey = useRef<{ id: string; key: string } | null>(null);

  useEffect(() => { const t = sessionStorage.getItem("ledger.admin"); if (t) setToken(t); }, []);

  const login = async (e: React.FormEvent) => {
    e.preventDefault(); setError("");
    const t = input.trim();
    try {
      const r = await api("/api/admin/accounts?limit=1", t);
      if (r.status === 200) { sessionStorage.setItem("ledger.admin", t); setToken(t); setInput(""); }
      else setError(r.status === 401 || r.status === 403 ? "That is not the admin token." : errText(r.json, r.status));
    } catch { setError("Could not reach the server. Please try again."); }
  };
  const loadHeld = useCallback(async () => {
    if (!token) return;
    try { const r = await api("/api/admin/held", token); if (r.status === 200) setHeld(r.json.transfers); } catch {}
  }, [token]);
  useEffect(() => {
    if (!token) return;
    loadHeld();
    const t = setInterval(loadHeld, 3000);
    return () => clearInterval(t);
  }, [token, loadHeld]);

  const decide = async (id: string, action: "approve" | "reject") => {
    if (!token || acting) return;
    setError(""); setNotice(""); setActing(id);
    try {
      const r = await sendWithRetry(`/api/admin/transfers/${encodeURIComponent(id)}/${action}`, token, {});
      if (!r) setError("Could not reach the server. Please try again.");
      else if (r.status === 200) setNotice(action === "approve" ? (r.json.status === "done" ? `Approved: ${id} is done.` : `Approved, but the sender's balance is too low: ${id} failed.`) : `Rejected ${id}.`);
      else setError(errText(r.json, r.status));
      await loadHeld();
    } finally { setActing(null); }
  };

  const logout = () => { sessionStorage.removeItem("ledger.admin"); setToken(null); setTransfer(null); setRecon(null); };

  const find = async (e?: React.FormEvent) => {
    e?.preventDefault(); setError(""); setNotice("");
    const id = tid.trim();
    if (!id) { setError("Enter a transfer id."); return; }
    try {
      const r = await api(`/api/transfers/${encodeURIComponent(id)}`, token);
      if (r.status === 200) setTransfer(r.json); else { setTransfer(null); setError(errText(r.json, r.status)); }
    } catch { setError("Could not reach the server. Please try again."); }
  };

  const reverse = async () => {
    if (!transfer || inFlight.current || !token) return;
    setError(""); setNotice("");
    if (!reverseKey.current || reverseKey.current.id !== transfer.id) reverseKey.current = { id: transfer.id, key: newKey() };
    const k = reverseKey.current;
    inFlight.current = true; setBusy(true);
    try {
      const r = await sendWithRetry(`/api/admin/transfers/${encodeURIComponent(k.id)}/reverse`, token, { key: k.key });
      if (!r) { setError("Could not reach the server. Press Reverse to try again; it will not be reversed twice."); return; }
      if (r.status === 200 || r.status === 201) { setTransfer(r.json.transfer); setNotice(`Reversed. The reversal is ${r.json.reversal.id}.`); }
      else { reverseKey.current = null; setError(errText(r.json, r.status)); }
    } finally { inFlight.current = false; setBusy(false); }
  };

  const reconcile = async () => {
    if (!token) return;
    setError("");
    try {
      const r = await api("/api/admin/reconciliation", token, { method: "POST" });
      if (r.status === 200) setRecon(r.json); else setError(errText(r.json, r.status));
    } catch { setError("Could not reach the server. Please try again."); }
  };

  return (
    <main>
      <header>
        <h1>Ledger admin</h1>
        {token && <button className="secondary" data-testid="logout" onClick={logout}>Log out</button>}
      </header>
      {!token ? (
        <form className="card" onSubmit={login}>
          <h2>Sign in</h2>
          <label htmlFor="adm-token">Admin token</label>
          <input id="adm-token" type="password" data-testid="admin-token" value={input} onChange={(e) => setInput(e.target.value)} autoComplete="off" />
          <button type="submit" data-testid="admin-login">Sign in</button>
        </form>
      ) : (
        <div className="grid">
          <section className="card">
            <h2>Transfer</h2>
            <form onSubmit={find}>
              <label htmlFor="adm-tid">Transfer id</label>
              <input id="adm-tid" data-testid="admin-transfer-id" value={tid} onChange={(e) => setTid(e.target.value)} autoComplete="off" />
              <button type="submit" data-testid="admin-find">Find</button>
            </form>
            {transfer && (
              <div data-testid="admin-transfer" data-status={transfer.status} data-transfer-id={transfer.id}>
                <div><strong>{transfer.from}</strong> → <strong>{transfer.to}</strong></div>
                <div>{fmt(transfer.amount, transfer.currency)} {transfer.currency}
                  {transfer.exchange && <> → {fmt(transfer.exchange.receive, transfer.exchange.toCurrency)} {transfer.exchange.toCurrency}{transfer.exchange.rate ? ` at ${transfer.exchange.rate}` : ""}</>}</div>
                <div>Status: <span data-testid="admin-transfer-status">{transfer.status}</span></div>
                {transfer.reverses && <div>Reverses {transfer.reverses}</div>}
                <div className="muted">{new Date(transfer.createdAt).toLocaleString()}</div>
                <button type="button" data-testid="admin-reverse" onClick={reverse} disabled={busy}>Reverse</button>
              </div>
            )}
            {notice && <div className="ok">{notice}</div>}
          </section>
          <section className="card">
            <h2>Held transfers ({held.length})</h2>
            {held.length === 0 ? <div className="muted">No transfer is held.</div> : (
              <ul>
                {held.map((t) => (
                  <li key={t.id} data-testid="admin-held-item" data-transfer-id={t.id}>
                    <div><strong>{t.from}</strong> → <strong>{t.to}</strong>: {fmt(t.amount, t.currency)} {t.currency}</div>
                    <div className="muted">{t.id} · {new Date(t.createdAt).toLocaleString()}</div>
                    <button type="button" data-testid="admin-approve" disabled={acting !== null} onClick={() => decide(t.id, "approve")}>Approve</button>{" "}
                    <button type="button" className="secondary" data-testid="admin-reject" disabled={acting !== null} onClick={() => decide(t.id, "reject")}>Reject</button>
                  </li>
                ))}
              </ul>
            )}
          </section>
          <section className="card">
            <h2>Reconciliation</h2>
            <button type="button" data-testid="admin-reconcile" onClick={reconcile}>Check the books now</button>
            {recon && (
              <div>
                <div className="muted">Ran at {new Date(recon.at).toLocaleString()}: {recon.accounts} accounts, {recon.transfers} transfers</div>
                <div>Drift:{" "}
                  <span data-testid="admin-drift">
                    {CURRENCIES.map((c, i) => <span key={c} data-currency={c}>{i ? ", " : ""}{c} {recon.drift[c] ?? 0}</span>)}
                  </span>
                </div>
                <div>Problems ({recon.problems.length}):</div>
                <ul data-testid="admin-problems">
                  {recon.problems.map((p, i) => <li key={i}>{JSON.stringify(p)}</li>)}
                </ul>
              </div>
            )}
          </section>
        </div>
      )}
      {error && <div className="error" data-testid="error" role="alert">{error}</div>}
    </main>
  );
}
