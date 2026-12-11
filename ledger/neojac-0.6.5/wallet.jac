obj Reply {
    has status: int,
        body: dict[str, any];
}

async def api_call(method: str, path: str, token: str, body: dict[str, any] | None) -> Reply;

def device_id -> str;

def to_cents(text: str) -> int;

def dollars(cents: int) -> str;

def new_key -> str;

def digits_of(currency: str) -> int;

def to_minor(text: str, digits: int) -> int;

def fmt_minor(n: int, digits: int) -> str;
