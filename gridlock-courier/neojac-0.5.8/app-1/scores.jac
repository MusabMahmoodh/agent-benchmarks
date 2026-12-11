import json;
import os;
import threading;
import time;
import urllib.request;
import from stdjac { Request, Response }

node Entry {
    has username: str,
        best: int = 0,
        seq: int = 0;
}

node Mine {
    has username: str = "",
        best: int = -1;
}

node Counter {
    has next: int = 1;
}

glob MAX_SCORE: int = 4500,
     scoring: threading.Lock = threading.Lock(),
     names: dict[str, str] = {};

def reply(status: int, data: dict[str, any]) -> Response;
def self_address -> str;
def caller_name(authorization: str) -> str;
def counter -> Counter;
def ranked -> list[Entry];

@restspec(method=HTTPMethod.POST, path="/api/score")
def:prot post_score(asked: Request) -> Response;

def:prot my_best -> int;

def:pub leaderboard -> list[Row];

@restspec(method=HTTPMethod.GET, path="/healthz", envelope=False)
def:pub healthz -> str;
