import { body, handle, json } from "@/lib/http";
import { login } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const POST = handle(async (req) => { const b = await body(req); return json(await login(b.username, b.password), 200); });
