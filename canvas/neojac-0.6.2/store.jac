import sqlite3;
import os;
import json;

glob data_dir: str = os.environ.get("CANVAS_DATA", "data"),
     db: sqlite3.Connection = open_db(),
     queue: list[tuple[str, list[any]]] = [],
     shape_ops: dict[str, tuple[str, str, int, str]] = {};

def open_db -> sqlite3.Connection;

def flush_store;

def add_change(board: str, seq: int, data: str);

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
