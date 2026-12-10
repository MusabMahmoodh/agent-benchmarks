import sqlite3;
import threading;
import time;
import json;
import hashlib;
import hmac;
import os;
import sys;
import re;
import urllib.request;
import urllib.error;

glob FAR: int = 9000000000000000,
     PAY_LOCK_MS: int = 20000,
     PAY_TIMEOUT_S: float = 11.0,
     PBKDF_ROUNDS: int = 30000,
     db_lock: threading.RLock = threading.RLock(),
     conns: list[sqlite3.Connection] = [],
     token_cache: dict[str, User] = {},
     venue_cache: dict[int, Venue] = {},
     event_cache: dict[int, Event] = {},
     admin_token: list[str] = [],
     pay_url: list[str] = [],
     recovering: dict[str, bool] = {},
     sweeper_started: list[bool] = [],
     username_re: re.Pattern = re.compile("^[a-z0-9_]{3,32}$"),
     section_re: re.Pattern = re.compile("^[A-Za-z0-9]{1,32}$");

obj Reply {
    has status: int,
        body: str;
}

obj Abort(Exception) {
    has reply: Reply = Reply(503, "{\"error\": \"busy\"}");
}

obj User {
    has id: int,
        username: str,
        admin: bool = False;
}

obj Venue {
    has id: int,
        name: str,
        seat_count: int,
        sections: list[tuple[str, int, int]],
        by_name: dict[str, tuple[int, int]] = {},
        seat_ids: list[str] = [];
}

obj Event {
    has id: int,
        venue_id: int,
        name: str,
        starts_at: str,
        price_cents: int,
        hold_seconds: int;
}

def now_ms -> int;

def iso(ms: int) -> str;

def err(status: int, code: str) -> Reply;

def ok(status: int, data: any) -> Reply;

def log(msg: str);

def data_dir -> str;

def read_setting(env_name: str, path: str) -> str;

def db -> sqlite3.Connection;

def init_schema(c: sqlite3.Connection);

def run_tx(work: Callable[[sqlite3.Connection], Reply]) -> Reply;

def query(sql: str, params: tuple[any, ...]) -> list[any];

def new_id(prefix: str) -> str;

def token_hash(token: str) -> str;

def password_hash(password: str, salt: str, rounds: int) -> str;

def is_int(v: any) -> bool;

def authenticate(token: str) -> User | None;

def issue_token(c: sqlite3.Connection, user_id: int) -> str;

def signup(body: any) -> Reply;

def login(body: any) -> Reply;

def logout(token: str) -> Reply;

def create_buyers(body: any) -> Reply;

def build_venue(vid: int, name: str, sections_json: str) -> Venue;

def get_venue(vid: int) -> Venue | None;

def venue_seat_ids(v: Venue) -> list[str];

def valid_seat(v: Venue, seat: str) -> bool;

def create_venue(body: any) -> Reply;

def create_event(body: any) -> Reply;

def get_event(eid: int) -> Event | None;

def parse_id(text: str) -> int;

def list_events -> Reply;

def event_detail(eid_text: str) -> Reply;

def event_seats(user: User, eid_text: str) -> Reply;

def create_hold(user: User, eid_text: str, body: any) -> Reply;

def hold_status(status: str, pay_state: int, expires_at: int, now: int) -> str;

def get_hold(user: User, hold_id: str) -> Reply;

def release_hold(user: User, hold_id: str) -> Reply;

def order_reply(c: sqlite3.Connection, order_id: str) -> Reply;

def claim_payment(user_id: int, hold_id: str, any_user: bool, lead_before: int) -> Reply;

def charge(hold_id: str, amount: int) -> tuple[str, str];

def finalize(hold_id: str, charge_id: str) -> Reply;

def settle_failed(hold_id: str, pay_state: int, retry_at: int) -> Reply;

def pay_and_settle(hold_id: str, amount: int) -> Reply;

def checkout(user: User, hold_id: str) -> Reply;

def my_orders(user: User) -> Reply;

def expire_due -> int;

def recover_one(hold_id: str, expires_at: int);

def recover_due;

def sweep_loop;

def ensure_sweeper;
