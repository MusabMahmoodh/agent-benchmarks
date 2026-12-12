import os;
import queue;
import sqlite3;
import threading;
import time;

obj Pending {
    has n: int,
        done: threading.Event;
}

glob jobs: queue.Queue[Pending] = queue.Queue(),
     batches: list[int] = [],
     stop_at: list[float] = [0.0];

def writer(c: sqlite3.Connection) -> None {
    while True {
        batch = [jobs.get()];
        while len(batch) < 256 {
            try {
                batch.append(jobs.get_nowait());
            } except queue.Empty {
                break;
            }
        }
        c.execute("BEGIN IMMEDIATE");
        for p in batch {
            c.execute("INSERT INTO t (v) VALUES (?)", (p.n,));
        }
        c.execute("COMMIT");
        batches.append(len(batch));
        for p in batch {
            p.done.set();
        }
    }
}

def client(k: int) -> None {
    while time.perf_counter() < stop_at[0] {
        p = Pending(n=k, done=threading.Event());
        jobs.put(p);
        p.done.wait();
    }
}

with entry {
    path = "/pp/data/batch-jac.db";
    for s in ["", "-wal", "-shm"] {
        if os.path.exists(path + s) {
            os.remove(path + s);
        }
    }
    c = sqlite3.connect(path, isolation_level=None, check_same_thread=False);
    c.execute("PRAGMA journal_mode=WAL");
    c.execute("PRAGMA synchronous=FULL");
    c.execute("CREATE TABLE t (v INTEGER)");
    stop_at[0] = time.perf_counter() + 5.0;
    threading.Thread(target=writer, args=(c,), daemon=True).start();
    ts = [threading.Thread(target=client, args=(i,)) for i in range(64)];
    for t in ts {
        t.start();
    }
    for t in ts {
        t.join();
    }
    total = sum(batches);
    print("neojac rows/s", total / 5, "commits/s", len(batches) / 5, "mean batch", round(total / len(batches), 2), "max batch", max(batches));
}
