import from "@jac/runtime" { __getLocalStorage, __setLocalStorage, __removeLocalStorage }

obj ApiResult {
    has status: int,
        data: any;
}

def saved_user -> str;

def saved_token -> str;

def save_session(token: str, username: str);

def clear_session;

def money(cents: int) -> str;

def explain(r: ApiResult) -> str;

async def call_api(method: str, path: str, body: any = None) -> ApiResult;
