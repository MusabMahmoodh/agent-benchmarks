import json;
import hmac;
import from urllib.parse { parse_qs }
import from stdjac { Request, Response }

obj Refusal(Exception) {
    has status: int = 400,
        reason: str = "";
}

obj Caller {
    has admin: bool = False,
        user: store.User | None = None,
        token: str = "";
}

glob STATUSES: list[str] = ["open", "pending", "resolved"],
     TOPICS: list[str] = ["billing", "technical", "account", "other"],
     PRIORITIES: list[str] = ["low", "normal", "high"];

def refuse(status: int, reason: str) -> Refusal;

def send(status: int, data: any) -> Response;

def send_raw(status: int, body: bytes) -> Response;

def fail(status: int, reason: str) -> Response;

def bearer(asked: Request) -> str;

def is_admin_token(token: str) -> bool;

def who(asked: Request) -> Caller;

def agent_only(c: Caller);

def acting_agent(c: Caller) -> store.User;

def fields_of(asked: Request) -> dict[str, any];

def text_field(given: dict[str, any], name: str, least: int, most: int) -> str;

def tags_field(given: dict[str, any]) -> list[str];

def good_username(name: str) -> bool;

def good_email(address: str) -> bool;

def session(status: int, u: store.User) -> Response;

def signup(asked: Request) -> Response;

def login(asked: Request) -> Response;

def me(c: Caller) -> Response;

def logout(c: Caller) -> Response;

def admin_users(c: Caller, asked: Request) -> Response;

def create_article(asked: Request) -> Response;

def patch_article(aid: str, asked: Request) -> Response;

def articles(c: Caller, method: str, parts: list[str], asked: Request) -> Response;

def choice_field(given: dict[str, any], name: str, allowed: list[str], otherwise: str) -> str;

def open_ticket(
    customer: store.User, subject: str, body: str, topic: str, priority: str, with_draft: bool
) -> Response;

def create_ticket(c: Caller, asked: Request) -> Response;

def list_tickets(c: Caller, asked: Request) -> Response;

def ticket_for(c: Caller, tid: str) -> store.Ticket;

def sees_draft(c: Caller) -> bool;

def patch_ticket(c: Caller, tid: str, asked: Request) -> Response;

def post_message(c: Caller, tid: str, asked: Request) -> Response;

def send_draft(c: Caller, tid: str) -> Response;

def redraft(c: Caller, tid: str) -> Response;

def rate(c: Caller, tid: str, asked: Request) -> Response;

def tickets(c: Caller, method: str, parts: list[str], asked: Request) -> Response;

def sender_of(text: str) -> str;

def inbound_email(asked: Request) -> Response;

def agents(c: Caller, method: str, parts: list[str], asked: Request) -> Response;

def settings(method: str, asked: Request) -> Response;

def route(method: str, rest: str, asked: Request) -> Response;

def answer(method: str, rest: str, asked: Request) -> Response;

@restspec(method=HTTPMethod.GET, path="/healthz")
def:pub healthz(asked: Request) -> Response;

@restspec(method=HTTPMethod.GET, path="/api/{rest...}")
def:pub api_get(asked: Request, rest: str) -> Response;

@restspec(method=HTTPMethod.POST, path="/api/{rest...}")
def:pub api_post(asked: Request, rest: str) -> Response;

@restspec(method=HTTPMethod.PATCH, path="/api/{rest...}")
def:pub api_patch(asked: Request, rest: str) -> Response;

@restspec(method=HTTPMethod.PUT, path="/api/{rest...}")
def:pub api_put(asked: Request, rest: str) -> Response;

@restspec(method=HTTPMethod.DELETE, path="/api/{rest...}")
def:pub api_delete(asked: Request, rest: str) -> Response;
