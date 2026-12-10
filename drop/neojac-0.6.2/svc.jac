import json;
import os;
import socket;
import selectors;
import queue;
import threading;
import time;
import from stdjac { Request, Response }

glob MAX_HEAD: int = 65536,
     MAX_BODY: int = 16777216,
     MAX_CONNS: int = 20000,
     MAX_WORKERS: int = 256,
     MAX_PAY_WORKERS: int = 1536,
     IDLE_S: float = 330.0,
     front_started: list[bool] = [],
     inner_port: list[int] = [0],
     helper_port: list[int] = [0],
     is_helper: list[bool] = [False],
     links: dict[int, Conn] = {},
     polls: list[selectors.DefaultSelector] = [],
     wakers: list[socket.socket] = [],
     jobs: queue.Queue[Job] = queue.Queue(),
     pay_jobs: queue.Queue[Job] = queue.Queue(),
     pay_pending: list[int] = [0],
     pay_workers: list[int] = [0],
     finished: list[Done] = [],
     finished_lock: threading.Lock = threading.Lock(),
     pending: list[int] = [0],
     workers: list[int] = [0],
     reasons: dict[int, str] = {
         200: "OK",
         201: "Created",
         204: "No Content",
         400: "Bad Request",
         401: "Unauthorized",
         402: "Payment Required",
         403: "Forbidden",
         404: "Not Found",
         409: "Conflict",
         410: "Gone",
         413: "Content Too Large",
         422: "Unprocessable Content",
         431: "Request Header Fields Too Large",
         503: "Service Unavailable",
     };

obj Conn {
    has sock: socket.socket,
        fd: int,
        chunks: list[bytes],
        size: int = 0,
        need: int = 0,
        out: bytes = b"",
        seen: float = 0.0,
        busy: bool = False,
        dead: bool = False,
        listed: bool = True,
        writing: bool = False,
        close_after: bool = False,
        continued: bool = False;
}

obj Job {
    has cn: Conn,
        relay: bool,
        method: str,
        target: str,
        token: str,
        headers: dict[str, str],
        body: bytes,
        keep: bool,
        pay: bool = False,
        heavy: bool = False;
}

obj Done {
    has cn: Conn,
        data: bytes,
        close: bool,
        pay: bool = False;
}

obj Chunked {
    has ready: bool,
        body: bytes = b"",
        end: int = 0;
}

def respond(r: Reply) -> Response;

def bearer(asked: Request) -> str;

def parse_body(raw: bytes) -> any;

def route(method: str, path: str, token: str, raw: bytes) -> Reply;

def answer(method: str, path: str, token: str, raw: bytes) -> Reply;

def handle(method: str, path: str, asked: Request) -> Response;

def ensure_front;

def front_loop(srv: socket.socket);

def accept_some(srv: socket.socket);

def on_event(cn: Conn, ev: int);

def drop(cn: Conn);

def send(cn: Conn, data: bytes, close: bool);

def flush(cn: Conn);

def reject(cn: Conn, r: Reply);

def dechunk(buf: bytes, start: int) -> Chunked;

def feed(cn: Conn);

def quick(method: str, path: str) -> bool;

def serve(cn: Conn, method: str, target: str, headers: dict[str, str], body: bytes, keep: bool);

def dispatch(job: Job);

def worker_loop(source: queue.Queue[Job]);

def finish_jobs;

def render(r: Reply, keep: bool, head_only: bool) -> bytes;

def relay(job: Job) -> bytes;

def ask_helper(job: Job) -> bytes;

def watch_parent(parent: int);

@schedule(interval=5.0)
def keep_sweeping;

@restspec(method=HTTPMethod.GET, path="/healthz")
def:pub healthz(asked: Request) -> Response;

@restspec(method=HTTPMethod.GET, path="/api/{rest...}")
def:pub api_get(asked: Request, rest: str) -> Response;

@restspec(method=HTTPMethod.POST, path="/api/{rest...}")
def:pub api_post(asked: Request, rest: str) -> Response;

@restspec(method=HTTPMethod.DELETE, path="/api/{rest...}")
def:pub api_delete(asked: Request, rest: str) -> Response;

@restspec(method=HTTPMethod.PUT, path="/api/{rest...}")
def:pub api_put(asked: Request, rest: str) -> Response;

@restspec(method=HTTPMethod.PATCH, path="/api/{rest...}")
def:pub api_patch(asked: Request, rest: str) -> Response;
