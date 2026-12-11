import from js { JsNull }

obj Row {
    has username: str,
        score: int;
}

obj Reply {
    has status: int,
        data: any;
}

def get_token -> str;

def set_token(t: str);

async def call_api(method: str, path: str, payload: any) -> Reply;

def error_text(r: Reply, fallback: str) -> str;

async def api_signup(name: str, password: str) -> Reply;

async def api_login(name: str, password: str) -> Reply;

async def api_logout;

async def api_me -> Reply;

async def api_score(n: any) -> int;

async def api_board -> list[Row];

def best_text(v: any) -> str;

def read_seed -> int;
