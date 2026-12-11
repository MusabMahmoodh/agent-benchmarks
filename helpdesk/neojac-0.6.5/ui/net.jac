obj Result {
    has ok: bool,
        status: int,
        data: dict[str, any],
        text: str,
        error: str;
}

def saved_token -> str;

def keep_token(token: str);

def drop_token;

def text_of(value: any) -> str;

def when(stamp: any) -> str;

async def call(method: str, path: str, body: dict[str, any] | None = None) -> Result;

async def whoami -> dict[str, any];
