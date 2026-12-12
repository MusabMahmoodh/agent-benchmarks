import threading;
import time;

node Acct {
    has aid: str,
        bal: int = 0;
}

node Tx {
    has key: str,
        amt: int;
}

glob index: dict[str, Acct] = {},
     guard: threading.Lock = threading.Lock();

def find(aid: str) -> Acct | None {
    if len(index) == 0 {
        for a in [root.shared --> [?:Acct]] {
            index[a.aid] = a;
        }
    }
    return index.get(aid);
}

def:pub ping -> str {
    return "ok";
}

def:pub setup(n: int, start: int) -> int {
    find("none");
    for i in range(n) {
        a = Acct(aid="a" + str(i), bal=start);
        root.shared ++> a;
        index[a.aid] = a;
    }
    return len(index);
}

def move(a: Acct, b: Acct, amt: int, key: str, pause: float) -> None {
    a.bal -= amt;
    if pause > 0.0 {
        time.sleep(pause);
    }
    b.bal += amt;
    root.shared ++> Tx(key=key, amt=amt);
}

def:pub transfer(src: str, dst: str, amt: int, key: str, locked: bool, pause: float) -> bool {
    a = find(src);
    b = find(dst);
    if a is None or b is None {
        return False;
    }
    if locked {
        with guard {
            move(a, b, amt, key, pause);
        }
    } else {
        move(a, b, amt, key, pause);
    }
    return True;
}

def:pub audit -> dict[str, int] {
    find("none");
    total = 0;
    for a in index.values() {
        total += a.bal;
    }
    txs = len([root.shared --> [?:Tx]]);
    return {"accounts": len(index), "total": total, "txs": txs};
}
