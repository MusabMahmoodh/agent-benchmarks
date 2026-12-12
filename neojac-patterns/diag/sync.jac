import sqlite3;

with entry {
    c = sqlite3.connect("/pp/data/sync.db");
    print("default synchronous", c.execute("PRAGMA synchronous").fetchone());
    c.execute("pragma journal_mode = wal");
    print("after wal", c.execute("PRAGMA synchronous").fetchone(), sqlite3.sqlite_version);
}
