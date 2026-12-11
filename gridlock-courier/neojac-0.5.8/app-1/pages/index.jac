import from "@jac/runtime" {
    __getLocalStorage,
    RemoteError,
    sign_in_asks,
    sign_in_with,
    sign_out,
    signed_in_as,
}
import from js { js_global }

glob NAME_RULE: str = "^[A-Za-z0-9_]{3,20}$";

def seed_from_url -> int;
def name_ok(name: str) -> bool;

def:pub page -> JsxPage;
