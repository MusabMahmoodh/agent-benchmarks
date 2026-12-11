// Background threads of the server, each with its own SQLite connection:
//   role "recon":      runs reconciliation checks on request (one read snapshot each), off the server's thread
//   role "checkpoint": copies committed pages from the write-ahead log back into the database file twice a second
//                      (PASSIVE: never blocks the server's writes), so the server's thread never does that work
import { parentPort, workerData } from "node:worker_threads";
import { DatabaseSync } from "node:sqlite";
import { checkBooks } from "../lib/recon";

const d = new DatabaseSync(workerData.file);
d.exec("PRAGMA busy_timeout = 10000; PRAGMA synchronous = FULL; PRAGMA cache_size = -65536;");
if (workerData.role === "recon") {
  d.exec("PRAGMA query_only = 1;");
  parentPort!.on("message", (m: { id: number }) => {
    try { parentPort!.postMessage({ id: m.id, result: checkBooks(d) }); }
    catch (e) { parentPort!.postMessage({ id: m.id, error: String((e as Error)?.message || e) }); }
  });
} else {
  const tick = () => {
    try { d.prepare("PRAGMA wal_checkpoint(PASSIVE)").get(); } catch (e) { console.error("checkpoint failed", e); }
    setTimeout(tick, 500);
  };
  setTimeout(tick, 500);
}
