export const CURRENCIES = ["USD", "EUR", "GBP", "JPY"] as const;
export const DECIMALS: Record<string, number> = { USD: 2, EUR: 2, GBP: 2, JPY: 0 };

/** minor units -> "1234.50" (two decimals, none for JPY) */
export const fmt = (minor: number, currency = "USD") => {
  const dec = DECIMALS[currency] ?? 2;
  const neg = minor < 0, abs = Math.abs(minor), p = 10 ** dec;
  const s = String(Math.floor(abs / p)) + (dec ? "." + String(abs % p).padStart(dec, "0") : "");
  return (neg ? "-" : "") + s;
};
/** "12.34" -> 1234 (or "1200" -> 1200 for JPY); null when not a valid amount with the currency's decimals */
export const toMinor = (s: string, currency = "USD"): number | null => {
  const dec = DECIMALS[currency] ?? 2;
  const m = /^\s*(\d+)(?:\.(\d*))?\s*$/.exec(s.replace(/,/g, ""));
  if (!m) return null;
  const frac = m[2] || "";
  if (frac.length > dec) { if (/[^0]/.test(frac.slice(dec))) return null; }
  const c = parseInt(m[1], 10) * 10 ** dec + (dec ? parseInt(frac.slice(0, dec).padEnd(dec, "0"), 10) : 0);
  return Number.isSafeInteger(c) ? c : null;
};
export const newKey = () => "ui_" + Array.from(crypto.getRandomValues(new Uint8Array(18)), (b) => b.toString(16).padStart(2, "0")).join("");
export const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** This browser's device id (sent as X-Device-Id, for the new-device fraud rule), made once and kept. */
let device: string | null = null;
export function deviceId(): string {
  if (device) return device;
  try {
    device = localStorage.getItem("ledger.device");
    if (!device) { device = "web-" + newKey().slice(3, 35); localStorage.setItem("ledger.device", device); }
  } catch { device = device || "web-" + newKey().slice(3, 35); }
  return device;
}

export async function api(path: string, token: string | null, init: { method?: string; body?: unknown } = {}) {
  const r = await fetch(path, {
    method: init.method || "GET",
    headers: { ...(token ? { authorization: "Bearer " + token } : {}), ...(init.body !== undefined ? { "content-type": "application/json" } : {}), "x-device-id": deviceId() },
    body: init.body !== undefined ? JSON.stringify(init.body) : undefined,
    cache: "no-store",
  });
  let json: any = null;
  try { json = await r.json(); } catch {}
  return { status: r.status, json };
}

/** Sends a money-moving request, retrying with the same key after a lost connection or a 502/503/504. */
export async function sendWithRetry(path: string, token: string, body: unknown) {
  for (let attempt = 0; ; attempt++) {
    let r: { status: number; json: any } | null = null;
    try { r = await api(path, token, { method: "POST", body }); } catch { r = null; }
    if (r && r.status !== 502 && r.status !== 503 && r.status !== 504) return r;
    if (attempt >= 8) return null;
    await sleep(Math.min(3000, 300 * (attempt + 1)));
  }
}

const MESSAGES: Record<string, string> = {
  insufficient_funds: "The balance is too low for this.",
  user_not_found: "There is no user with that username.",
  self_transfer: "You cannot send money to yourself.",
  invalid_credentials: "Wrong username or password.",
  username_taken: "That username is taken.",
  key_reused: "This request conflicts with an earlier one. Please try again.",
  quote_expired: "The quote has expired. Ask for a new quote.",
  quote_used: "This quote was already used. Ask for a new quote.",
  quote_not_found: "That quote does not exist.",
  rate_not_found: "There is no exchange rate for this pair yet.",
  amount_too_small: "The amount is too small to exchange.",
  already_reversed: "This transfer was already reversed.",
  cannot_reverse_reversal: "A reversal cannot be reversed.",
  transfer_not_found: "There is no transfer with that id.",
  month_in_future: "That month has not started yet.",
  forbidden: "That is not the admin token.",
  fraud: "Too many transfers in the last minute. Please wait a little and try again.",
  not_held: "This transfer is not held any more.",
  not_done: "Only a completed transfer can be reversed.",
  unauthorized: "That token is not valid.",
};
export const errText = (j: any, status: number) => (j && (MESSAGES[j.error] || j.message || j.error)) || `Request failed (${status})`;
