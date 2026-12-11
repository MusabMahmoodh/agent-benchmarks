import json;
import os;
import re;
import hashlib;
import hmac;
import secrets;
import sqlite3;
import threading;
import time;
import socket;
import selectors;
import from datetime { datetime, timezone, timedelta }
import from decimal { Decimal, localcontext, ROUND_FLOOR }
import from urllib.parse { parse_qs }
import from stdjac { Request, Response }

glob guard: threading.Lock = threading.Lock(),
     conn: sqlite3.Connection | None = None,
     admin_secret: str = "",
     name_rule: str = "^[a-z0-9_]{3,32}$",
     key_rule: str = "^[A-Za-z0-9_-]{8,64}$",
     reserved_names: list[str] = ["external", "fx", "admin"],
     max_amount: int = 1000000000000,
     hash_rounds: int = 60000,
     currencies: list[str] = ["USD", "EUR", "GBP", "JPY"],
     minor_digits: dict[str, int] = {"USD": 2, "EUR": 2, "GBP": 2, "JPY": 0},
     quote_ttl_ms: int = 10000,
     rate_rule: str = "^[0-9]{1,12}(\\.[0-9]{1,8})?$",
     system_ids: set[int] = set(),
     callers: dict[str, tuple[int, str]] = {},
     named: dict[str, tuple[int, str, int]] = {},
     batch_queue: list[Slot] = [],
     batch_cond: threading.Condition = threading.Condition(),
     batchers: int = 0,
     rules_cache: dict[str, any] = {},
     batch_clock: list[str] = ["", ""],
     batch_seq: list[int] = [0];

obj ApiError(Exception) {
    has status: int,
        code: str,
        rule: str = "";
}

obj Caller {
    has admin: bool,
        account_id: int,
        username: str;
}

obj Slot {
    has op: dict[str, any],
        done: threading.Event,
        result: dict[str, any] = {};
}

obj Answer {
    has status: int,
        data: dict[str, any];
}

