export const dynamic = "force-dynamic";
export function GET() {
  return new Response(JSON.stringify({ ok: true }), { status: 200, headers: { "content-type": "application/json" } });
}
