import json;
import from stdjac { Request, Response }

def respond(r: Reply) -> Response;

def bearer(asked: Request) -> str;

def parse_body(asked: Request) -> any;

def route(method: str, path: str, asked: Request) -> Reply;

def handle(method: str, path: str, asked: Request) -> Response;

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
