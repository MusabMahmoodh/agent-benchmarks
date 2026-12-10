import sqlite3;
import threading;
import time;
import json;
import hashlib;
import hmac;
import os;
import sys;
import re;
import random;
import urllib.parse;
import http.client;

glob FAR: int = 9000000000000000,
     PAY_LOCK_MS: int = 20000,
     PAY_TIMEOUT_S: float = 11.0,
     PBKDF_ROUNDS: int = 30000,
     db_lock: threading.RLock = threading.RLock(),
     read_lock: threading.RLock = threading.RLock(),
     conns: list[sqlite3.Connection] = [],
     rconns: list[sqlite3.Connection] = [],
     sconns: list[sqlite3.Connection] = [],
     slow_lock: threading.RLock = threading.RLock(),
     cconns: list[sqlite3.Connection] = [],
     last_passive: list[float] = [0.0],
     last_truncate: list[float] = [0.0],
     wal_passive_bytes: list[int] = [2200000000],
     helper_role: list[bool] = [False],
     wal_truncate_bytes: list[int] = [2500000000],
     sold_cache: dict[int, set[str]] = {},
     pay_target: list[any] = [],
     place_cache: dict[str, int] = {},
     admit_cache: dict[str, int] = {},
     soldout_cache: dict[int, bool] = {},
     last_sweep: list[int] = [0],
     loop_ident: list[int] = [0],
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

obj WouldWait(Exception) {}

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
        seat_ids: list[str] = [],
        seats_json: str = "";
}

obj Event {
    has id: int,
        venue_id: int,
        name: str,
        starts_at: str,
        price_cents: int,
        hold_seconds: int,
        mode: str = "reserved",
        stock: int = 0,
        per_user_limit: int = 8,
        queue: bool = False,
        admit_batch: int = 100,
        admit_interval_ms: int = 1000,
        admission_seconds: int = 600,
        total: int = 0,
        resale_cap: int = 120;
}

obj Place {
    has state: str,
        position: int,
        retry_ms: int = 1000;
}

def now_ms -> int;

def iso(ms: int) -> str;

def err(status: int, code: str) -> Reply;

def ok(status: int, data: any) -> Reply;

def log(msg: str);

def data_dir -> str;

def read_setting(env_name: str, path: str) -> str;

def open_conn(busy_ms: int) -> sqlite3.Connection;

def db -> sqlite3.Connection;

def rdb -> sqlite3.Connection;

def slow_query(sql: str, params: tuple[any, ...]) -> list[any];

def checkpoint_due;

def checkpoint_early;

def big_seat_map(eid_text: str) -> bool;

def note_sold(event_id: int, seats: list[any]);

def is_busy(ex: Exception) -> bool;

def mark_loop_thread;

def migrate(c: sqlite3.Connection);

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

def is_sold_out(e: Event) -> bool;

def user_tickets(c: sqlite3.Connection | None, user_id: int, event_id: int, now: int) -> int;

def lookup_place(e: Event, user_id: int, fresh: bool) -> int;

def admitted_until(e: Event, user_id: int, pos: int) -> int;

def may_hold(e: Event, user_id: int) -> bool;

def place_of(e: Event, user_id: int, pos: int) -> Place;

def queue_join(user: User, eid_text: str) -> Reply;

def queue_state(user: User, eid_text: str) -> Reply;

def create_hold(user: User, eid_text: str, body: any) -> Reply;

def hold_seats(user: User, e: Event, v: Venue, body: dict[str, any]) -> Reply;

def hold_tickets(user: User, e: Event, body: dict[str, any]) -> Reply;

def order_json(
    e: Event | None,
    order_id: str,
    event_id: int,
    seats_json: str,
    qty: int,
    amount: int,
    created: int,
) -> dict[str, any];

def hold_status(status: str, pay_state: int, expires_at: int, now: int) -> str;

def get_hold(user: User, hold_id: str) -> Reply;

def release_hold(user: User, hold_id: str) -> Reply;

def end_hold(c: sqlite3.Connection, hold_id: str, event_id: int, qty: int, status: str);

def order_reply(c: sqlite3.Connection, order_id: str) -> Reply;

def claim_payment(user_id: int, hold_id: str, any_user: bool, lead_before: int) -> Reply;

def charge(reference: str, key: str, amount: int) -> tuple[str, str];

def finalize(hold_id: str, charge_id: str) -> Reply;

def settle_failed(hold_id: str, pay_state: int, retry_at: int) -> Reply;

def pay_and_settle(hold_id: str, amount: int) -> Reply;

def checkout(user: User, hold_id: str) -> Reply;

def my_orders(user: User) -> Reply;

def make_tickets(
    c: sqlite3.Connection,
    order_id: str,
    event_id: int,
    owner_id: int,
    seats: list[any],
    qty: int,
    face: int,
    now: int,
);

def backfill_tickets(c: sqlite3.Connection);

def my_tickets(user: User) -> Reply;

def create_listing(user: User, ticket_id: str, body: any) -> Reply;

def withdraw_listing(user: User, listing_id: str) -> Reply;

def event_listings(eid_text: str) -> Reply;

def claim_listing(user_id: int, listing_id: str, lead_before: int) -> Reply;

def finalize_resale(listing_id: str, buyer_id: int, charge_id: str) -> Reply;

def resale_failed(listing_id: str, buyer_id: int, pay_state: int, retry_at: int);

def resale_pay(listing_id: str, buyer_id: int, amount: int) -> Reply;

def buy_listing(user: User, listing_id: str) -> Reply;

def recover_listing(listing_id: str, buyer_id: int, since: int);

def expire_due -> int;

def admit_due;

def admit_one(eid: int);

def recover_one(hold_id: str, expires_at: int);

def recover_due;

def sweep_loop;

def ensure_sweeper;