def now_iso -> str;
def reply(status: int, data: dict[str, any]) -> Response;
def fail(status: int, code: str) -> Response;
def db -> sqlite3.Connection;
def begin_write(c: sqlite3.Connection);
def new_tid -> str;
def batch_when -> str;
def batch_tid -> str;
def bump(c: sqlite3.Connection, account_id: int, currency: str, amount: int) -> int;
def two_entries(
    c: sqlite3.Connection,
    tid: str,
    a_id: int,
    b_id: int,
    currency: str,
    amount: int,
    a_after: int,
    b_after: int,
    at: str
);
def checkpoint_loop;
def open_db -> sqlite3.Connection;
def admin_token -> str;
def token_digest(token: str) -> str;
def hash_password(password: str) -> str;
def password_matches(password: str, stored: str) -> bool;
def read_body(asked: Request) -> dict[str, any];
def read_query(asked: Request) -> dict[str, str];
def need_str(body: dict[str, any], field: str) -> str;
def need_amount(body: dict[str, any]) -> int;
def need_currency(body: dict[str, any]) -> str;
def need_key(body: dict[str, any]) -> str;
def page_limit(query: dict[str, str], fallback: int, most: int) -> int;
def page_cursor(query: dict[str, str], name: str) -> int | None;
def who(asked: Request) -> Caller | None;
def need_caller(asked: Request) -> Caller;
def need_admin(asked: Request) -> Caller;
def new_session(account_id: int) -> str;
def user_view(account_id: int, username: str) -> dict[str, any];
def balance_of(account_id: int) -> int;
def transfer_view(row: any) -> dict[str, any];
def entry_view(row: any) -> dict[str, any];
def account_by_name(username: str) -> any;
def remembered(owner: str, key: str, shape: str) -> Answer | None;
def zero_balances -> dict[str, int];
def balances_of(account_id: int) -> dict[str, int];
def apply_leg(
    c: sqlite3.Connection,
    tid: str,
    account_id: int,
    currency: str,
    amount: int,
    counterparty_id: int,
    at: str
) -> int;
def transfer_sql -> str;
def load_transfer(c: sqlite3.Connection, id: str) -> any;
def need_at(body: dict[str, any]) -> str | None;
def to_utc_iso(moment: datetime) -> str;
def now_ms -> int;
def exchange_receive(amount: int, rate: str, from_cur: str, to_cur: str) -> int;
def move_money(
    owner: str,
    key: str,
    shape: str,
    from_id: int,
    to_id: int,
    amount: int,
    currency: str,
    at: str | None
) -> Answer;
def exchange_money(
    caller_: Caller,
    key: str,
    shape: str,
    to: str,
    amount: int,
    currency: str,
    quote_id: str,
    device: str | None
) -> Answer;
def run_reconciliation -> dict[str, any];
def need_device(asked: Request) -> str | None;
def fraud_rules(c: sqlite3.Connection) -> dict[str, any];
def screen(
    c: sqlite3.Connection, from_id: int, amount: int, device: str | None
) -> bool;
def balance_in(c: sqlite3.Connection, account_id: int, currency: str) -> int;
def know_device(c: sqlite3.Connection, account_id: int, device: str | None);
def send_money(
    caller_: Caller,
    key: str,
    shape: str,
    to_id: int,
    to_name: str,
    amount: int,
    currency: str,
    device: str | None
) -> Answer;
def op_deposit(c: sqlite3.Connection, op: dict[str, any]) -> Answer;
def op_transfer(c: sqlite3.Connection, op: dict[str, any]) -> Answer;
def op_exchange(c: sqlite3.Connection, op: dict[str, any]) -> Answer;
def op_quote(c: sqlite3.Connection, op: dict[str, any]) -> Answer;
def run_op(c: sqlite3.Connection, op: dict[str, any]) -> Answer;
def run_ops(ops: list[dict[str, any]]) -> list[dict[str, any]];
def internal_secret -> str;
def outcome(result: dict[str, any]) -> Answer;
def submit(op: dict[str, any]) -> Answer;
def recv_exact(sock: socket.socket, n: int) -> bytes;
def frame(data: dict[str, any]) -> bytes;
def send_batch(sock: socket.socket, body: bytes) -> list[dict[str, any]];
def batch_loop;
def start_writer;
def writer_loop(srv: socket.socket);
def held_list(sender_id: int) -> list[dict[str, any]];
def do_fraud_put(asked: Request) -> Response;
def do_fraud_get(asked: Request) -> Response;
def do_held(asked: Request) -> Response;
def do_my_held(asked: Request) -> Response;
def do_approve(asked: Request, id: str) -> Response;
def do_reject(asked: Request, id: str) -> Response;
def do_rates(asked: Request) -> Response;
def do_quote(asked: Request) -> Response;
def do_statement(asked: Request, month: str) -> Response;
def do_reverse(asked: Request, id: str) -> Response;
def do_recon_run(asked: Request) -> Response;
def do_recon_get(asked: Request) -> Response;
def do_signup(asked: Request) -> Response;
def do_login(asked: Request) -> Response;
def do_me(asked: Request) -> Response;
def do_my_entries(asked: Request) -> Response;
def do_transfer(asked: Request) -> Response;
def do_get_transfer(asked: Request, id: str) -> Response;
def do_admin_users(asked: Request) -> Response;
def do_deposit(asked: Request) -> Response;
def do_admin_accounts(asked: Request) -> Response;
def do_admin_entries(asked: Request) -> Response;
def route(asked: Request, rest: str) -> Response;
def answer(asked: Request, rest: str) -> Response;

@schedule(interval=30.0)
def reconcile_tick;

@restspec(method=HTTPMethod.GET, path="/healthz")
def:pub healthz(asked: Request) -> Response;

@restspec(method=HTTPMethod.GET, path="/api/{rest...}")
def:pub api_get(asked: Request, rest: str) -> Response;

@restspec(method=HTTPMethod.POST, path="/api/{rest...}")
def:pub api_post(asked: Request, rest: str) -> Response;

@restspec(method=HTTPMethod.PUT, path="/api/{rest...}")
def:pub api_put(asked: Request, rest: str) -> Response;

@restspec(method=HTTPMethod.PATCH, path="/api/{rest...}")
def:pub api_patch(asked: Request, rest: str) -> Response;

@restspec(method=HTTPMethod.DELETE, path="/api/{rest...}")
def:pub api_delete(asked: Request, rest: str) -> Response;
