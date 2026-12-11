import json;
import os;
import re;
import hashlib;
import hmac;
import secrets;
import sqlite3;
import threading;
import from datetime { datetime, timezone }
import from urllib.parse { parse_qs }
import from stdjac { Request, Response }

glob guard: threading.Lock = threading.Lock(),
     conn: sqlite3.Connection | None = None,
     admin_secret: str = "",
     name_rule: str = "^[a-z0-9_]{3,32}$",
     key_rule: str = "^[A-Za-z0-9_-]{8,64}$",
     reserved_names: list[str] = ["external", "fx", "admin"],
     max_amount: int = 1000000000000,
     hash_rounds: int = 60000;

obj ApiError(Exception) {
    has status: int,
        code: str;
}

obj Caller {
    has admin: bool,
        account_id: int,
        username: str;
}

obj Answer {
    has status: int,
        data: dict[str, any];
}

def now_iso -> str;
def reply(status: int, data: dict[str, any]) -> Response;
def fail(status: int, code: str) -> Response;
def db -> sqlite3.Connection;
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
def move_money(
    owner: str, key: str, shape: str, from_id: int, to_id: int, amount: int, currency: str
) -> Answer;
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
