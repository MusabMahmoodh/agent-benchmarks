import type { DatabaseSync } from "node:sqlite";

export const RECON_CURRENCIES = ["USD", "EUR", "GBP", "JPY"];

export type Reconciliation = {
  at: string; accounts: number; transfers: number; entries: number; drift: Record<string, number>;
  problems: Record<string, unknown>[];
};

/**
 * Checks the books in one read snapshot: every balance against the sum of its entries, each transfer's entries
 * against each other (zero per currency), transfers that moved money have entries and those that did not
 * (held, failed, rejected) have none, and all balances against zero per currency. Pure reads, so it can run on a
 * second connection in a worker thread while the server keeps writing.
 */
export function checkBooks(d: DatabaseSync): Reconciliation {
  const at = new Date().toISOString();
  const problems: Record<string, unknown>[] = [];
  d.exec("BEGIN");
  try {
    const accounts = Number((d.prepare(`SELECT COUNT(*) AS n FROM accounts`).get() as any).n);
    const transfers = Number((d.prepare(`SELECT COUNT(*) AS n FROM transfers`).get() as any).n);
    const entries = Number((d.prepare(`SELECT COUNT(*) AS n FROM entries`).get() as any).n);
    const sums = `SELECT account_id, currency, SUM(amount) AS total FROM entries GROUP BY account_id, currency`;
    const badAccounts = d.prepare(`
      SELECT a.username AS account, b.currency, b.amount AS balance, COALESCE(s.total, 0) AS entries
        FROM balances b JOIN accounts a ON a.id = b.account_id
        LEFT JOIN (${sums}) s ON s.account_id = b.account_id AND s.currency = b.currency
       WHERE b.amount <> COALESCE(s.total, 0)
      UNION ALL
      SELECT a.username, s.currency, 0, s.total
        FROM (${sums}) s JOIN accounts a ON a.id = s.account_id
        LEFT JOIN balances b ON b.account_id = s.account_id AND b.currency = s.currency
       WHERE b.account_id IS NULL AND s.total <> 0`).all() as any[];
    for (const r of badAccounts) problems.push({ type: "account", account: r.account, currency: r.currency, balance: Number(r.balance), entries: Number(r.entries), difference: Number(r.balance) - Number(r.entries) });
    const negative = d.prepare(`SELECT a.username AS account, b.currency, b.amount FROM balances b JOIN accounts a ON a.id = b.account_id WHERE a.kind = 'user' AND b.amount < 0`).all() as any[];
    for (const r of negative) problems.push({ type: "account", account: r.account, currency: r.currency, balance: Number(r.amount), message: "balance below zero" });
    const badTransfers = d.prepare(`SELECT transfer_id, currency, SUM(amount) AS total, COUNT(*) AS n FROM entries GROUP BY transfer_id, currency HAVING SUM(amount) <> 0`).all() as any[];
    for (const r of badTransfers) problems.push({ type: "transfer", transferId: r.transfer_id, currency: r.currency, sum: Number(r.total), entries: Number(r.n) });
    const missing = d.prepare(`SELECT t.id FROM transfers t WHERE t.status IN ('done', 'reversed') AND NOT EXISTS (SELECT 1 FROM entries e WHERE e.transfer_id = t.id)`).all() as any[];
    for (const r of missing) problems.push({ type: "transfer", transferId: r.id, sum: 0, entries: 0, message: "transfer has no entries" });
    const stray = d.prepare(`SELECT t.id, t.status FROM transfers t WHERE t.status NOT IN ('done', 'reversed') AND EXISTS (SELECT 1 FROM entries e WHERE e.transfer_id = t.id)`).all() as any[];
    for (const r of stray) problems.push({ type: "transfer", transferId: r.id, message: `a ${r.status} transfer has entries` });
    const drift: Record<string, number> = {};
    for (const c of RECON_CURRENCIES) drift[c] = 0;
    for (const r of d.prepare(`SELECT currency, SUM(amount) AS total FROM balances GROUP BY currency`).all() as any[]) drift[r.currency] = Number(r.total);
    d.exec("COMMIT");
    return { at, accounts, transfers, entries, drift, problems };
  } catch (e) {
    try { d.exec("ROLLBACK"); } catch {}
    throw e;
  }
}
