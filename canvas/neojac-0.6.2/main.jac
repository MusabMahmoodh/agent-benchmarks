import socket;
import select;
import json;
import time;
import os;
import hashlib;
import hmac;
import secrets;
import re;
import signal;
import sys;

import from c {
    def prctl(option: i32, a: u64, b: u64, c: u64, d: u64) -> i32;
}

glob ep: select.epoll = select.epoll(),
     conns: dict[int, Conn] = {},
     boards: dict[str, Board] = {},
     users_by_name: dict[str, User] = {},
     users_by_id: dict[str, User] = {},
     tokens: dict[str, User] = {},
     quick: dict[str, User] = {},
     admin_token: str = "",
     admin: User = User(id="admin", name="admin"),
     files: dict[str, tuple[str, bytes]] = {},
     stopping: bool = False,
     build_id: str = "dev",
     pruned: float = 0.0,
     now: float = 0.0,
     name_re: re.Pattern = re.compile("[a-z0-9_]{3,32}"),
     max_body: int = 8 * 1024 * 1024,
     rounds: int = 20000,
     reasons: dict[int, str] = {
         200: "OK",
         201: "Created",
         204: "No Content",
         400: "Bad Request",
         401: "Unauthorized",
         403: "Forbidden",
         404: "Not Found",
         405: "Method Not Allowed",
         409: "Conflict",
         411: "Length Required",
         413: "Payload Too Large",
         415: "Unsupported Media Type",
         431: "Request Header Fields Too Large",
         500: "Internal Server Error",
     },
     ctypes: dict[str, str] = {
         ".html": "text/html; charset=utf-8",
         ".js": "text/javascript; charset=utf-8",
         ".mjs": "text/javascript; charset=utf-8",
         ".css": "text/css; charset=utf-8",
         ".json": "application/json",
         ".map": "application/json",
         ".svg": "image/svg+xml",
         ".png": "image/png",
         ".jpg": "image/jpeg",
         ".ico": "image/x-icon",
         ".txt": "text/plain; charset=utf-8",
     };

def small_pages;

def on_stop(sig: int, frame: any);

def sha(text: str) -> str;

def send(c: Conn, status: int, body: bytes, ctype: str, extra: str = "");

def send_json(c: Conn, status: int, text: str);

def fail(c: Conn, status: int, message: str);

def close_conn(c: Conn);

def flush_out(c: Conn);

def accept_all(srv: socket.socket);

def on_read(c: Conn);

def reject(c: Conn, status: int, message: str);

def read_head(c: Conn, end: int) -> bool;

def process(c: Conn);

def bearer(r: Req, cookie: bool = False) -> User | None;

def body_of(r: Req) -> dict[str, any];

def user_json(u: User) -> str;

def new_session(u: User) -> str;

def keep_user(u: User);

def signup(c: Conn, r: Req);

def login(c: Conn, r: Req);

def logout(c: Conn, r: Req);

def admin_users(c: Conn, r: Req, u: User);

def find_board(bid: str) -> Board | None;

def create_board(c: Conn, r: Req, u: User);

def my_boards(c: Conn, u: User);

def whole_board(c: Conn, b: Board);

def query_int(query: str, key: str) -> int | None;

def board_at(c: Conn, b: Board, seq: int);

def board_history(c: Conn, r: Req, b: Board);

def restore(c: Conn, r: Req, b: Board, u: User, key: str);

def all_comments(c: Conn, b: Board);

def upload_image(c: Conn, r: Req, b: Board);

def serve_image(c: Conn, r: Req);

def query_value(query: str, key: str) -> str | None;

def open_stream(c: Conn, r: Req, b: Board, u: User);

def move_cursor(c: Conn, r: Req, b: Board, u: User);

def finish(c: Conn, o: Outcome);

def finish_op(c: Conn, o: Outcome, key: str);

def repeated(c: Conn, r: Req, b: Board, seg: list[str]);

def board_route(c: Conn, r: Req, u: User, seg: list[str]);

def route(c: Conn, r: Req);

def static_file(c: Conn, r: Req);

def load_files(top: str, under: str);

def housekeeping;

def serve;

with entry {
    small_pages();
    signal.signal(signal.SIGTERM, on_stop);
    signal.signal(signal.SIGINT, on_stop);
    signal.signal(signal.SIGPIPE, signal.SIG_IGN);
    token_file = os.environ.get("CANVAS_ADMIN_TOKEN_FILE", "/work/ADMIN_TOKEN");
    if os.path.exists(token_file) {
        with open(token_file, "r") as fh {
            admin_token = fh.read().strip();
        }
    }
    for u in load_users() {
        keep_user(u);
    }
    for (h, uid) in load_tokens() {
        owner = users_by_id.get(uid);
        if owner is not None {
            tokens[h] = owner;
        }
    }
    for iid in load_image_ids() {
        images[iid] = True;
    }
    load_ops();
    load_files(os.environ.get("CANVAS_SITE", "site"), "/");
    named = files.get("/build.txt");
    if named is not None {
        build_id = named[1].decode("utf-8").strip() or "dev";
    }
    serve();
}
