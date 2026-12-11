import hashlib;
import hmac;
import json;
import secrets;
import threading;
import time;
import from stdjac { Request, Response }

glob lock: threading.Lock = threading.Lock();

glob ROUNDS: int = 60000;

glob MAX_SCORE: int = 4500;

node Account {
    has name: str,
        salt: str,
        digest: str,
        best: int = -1,
        best_at: float = 0.0,
        best_seq: int = 0;
}

node Session {
    has token: str,
        name: str;
}

node Counter {
    has seq: int = 0;
}

def reply(status: int, data: any) -> Response;

def refuse(status: int, message: str) -> Response;

def read_body(asked: Request) -> dict[str, any] | None;

def valid_name(name: str) -> bool;

def hash_password(password: str, salt: str) -> str;

def find_account(name: str) -> Account | None;

def caller(asked: Request) -> Account | None;

def open_session(name: str) -> str;

def next_seq -> int;

def me_data(a: Account) -> dict[str, any];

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
