import json;
import time;
import threading;
import sqlite3;
import hashlib;
import hmac;
import secrets;
import os;
import from collections { deque }
import from datetime { datetime, timezone }

obj User {
    has id: str,
        seq: int,
        username: str,
        email: str,
        role: str,
        pw: str,
        created_at: str;
}

obj Article {
    has id: str,
        seq: int,
        title: str,
        body: str,
        tags: list[str],
        words: set[str],
        created_at: str,
        updated_at: str;
}

obj Message {
    has id: str,
        author_id: str,
        role: str,
        text: str,
        created_at: str;
}

obj Ticket {
    has id: str,
        seq: int,
        subject: str,
        body: str,
        status: str,
        customer_id: str,
        assignee_id: str | None,
        created_at: str,
        updated_at: str,
        messages: list[Message] = [],
        draft_status: str = "pending",
        draft_text: str | None = None,
        draft_articles: list[str] = [],
        draft_error: str | None = None,
        summary: str = "";
}

obj Conflict(Exception) {}

glob PBKDF2_ROUNDS: int = 20000,
     mu: threading.RLock = threading.RLock(),
     dbmu: threading.Lock = threading.Lock(),
     db: sqlite3.Connection | None = None,
     admin_token: str = "",
     users: dict[str, User] = {},
     users_by_name: dict[str, str] = {},
     users_by_email: dict[str, str] = {},
     tokens: dict[str, str] = {},
     articles: dict[str, Article] = {},
     word_index: dict[str, set[str]] = {},
     tickets: dict[str, Ticket] = {},
     ticket_order: list[str] = [],
     tickets_by_customer: dict[str, list[str]] = {},
     next_user: int = 1,
     next_article: int = 1,
     next_ticket: int = 1,
     next_message: int = 1,
     last_ticket_time: float = 0.0,
     version: int = 0,
     inbox_cache: dict[int, tuple[int, bytes]] = {},
     upgrades: deque[tuple[str, str]] = deque(),
     upgrade_event: threading.Event = threading.Event();

def iso(t: float) -> str;

def now_iso -> str;

def token_hash(token: str) -> str;

def strong_hash(password: str) -> str;

def quick_hash(password: str) -> str;

def password_matches(password: str, kept: str) -> bool;

def run_sql(sql: str, params: list[any]);

def words_of(text: str) -> set[str];

def index_article(a: Article);

def unindex_article(a: Article);

def pick_articles(subject: str, body: str) -> list[Article];

def open_db(path: str);

def load_all;

def start(data_dir: str, admin_file: str);

def upgrade_loop;

def user_json(u: User) -> dict[str, any];

def user_for_token(token: str) -> User | None;

def new_session(u: User) -> str;

def end_session(token: str);

def add_user(username: str, email: str, role: str, pw: str) -> User;

def sign_up(username: str, email: str, password: str) -> User;

def check_login(username: str, password: str) -> User | None;

def add_users_bulk(entries: list[dict[str, str]]) -> int;

def user_by_email(email: str) -> User | None;

def customer_for_email(email: str) -> User;

def article_json(a: Article) -> dict[str, any];

def add_article(title: str, body: str, tags: list[str]) -> Article;

def change_article(aid: str, title: str | None, body: str | None, tags: list[str] | None) -> Article
    | None;

def drop_article(aid: str) -> bool;

def list_articles -> list[dict[str, any]];

def get_article(aid: str) -> Article | None;

def summary_of(t: Ticket) -> str;

def touch(t: Ticket, stamp: str);

def message_json(m: Message) -> dict[str, any];

def ticket_json(t: Ticket, with_draft: bool) -> dict[str, any];

def add_ticket(customer_id: str, subject: str, body: str) -> Ticket;

def get_ticket(tid: str) -> Ticket | None;

def list_tickets(customer_id: str | None, status: str, assignee: str, cap: int) -> bytes;

def add_message(t: Ticket, author: User, text: str) -> Message;

def send_draft(t: Ticket, author: User) -> Message | None;

def change_ticket(t: Ticket, status: str | None, set_assignee: bool, assignee_id: str | None);

def is_agent(uid: str) -> bool;

def set_draft_articles(t: Ticket, ids: list[str]);

def finish_draft(tid: str, ok: bool, text: str, error: str);

def pending_drafts -> list[str];
