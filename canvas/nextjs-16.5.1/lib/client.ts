// Session storage and a small fetch helper for the browser.
export type Session = { token: string; user: { id: string; username: string } };
const KEY = "canvas.session";

export function getSession(): Session | null {
  try { const s = JSON.parse(localStorage.getItem(KEY) || "null"); return s && s.token && s.user ? s : null; } catch { return null; }
}
export function setSession(s: Session | null) {
  try { if (s) localStorage.setItem(KEY, JSON.stringify(s)); else localStorage.removeItem(KEY); } catch {}
}

export type ApiResult = { status: number; json: any };
/** status 0 means the request got no answer (offline, server away). */
export async function api(method: string, path: string, body?: unknown, token?: string, timeoutMs = 15000, extra?: Record<string, string>): Promise<ApiResult> {
  const tok = token ?? getSession()?.token;
  try {
    const r = await fetch(path, {
      method, cache: "no-store", signal: AbortSignal.timeout(timeoutMs),
      headers: { ...(tok ? { authorization: "Bearer " + tok } : {}), ...(body !== undefined ? { "content-type": "application/json" } : {}), ...(extra || {}) },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    let json: any = null;
    if (r.status !== 204) { try { json = await r.json(); } catch { json = null; } }
    return { status: r.status, json };
  } catch { return { status: 0, json: null }; }
}
export const newId = (prefix = "s") => {
  const a = new Uint8Array(12); crypto.getRandomValues(a);
  return prefix + "_" + Array.from(a, (b) => b.toString(36).padStart(2, "0")).join("").slice(0, 20);
};
/** The name of the build this page's code comes from. */
export const BUILD_ID = process.env.NEXT_PUBLIC_BUILD_ID || "dev";
