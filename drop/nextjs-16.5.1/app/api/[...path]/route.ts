// The API as a Next.js route handler. In production the custom server (server.ts) answers /api itself, with the
// same code (lib/adapter.ts), before Next sees the request; this route keeps `next dev` and `next start` working.
import { serveApi } from "@/lib/adapter";

export const dynamic = "force-dynamic";
export const runtime = "nodejs";

async function serve(req: Request): Promise<Response> {
  const u = new URL(req.url);
  const r = await serveApi({ method: req.method, url: u.pathname + u.search, header: (n) => req.headers.get(n), readBody: () => req.text() });
  const headers = new Headers();
  for (const [k, v] of r.headers) headers.append(k, v);
  return new Response(r.body, { status: r.status, headers });
}

export { serve as GET, serve as POST, serve as DELETE, serve as PUT, serve as PATCH };
