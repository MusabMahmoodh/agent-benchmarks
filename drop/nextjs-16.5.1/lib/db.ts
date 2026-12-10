import { Pool } from "pg";
import fs from "node:fs";
import os from "node:os";

type G = typeof globalThis & { __dropPool?: Pool; __dropAdmin?: string; __dropPayUrl?: string };
const g = globalThis as G;

export const pgConfig = () => ({
  host: process.env.PGHOST || "/work/pg/run",
  port: +(process.env.PGPORT || 5433),
  database: process.env.PGDATABASE || "drop",
  user: process.env.PGUSER || os.userInfo().username,
});

export function pool(): Pool {
  if (!g.__dropPool) {
    const p = new Pool({
      ...pgConfig(),
      max: +(process.env.PG_POOL || 20),
      connectionTimeoutMillis: 8000,
      idleTimeoutMillis: 60000,
    });
    p.on("error", () => {}); // idle client errors (e.g. database restart) must not crash the process
    g.__dropPool = p;
  }
  return g.__dropPool;
}

export const q = (text: string, params?: unknown[]) => pool().query(text, params as never[]);

function readTrim(file: string): string {
  try { return fs.readFileSync(file, "utf8").trim(); } catch { return ""; }
}

export function adminToken(): string {
  if (g.__dropAdmin === undefined) g.__dropAdmin = process.env.ADMIN_TOKEN || readTrim("/work/ADMIN_TOKEN");
  return g.__dropAdmin;
}

export function paymentUrl(): string {
  if (g.__dropPayUrl === undefined) g.__dropPayUrl = (process.env.PAYMENT_URL || readTrim("/work/PAYMENT_URL") || "http://payments:9090").replace(/\/$/, "");
  return g.__dropPayUrl;
}
