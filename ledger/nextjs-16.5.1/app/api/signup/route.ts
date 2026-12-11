import { body, handle, json } from "@/lib/http";
import { signup } from "@/lib/ledger";
export const dynamic = "force-dynamic";
export const POST = handle(async (req) => { const b = await body(req); return json(await signup(b.username, b.password), 201); });
