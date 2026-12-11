import json;
import os;
import re;
import time;
import hashlib;
import hmac;
import threading;
import from stdjac { Request, Response }

glob MAX_SCORE: int = 4500,
     ROUNDS: int = 120000,
     COOKIE: str = "gc_session",
     guard: threading.Lock = threading.Lock();

node Account {
    has username: str,
        key: str,
        salt: str,
        pwhash: str,
        rounds: int = 120000,
        best: int = -1,
        best_at: float = 0.0,
        best_seq: int = 0;
}

node Session {
    has token_hash: str,
        username: str,
        created: float = 0.0;
}

node Counter {
    has seq: int = 0;
}

def reply(status: int, payload: any, cookie: str = "") -> Response;

def fail(status: int, msg: str) -> Response;

def hash_password(password: str, salt: str, rounds: int) -> str;

def token_digest(token: str) -> str;

def read_body(asked: Request) -> dict[str, any] | None;

def find_account(username: str) -> Account | None;

def session_token(asked: Request) -> str;

def current_account(asked: Request) -> Account | None;

def open_session(account: Account) -> str;

def best_of(account: Account) -> int | None;

def account_view(account: Account) -> dict[str, any];

def credentials(asked: Request) -> tuple[str, str] | None;

@restspec(method=HTTPMethod.GET, path="/healthz", envelope=False)
def:pub healthz -> str;

@restspec(method=HTTPMethod.POST, path="/api/signup")
def:pub signup(asked: Request) -> Response;

@restspec(method=HTTPMethod.POST, path="/api/login")
def:pub login(asked: Request) -> Response;

@restspec(method=HTTPMethod.POST, path="/api/logout")
def:pub logout(asked: Request) -> Response;

@restspec(method=HTTPMethod.GET, path="/api/me")
def:pub me(asked: Request) -> Response;

@restspec(method=HTTPMethod.POST, path="/api/score")
def:pub score(asked: Request) -> Response;

@restspec(method=HTTPMethod.GET, path="/api/leaderboard")
def:pub leaderboard -> Response;
