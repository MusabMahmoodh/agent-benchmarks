import "./site.css";

glob token: str = "",
     me_name: str = "",
     board_id: str = "",
     shapes: dict[str, any] = {},
     els: dict[str, any] = {},
     held: dict[str, Hold] = {},
     peers: dict[str, Peer] = {},
     marks: int = 0,
     seq: int = 0,
     tool: str = "select",
     picked: str = "",
     ox: float = 0.0,
     oy: float = 0.0,
     ops: list[Op] = [],
     busy: bool = False,
     drag: Drag | None = None,
     source: any = None,
     ui: dict[str, any] = {},
     cursor_at: Point | None = None,
     cursor_timer: bool = False,
     repaint_due: bool = False,
     notes: dict[str, list[any]] = {},
     note_ids: dict[str, bool] = {},
     hist_open: bool = False,
     hist_pick: int = -1,
     hist_top: int = 0,
     hist_low: int = 0,
     online: bool = True,
     loaded: bool = False,
     gone: dict[str, bool] = {},
     my_build: str = "dev",
     new_build: str = "",
     build_seen: float = 0.0,
     last_input: float = 0.0,
     last_ok: float = 0.0,
     beat_at: float = 0.0,
     beat_busy: bool = False,
     fails: int = 0,
     stream_at: float = 0.0,
     save_due: bool = False,
     want_pick: str = "";

obj Point {
    has x: float,
        y: float;
}

obj Hold {
    has mark: int,
        x: float | None = None,
        y: float | None = None,
        w: float | None = None,
        h: float | None = None,
        text: str | None = None;
}

obj Drag {
    has sid: str,
        mode: str,
        mx: float,
        my: float,
        x: float,
        y: float,
        w: float,
        h: float,
        line: bool,
        mark: int,
        moved: bool = False,
        sent: float = 0.0;
}

obj Op {
    has method: str,
        path: str,
        body: dict[str, any] | None,
        sid: str,
        kind: str,
        mark: int = 0,
        key: str = "",
        sent: bool = False;
}

obj Peer {
    has el: any,
        x: float,
        y: float,
        at: float;
}

def make(tag: str, cls: str = "", testid: str = "", text: str = "") -> any;

def add(parent: any, child: any) -> any;

def say(message: str);

def request(method: str, path: str, body: any, done: Callable[[int, any], None], key: str = "");

def reason(status: int, data: any, fallback: str) -> str;

def keep_session(tok: str, name: str);

def clear_page -> any;

def header(top: any) -> any;

def account(bar: any);

def log_out;

def auth_form(top: any, kind: str, title: str, path: str, hint: str);

def show_auth;

def board_link(listing: any, bid: str, name: str);

def show_home;

def tool_button(bar: any, name: str, label: str);

def choose(name: str);

def show_board;

def load_board;

def stop_stream;

def open_stream;

def on_event(ev: any);

def take_shape(s: any);

def counted;

def sync_text;

def repaint;

def box_of(sid: str) -> list[float];

def paint(sid: str);

def place_handle;

def pick(sid: str);

def new_id -> str;

def enqueue(method: str, path: str, body: dict[str, any] | None, sid: str, kind: str, mark: int);

def settle(op: Op, status: int, data: any);

def away(status: int) -> bool;

def queue_changed;

def save_queue;

def load_queue;

def overlay_ops;

def hold_on(sid: str, k: Hold);

def show_status;

def went_offline;

def came_online;

def beat;

def tick;

def saw_build(name: str);

def reload_page;

def save_view;

def load_view;

def status_bar(top: any);

def export_png;

def draw_png(pics: dict[str, any]);

def draw_shape(g: any, sid: str, s: any, kind: str, pics: dict[str, any]);

def draw_words(g: any, words: str, kind: str, left: float, top: float, wide: float, tall: float);

def pump;

def base_path -> str;

def release(sid: str, mark: int);

def send_patch(sid: str, body: dict[str, any], mark: int);

def create_at(kind: str, x: float, y: float);

def place_new(body: dict[str, any]);

def side_panel(side: any);

def load_notes;

def take_note(c: any);

def show_notes;

def send_note;

def open_history;

def more_history;

def take_history(status: int, data: any, fresh: bool);

def hist_item(seq: int, kind: str, sid: str, first: bool);

def hist_mark;

def restore_picked;

def on_image(e: any);

def image_ready(iid: str, url: str);

def delete_picked;

def on_text_key(e: any);

def spot(e: any) -> Point;

def on_down(e: any);

def begin_drag(sid: str, mode: str, at: Point);

def drag_hold(d: Drag, at: Point) -> Hold;

def hold_body(k: Hold) -> dict[str, any];

def on_drag(e: any);

def end_drag;

def on_up(e: any);

def on_hover(e: any);

def move_cursor(at: Point);

def send_cursor;

def place_peer(p: Peer);

def peer_at(name: str, x: float, y: float);

def drop_idle_peers;

def on_wheel(e: any);

def on_key(e: any);

def show;

with entry {
    token = String(localStorage.getItem("canvas_token") or "");
    me_name = String(localStorage.getItem("canvas_user") or "");
    if token != "" {
        document.cookie = "canvas_token=" + token + "; path=/; max-age=31536000; SameSite=Strict";
    }
    tag: any = document.querySelector("meta[name=\"build-id\"]");
    if bool(tag) {
        my_build = String(tag.getAttribute("content") or "dev");
    }
    window.addEventListener("keydown", on_key);
    for name in ["mousemove", "mousedown", "keydown", "wheel"] {
        window.addEventListener(
            name, lambda (e: any) { last_input = float(Date.now()); }, {"passive": True}
        );
    }
    window.addEventListener(
        "offline",
        lambda (e: any) {
            if ui.get("canvas") is not None {
                went_offline();
            }
        },
    );
    window.addEventListener(
        "online",
        lambda (e: any) {
            if ui.get("canvas") is not None {
                beat();
            }
        },
    );
    window.addEventListener("pagehide", lambda (e: any) { save_queue(); });
    setInterval(lambda { tick(); }, 1000);
    window.addEventListener(
        "resize",
        lambda (e: any) {
            if ui.get("canvas") is not None {
                repaint();
            }
        },
    );
    setInterval(lambda { drop_idle_peers(); }, 5000);
    show();
}
