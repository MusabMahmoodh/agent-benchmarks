import { json } from "@/lib/http";
export const dynamic = "force-dynamic";
const nf = () => json({ error: "not_found" }, 404);
export { nf as GET, nf as POST, nf as PUT, nf as PATCH, nf as DELETE };
