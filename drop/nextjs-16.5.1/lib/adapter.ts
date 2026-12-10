// Maps a raw HTTP request onto the API (lib/api.ts). Used by both entry points: the custom server (server.ts),
// which serves /api directly, and the Next.js route handler (app/api/[...path]/route.ts).
import { handle, HttpError, type Reply } from "./api";

export type RawRequest = { method: string; url: string; header: (name: string) => string | null; readBody: () => Promise<string> };
export type RawResponse = { status: number; headers: [string, string][]; body: string | null };

const COOKIE = "drop_session";

function cookieToken(c: string | null): string | null {
  if (!c) return null;
  for (const part of c.split(";")) {
    const i = part.indexOf("=");
    if (i > 0 && part.slice(0, i).trim() === COOKIE) { try { return decodeURIComponent(part.slice(i + 1).trim()); } catch { return null; } }
  }
  return null;
}

/** Cookie-authenticated writes must come from our own pages (bearer-token calls are not affected). */
function crossSite(r: RawRequest): boolean {
  if (r.method === "GET" || r.method === "HEAD") return false;
  if (r.header("sec-fetch-site") === "cross-site") return true;
  const origin = r.header("origin"); if (!origin) return false;
  try {
    const host = new URL(origin).host;
    return host !== r.header("host") && host !== r.header("x-forwarded-host");
  } catch { return true; }
}

export async function serveApi(r: RawRequest): Promise<RawResponse> {
  let reply: Reply;
  try {
    const qi = r.url.indexOf("?");
    const pathname = qi < 0 ? r.url : r.url.slice(0, qi);
    const path = pathname.replace(/^\/api\/?/, "").split("/").filter(Boolean).map((s) => { try { return decodeURIComponent(s); } catch { return s; } });
    const auth = r.header("authorization");
    const bearer = auth && /^Bearer\s+\S/i.test(auth) ? auth.replace(/^Bearer\s+/i, "").trim() : null;
    reply = await handle({
      method: r.method, path, query: new URLSearchParams(qi < 0 ? "" : r.url.slice(qi + 1)), bearer,
      cookieToken: bearer || crossSite(r) ? null : cookieToken(r.header("cookie")),
      body: async () => {
        const text = await r.readBody();
        if (!text) return {};
        try { return JSON.parse(text); } catch { throw new HttpError(400, "bad_json"); }
      },
    });
  } catch {
    reply = { status: 503, body: { error: "busy" } };
  }
  if (reply.status === 204) return { status: 204, headers: [], body: null };
  const headers: [string, string][] = [["content-type", "application/json; charset=utf-8"], ["cache-control", "no-store"]];
  if (reply.setToken !== undefined) {
    const secure = r.header("x-forwarded-proto") === "https" ? "; Secure" : "";
    headers.push(["set-cookie", reply.setToken === null
      ? `${COOKIE}=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0${secure}`
      : `${COOKIE}=${encodeURIComponent(reply.setToken)}; Path=/; HttpOnly; SameSite=Lax; Max-Age=2592000${secure}`]);
  }
  return { status: reply.status, headers, body: reply.raw ?? JSON.stringify(reply.body ?? {}) };
}
