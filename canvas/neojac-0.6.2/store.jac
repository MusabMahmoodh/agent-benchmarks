import sqlite3;
import os;
import json;
import time;

glob data_dir: str = os.environ.get("CANVAS_DATA", "data"),
     db: sqlite3.Connection = open_db(),
     queue: list[tuple[str, list[any]]] = [],
     shape_ops: dict[str, tuple[str, str, int, str]] = {},
     applied: dict[str, float] = {};

def open_db -> sqlite3.Connection;

def flush_store;

def migrate(conn: sqlite3.Connection);

def add_change(board: str, seq: int, data: str, sid: str, kind: str, who: str);

def history(bid: str, limit: int, before: int) -> list[tuple[int, str, str, str, float]];

def shapes_at(bid: str, seq: int) -> list[str];

def last_version(bid: str, sid: str) -> int;

def add_comment(bid: str, c: Comment, at: float);

def drop_comments(bid: str, sid: str);

def add_image(iid: str, bid: str, ctype: str, data: bytes);

def load_image(iid: str) -> tuple[str, bytes] | None;

def load_image_ids -> list[str];

def put_shape(board: str, s: Shape);

def drop_shape(board: str, sid: str);

def add_user(u: User);

def add_token(hash: str, uid: str);

def drop_token(hash: str);

def add_board(b: Board);

def load_users -> list[User];

def load_tokens -> list[tuple[str, str]];

def list_boards(owner: str) -> list[tuple[str, str]];

def load_board(bid: str) -> Board | None;

def changes_since(bid: str, since: int) -> list[str];

def load_ops;

def seen_op(key: str) -> bool;

def keep_op(key: str);

def prune_ops;
