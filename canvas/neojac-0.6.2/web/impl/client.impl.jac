impl make(tag: str, cls: str = "", testid: str = "", text: str = "") -> any {
    e: any = document.createElement(tag);
    if cls != "" {
        e.className = cls;
    }
    if testid != "" {
        e.setAttribute("data-testid", testid);
    }
    if text != "" {
        e.textContent = text;
    }
    return e;
}

impl add(parent: any, child: any) -> any {
    parent.appendChild(child);
    return child;
}

impl say(message: str) {
    box: any = ui.get("error");
    if box is not None {
        box.textContent = message;
    }
}

impl request(method: str, path: str, body: any, done: Callable[[int, any], None], key: str = "") {
    headers: dict[str, str] = {};
    if token != "" {
        headers["Authorization"] = "Bearer " + token;
    }
    if key != "" {
        headers["X-Op-Key"] = key;
    }
    opts: dict[str, any] = {"method": method, "headers": headers};
    if body is not None {
        headers["Content-Type"] = "application/json";
        opts["body"] = JSON.stringify(body);
    }
    fetch(path, opts).then(
        lambda (r: any) -> any {
            return r.text().then(
                lambda (t: any) {
                    data: any = None;
                    if t {
                        try {
                            data = JSON.parse(t);
                        } except Exception {
                            data = None;
                        }
                    }
                    if not away(int(r.status)) {
                        last_ok = float(Date.now());
                    }
                    done(int(r.status), data);
                },
            );
        },
        lambda (e: any) { done(0, None); },
    );
}

impl reason(status: int, data: any, fallback: str) -> str {
    if status == 0 {
        return "The server cannot be reached.";
    }
    if data is not None and data.error {
        return String(data.error);
    }
    return fallback + " (" + String(status) + ")";
}

impl keep_session(tok: str, name: str) {
    token = tok;
    me_name = name;
    if tok == "" {
        localStorage.removeItem("canvas_token");
        localStorage.removeItem("canvas_user");
        document.cookie = "canvas_token=; path=/; max-age=0; SameSite=Strict";
    } else {
        localStorage.setItem("canvas_token", tok);
        localStorage.setItem("canvas_user", name);
        document.cookie = "canvas_token=" + tok + "; path=/; max-age=31536000; SameSite=Strict";
    }
}

impl clear_page -> any {
    stop_stream();
    top: any = document.getElementById("root");
    top.textContent = "";
    ui = {};
    return top;
}

impl header(top: any) -> any {
    bar = add(top, make("div", "bar"));
    brand = add(bar, make("a", "brand", "", "Canvas"));
    brand.setAttribute("href", "/");
    return bar;
}

impl account(bar: any) {
    add(bar, make("span", "who", "current-user", me_name));
    out = add(bar, make("button", "", "logout", "Log out"));
    out.addEventListener("click", lambda (e: any) { log_out(); });
}

impl log_out {
    old = token;
    keep_session("", "");
    fetch("/api/logout", {"method": "POST", "headers": {"Authorization": "Bearer " + old}}).catch(
        lambda (e: any) {}
    );
    show();
}

impl auth_form(top: any, kind: str, title: str, path: str, hint: str) {
    card = add(top, make("form", "card"));
    add(card, make("h2", "", "", title));
    name = add(card, make("input", "", kind + "-username"));
    name.setAttribute("placeholder", "username");
    name.setAttribute("autocomplete", "username");
    pw = add(card, make("input", "", kind + "-password"));
    pw.setAttribute("placeholder", "password");
    pw.setAttribute("type", "password");
    pw.setAttribute("autocomplete", "new-password" if kind == "signup" else "current-password");
    go = add(card, make("button", "on", kind + "-submit", title));
    go.setAttribute("type", "submit");
    add(card, make("div", "muted", "", hint));
    card.addEventListener(
        "submit",
        lambda (e: any) {
            e.preventDefault();
            request(
                "POST",
                path,
                {"username": String(name.value), "password": String(pw.value)},
                lambda (status: int, data: any) {
                    if (status == 200 or status == 201) and data is not None {
                        keep_session(String(data.token), String(data.user.username));
                        show();
                    } else {
                        say(reason(status, data, title + " failed"));
                    }
                },
            );
        },
    );
}

impl show_auth {
    top = clear_page();
    header(top);
    ui["error"] = add(top, make("div", "error", "error"));
    forms = add(top, make("div", "auth"));
    auth_form(forms, "login", "Log in", "/api/login", "Use the name and password of your account.");
    auth_form(
        forms,
        "signup",
        "Sign up",
        "/api/signup",
        "3 to 32 of a-z, 0-9 and _; a password of 8 or more.",
    );
}

impl board_link(listing: any, bid: str, name: str) {
    item = add(listing, make("a", "", "board-item", name));
    item.setAttribute("href", "/boards/" + bid);
}

impl show_home {
    top = clear_page();
    bar = header(top);
    add(bar, make("span", "grow"));
    account(bar);
    ui["error"] = add(top, make("div", "error", "error"));
    home = add(top, make("div", "home"));
    fresh = add(home, make("form", "new"));
    name = add(fresh, make("input", "", "new-board-name"));
    name.setAttribute("placeholder", "Name of a new board");
    name.setAttribute("maxlength", "100");
    go = add(fresh, make("button", "on", "new-board-submit", "Create board"));
    go.setAttribute("type", "submit");
    listing = add(home, make("div", "boards", "board-list"));
    fresh.addEventListener(
        "submit",
        lambda (e: any) {
            e.preventDefault();
            request(
                "POST",
                "/api/boards",
                {"name": String(name.value)},
                lambda (status: int, data: any) {
                    if status == 201 and data is not None {
                        say("");
                        name.value = "";
                        board_link(listing, String(data.id), String(data.name));
                    } else {
                        say(reason(status, data, "The board was not created"));
                    }
                },
            );
        },
    );
    request(
        "GET",
        "/api/boards",
        None,
        lambda (status: int, data: any) {
            if status == 200 and data is not None {
                for b in data.boards {
                    board_link(listing, String(b.id), String(b.name));
                }
            } elif status == 401 {
                keep_session("", "");
                show();
            } else {
                say(reason(status, data, "The boards could not be loaded"));
            }
        },
    );
}

impl tool_button(bar: any, name: str, label: str) {
    b = add(bar, make("button", "", "tool-" + name, label));
    b.addEventListener("click", lambda (e: any) { choose(name); });
    ui["tool-" + name] = b;
}

impl choose(name: str) {
    tool = name;
    for t in ["select", "rect", "ellipse", "sticky", "line", "frame"] {
        b: any = ui.get("tool-" + t);
        if b is not None {
            b.className = "on" if t == name else "";
        }
    }
    canvas: any = ui.get("canvas");
    if canvas is not None {
        canvas.className = "canvas" if name == "select" else "canvas placing";
    }
}

impl show_board {
    top = clear_page();
    shapes = {};
    els = {};
    held = {};
    peers = {};
    ops = [];
    busy = False;
    drag = None;
    seq = 0;
    picked = "";
    ox = 0.0;
    oy = 0.0;
    notes = {};
    note_ids = {};
    hist_open = False;
    hist_pick = -1;
    hist_top = 0;
    hist_low = 0;
    online = True;
    loaded = False;
    gone = {};
    fails = 0;
    beat_at = 0.0;
    last_ok = float(Date.now());
    load_view();
    load_queue();
    bar = header(top);
    tool_button(bar, "select", "Select");
    tool_button(bar, "rect", "Rectangle");
    tool_button(bar, "ellipse", "Ellipse");
    tool_button(bar, "sticky", "Sticky");
    tool_button(bar, "line", "Line");
    tool_button(bar, "frame", "Frame");
    text = add(bar, make("input", "", "text-input"));
    text.setAttribute("placeholder", "Text of the selected shape");
    text.addEventListener("keydown", on_text_key);
    ui["text"] = text;
    remover = add(bar, make("button", "", "delete-selected", "Delete"));
    remover.addEventListener("click", lambda (e: any) { delete_picked(); });
    add(bar, make("span", "muted", "", "Shapes:"));
    ui["count"] = add(bar, make("span", "", "shape-count", "0"));
    ui["title"] = add(bar, make("span", "muted"));
    add(bar, make("span", "grow"));
    account(bar);
    ui["error"] = add(top, make("div", "error", "error"));
    main = add(top, make("div", "main"));
    canvas = add(main, make("div", "canvas", "canvas"));
    side_panel(add(main, make("div", "side")));
    ui["canvas"] = canvas;
    ui["layer"] = add(canvas, make("div", "layer"));
    canvas.addEventListener("mousedown", on_down);
    canvas.addEventListener("mousemove", on_hover);
    canvas.addEventListener("wheel", on_wheel, {"passive": False});
    status_bar(top);
    choose("select");
    queue_changed();
    load_board();
    pump();
}

impl load_board {
    wanted = board_id;
    request(
        "GET",
        "/api/boards/" + wanted,
        None,
        lambda (status: int, data: any) {
            if wanted != board_id or ui.get("canvas") is None {
                return;
            }
            if status == 200 and data is not None {
                shapes = {};
                for s in data.shapes {
                    shapes[String(s.id)] = s;
                }
                seq = int(data.seq);
                loaded = True;
                overlay_ops();
                title: any = ui.get("title");
                title.textContent = String(data.name);
                document.title = String(data.name) + " - Canvas";
                repaint();
                if want_pick != "" and want_pick in shapes {
                    pick(want_pick);
                }
                want_pick = "";
                came_online();
                open_stream();
                load_notes();
                if hist_open {
                    open_history();
                }
            } elif status == 401 {
                keep_session("", "");
                show();
            } elif status == 404 {
                say("There is no such board.");
            } else {
                say(reason(status, data, "The board could not be loaded"));
                if away(status) {
                    went_offline();
                }
                setTimeout(lambda { load_board(); }, 1500);
            }
        },
    );
}

impl stop_stream {
    if source is not None {
        source.close();
        source = None;
    }
}

impl open_stream {
    stop_stream();
    wanted = board_id;
    stream_at = float(Date.now());
    es: any = Reflect.construct(
        EventSource, ["/api/boards/" + wanted + "/events?since=" + String(seq)]
    );
    source = es;
    es.onmessage = lambda (e: any) {
        if source is es {
            on_event(JSON.parse(e.data));
        }
    };
    es.onerror = lambda (e: any) {
        if source is es {
            es.close();
            source = None;
            beat();
        }
    };
}

impl on_event(ev: any) {
    kind = String(ev.kind);
    last_ok = float(Date.now());
    if kind == "hello" {
        if ev.build {
            saw_build(String(ev.build));
        }
    } elif kind == "shape" {
        if int(ev.seq) > seq {
            seq = int(ev.seq);
        }
        take_shape(ev.shape);
        if hist_open and int(ev.seq) > hist_top {
            hist_item(int(ev.seq), "shape", String(ev.shape.id), True);
        }
    } elif kind == "comment" {
        take_note(ev.comment);
    } elif kind == "delete" {
        if int(ev.seq) > seq {
            seq = int(ev.seq);
        }
        sid = String(ev.id);
        if hist_open and int(ev.seq) > hist_top {
            hist_item(int(ev.seq), "delete", sid, True);
        }
        if sid in notes {
            del notes[sid];
        }
        if sid in held {
            del held[sid];
        }
        if sid in shapes {
            del shapes[sid];
            paint(sid);
            counted();
        }
    } elif kind == "cursor" {
        peer_at(String(ev.username), float(ev.x), float(ev.y));
    }
}

impl take_shape(s: any) {
    sid = String(s.id);
    if sid in gone {
        return;
    }
    old: any = shapes.get(sid);
    if old is not None and int(old.version) >= int(s.version) {
        return;
    }
    shapes[sid] = s;
    paint(sid);
    if old is None {
        counted();
    }
    if sid == picked {
        sync_text();
    }
}

impl counted {
    c: any = ui.get("count");
    if c is not None {
        c.textContent = String(len(shapes));
    }
}

impl sync_text {
    box: any = ui.get("text");
    if box is None or document.activeElement is box {
        return;
    }
    s: any = shapes.get(picked);
    box.value = "" if s is None else String(s.text);
}

impl repaint {
    repaint_due = False;
    for sid in list(els.keys()) {
        if sid not in shapes {
            paint(sid);
        }
    }
    for sid in shapes {
        paint(sid);
    }
    layer: any = ui.get("layer");
    if layer is not None {
        layer.style.transform = "translate(" + String(-ox) + "px," + String(-oy) + "px)";
    }
    for name in peers {
        place_peer(peers[name]);
    }
    counted();
    place_handle();
}

impl box_of(sid: str) -> list[float] {
    s: any = shapes.get(sid);
    x = float(s.x);
    y = float(s.y);
    w = float(s.w);
    h = float(s.h);
    k = held.get(sid);
    if k is not None {
        if k.x is not None {
            x = k.x;
        }
        if k.y is not None {
            y = k.y;
        }
        if k.w is not None {
            w = k.w;
        }
        if k.h is not None {
            h = k.h;
        }
    }
    return [x, y, w, h];
}

impl paint(sid: str) {
    s: any = shapes.get(sid);
    e: any = els.get(sid);
    canvas: any = ui.get("canvas");
    if canvas is None {
        return;
    }
    if s is None {
        if e is not None {
            e.remove();
            del els[sid];
        }
        if sid == picked {
            pick("");
        }
        return;
    }
    box = box_of(sid);
    x = box[0];
    y = box[1];
    w = box[2];
    hh = box[3];
    left = min(x, x + w);
    top = min(y, y + hh);
    wide = abs(w);
    tall = abs(hh);
    kind = String(s["type"]);
    seen = left + wide >= ox - 300
        and top + tall >= oy - 300
        and left <= ox + float(canvas.clientWidth) + 300
        and top <= oy + float(canvas.clientHeight) + 300;
    if not seen and sid != picked {
        if e is not None {
            e.remove();
            del els[sid];
        }
        return;
    }
    if e is None {
        e = make("div", "shape " + kind, "shape");
        e.setAttribute("data-shape-id", sid);
        e.setAttribute("data-type", kind);
        if kind == "line" {
            add(e, make("div", "stroke"));
        } elif kind == "image" {
            pic = add(e, make("img"));
            pic.setAttribute("draggable", "false");
            pic.setAttribute("alt", "");
        }
        add(e, make("span", "label"));
        els[sid] = e;
        layer: any = ui.get("layer");
        layer.appendChild(e);
    }
    e.setAttribute("data-x", String(x));
    e.setAttribute("data-y", String(y));
    e.setAttribute("data-w", String(w));
    e.setAttribute("data-h", String(hh));
    e.setAttribute("data-version", String(s.version));
    e.setAttribute("data-selected", "true" if sid == picked else "false");
    e.className = "shape " + kind + (" sel" if sid == picked else "");
    st: any = e.style;
    st.left = String(left) + "px";
    st.top = String(top) + "px";
    st.width = String(max(wide, 1.0)) + "px";
    st.height = String(max(tall, 1.0)) + "px";
    color = String(s.color);
    if kind == "line" {
        stroke: any = e.firstChild;
        ss: any = stroke.style;
        ss.left = String(x - left) + "px";
        ss.top = String(y - top - 1.5) + "px";
        ss.width = String(Math.hypot(w, hh)) + "px";
        ss.transform = "rotate(" + String(Math.atan2(hh, w)) + "rad)";
        ss.background = color;
    } elif kind == "frame" {
        st.background = color + "22";
    } elif kind == "image" {
        img: any = e.firstChild;
        src = "/images/" + String(s.imageId);
        if img.getAttribute("src") != src {
            img.setAttribute("src", src);
        }
    } else {
        st.background = color;
    }
    label: any = e.lastChild;
    words = String(s.text);
    k = held.get(sid);
    if k is not None {
        t = k.text;
        if t is not None {
            words = t;
        }
    }
    if label.textContent != words {
        label.textContent = words;
    }
    if sid == picked {
        place_handle();
    }
}

impl place_handle {
    canvas: any = ui.get("canvas");
    if canvas is None {
        return;
    }
    knob: any = ui.get("handle");
    s: any = shapes.get(picked);
    if s is None {
        if knob is not None {
            knob.remove();
            del ui["handle"];
        }
        return;
    }
    if knob is None {
        knob = make("div", "handle", "resize-handle");
        ui["handle"] = knob;
        layer: any = ui.get("layer");
        layer.appendChild(knob);
    }
    box = box_of(picked);
    if String(s["type"]) == "line" {
        knob.style.left = String(box[0] + box[2]) + "px";
        knob.style.top = String(box[1] + box[3]) + "px";
    } else {
        knob.style.left = String(max(box[0], box[0] + box[2])) + "px";
        knob.style.top = String(max(box[1], box[1] + box[3])) + "px";
    }
}

impl pick(sid: str) {
    if sid == picked {
        return;
    }
    old = picked;
    picked = sid;
    if old != "" {
        paint(old);
    }
    if sid != "" {
        paint(sid);
    }
    place_handle();
    box: any = ui.get("text");
    if box is not None {
        s: any = shapes.get(sid);
        box.value = "" if s is None else String(s.text);
    }
    show_notes();
}

impl new_id -> str {
    letters = "abcdefghijklmnopqrstuvwxyz0123456789";
    out = "c";
    for i in range(19) {
        out += letters[int(Math.floor(Math.random() * 36))];
    }
    return out;
}

impl enqueue(method: str, path: str, body: dict[str, any] | None, sid: str, kind: str, mark: int) {
    if method == "PATCH" and len(ops) > 0 and body is not None {
        last = ops[len(ops) - 1];
        into = last.body;
        if last.method == "PATCH"
            and last.sid == sid
            and last.mark == 0
            and not last.sent
            and into is not None
        {
            for key in body {
                into[key] = body[key];
            }
            if mark != 0 {
                last.mark = mark;
            }
            queue_changed();
            return;
        }
    }
    ops.append(
        Op(method=method, path=path, body=body, sid=sid, kind=kind, mark=mark, key=new_id())
    );
    queue_changed();
    pump();
}

impl away(status: int) -> bool {
    return status == 0 or status == 502 or status == 503 or status == 504 or status >= 520;
}

impl pump {
    if busy or len(ops) == 0 {
        return;
    }
    op = ops[0];
    busy = True;
    op.sent = True;
    request(
        op.method,
        op.path,
        op.body,
        lambda (status: int, data: any) {
            busy = False;
            if len(ops) == 0 or ops[0] is not op {
                return;
            }
            if away(status) {
                op.sent = False;
                went_offline();
                return;
            }
            if status == 401 {
                op.sent = False;
                save_queue();
                keep_session("", "");
                show();
                return;
            }
            ops.pop(0);
            queue_changed();
            settle(op, status, data);
            came_online();
            pump();
        },
        op.key,
    );
}

impl settle(op: Op, status: int, data: any) {
    sid = op.sid;
    if op.kind == "patch" {
        if status == 200 and data is not None {
            say("");
            take_shape(data);
        } elif status == 404 {
            say("That shape was deleted.");
        } else {
            say(reason(status, data, "The change was not saved"));
        }
        if op.mark != 0 {
            release(sid, op.mark);
        }
    } elif op.kind == "create" {
        if (status == 201 or status == 200) and data is not None {
            say("");
            take_shape(data);
        } else {
            say(reason(status, data, "The shape was not created"));
            now: any = shapes.get(sid);
            if now is not None and int(now.version) == 0 {
                del shapes[sid];
                paint(sid);
                counted();
            }
        }
    } elif op.kind == "delete" {
        if sid in gone {
            del gone[sid];
        }
        if status == 204 or status == 404 {
            say("");
        } else {
            say(reason(status, data, "The shape was not deleted"));
            load_board();
        }
    } elif op.kind == "note" {
        if status == 201 and data is not None {
            say("");
            take_note(data);
        } elif status == 200 {
            say("");
            load_notes();
        } else {
            say(reason(status, data, "The comment was not added"));
        }
    } elif op.kind == "restore" {
        if status == 200 {
            say("");
        } else {
            say(reason(status, data, "The board was not restored"));
        }
    }
}

impl queue_changed {
    box: any = ui.get("pending");
    if box is not None {
        box.textContent = String(len(ops));
    }
    if not save_due {
        save_due = True;
        setTimeout(lambda { save_queue(); }, 150);
    }
}

impl save_queue {
    save_due = False;
    if board_id == "" or ui.get("canvas") is None {
        return;
    }
    name = "canvas_queue:" + board_id;
    try {
        if len(ops) == 0 {
            localStorage.removeItem(name);
            return;
        }
        items: list[any] = [];
        for op in ops {
            items.append({
                "method": op.method,
                "path": op.path,
                "body": op.body,
                "sid": op.sid,
                "kind": op.kind,
                "key": op.key,
            });
        }
        localStorage.setItem(name, JSON.stringify({"user": me_name, "ops": items}));
    } except Exception {}
}

impl load_queue {
    try {
        text: any = localStorage.getItem("canvas_queue:" + board_id);
        if not bool(text) {
            return;
        }
        data: any = JSON.parse(String(text));
        if String(data.user) != me_name {
            return;
        }
        for item in data.ops {
            body: dict[str, any] | None = None;
            raw: any = item.body;
            if bool(raw) {
                made: dict[str, any] = {};
                for k in Object.keys(raw) {
                    made[String(k)] = raw[k];
                }
                body = made;
            }
            ops.append(
                Op(
                    method=String(item.method),
                    path=String(item.path),
                    body=body,
                    sid=String(item.sid),
                    kind=String(item.kind),
                    key=String(item.key),
                ),
            );
        }
    } except Exception {
        ops = [];
    }
}

impl overlay_ops {
    for op in ops {
        body = op.body;
        sid = op.sid;
        if op.kind == "create" and body is not None {
            if sid not in shapes {
                ghost: any = JSON.parse(JSON.stringify(body));
                ghost.frameId = None;
                ghost.version = 0;
                shapes[sid] = ghost;
            }
        } elif op.kind == "patch" and body is not None {
            if sid in shapes {
                marks += 1;
                op.mark = marks;
                k = Hold(mark=marks);
                if "x" in body {
                    k.x = float(body["x"]);
                }
                if "y" in body {
                    k.y = float(body["y"]);
                }
                if "w" in body {
                    k.w = float(body["w"]);
                }
                if "h" in body {
                    k.h = float(body["h"]);
                }
                if "text" in body {
                    k.text = String(body["text"]);
                }
                hold_on(sid, k);
            }
        } elif op.kind == "delete" {
            gone[sid] = True;
            if sid in shapes {
                del shapes[sid];
            }
            if sid in held {
                del held[sid];
            }
        }
    }
}

impl hold_on(sid: str, k: Hold) {
    old = held.get(sid);
    if old is not None {
        if k.x is None {
            k.x = old.x;
        }
        if k.y is None {
            k.y = old.y;
        }
        if k.w is None {
            k.w = old.w;
        }
        if k.h is None {
            k.h = old.h;
        }
        if k.text is None {
            k.text = old.text;
        }
    }
    held[sid] = k;
}

impl show_status {
    box: any = ui.get("status");
    if box is not None {
        box.textContent = "online" if online else "offline";
        box.className = "net on" if online else "net off";
    }
}

impl went_offline {
    if online {
        online = False;
        fails = 0;
        show_status();
    }
}

impl came_online {
    last_ok = float(Date.now());
    if not online {
        online = True;
        show_status();
        if loaded and ui.get("canvas") is not None {
            open_stream();
            load_notes();
        }
        pump();
    }
}

impl beat {
    if beat_busy {
        return;
    }
    beat_busy = True;
    beat_at = float(Date.now());
    ctl: any = Reflect.construct(AbortController, []);
    timer = setTimeout(lambda { ctl.abort(); }, 4000);
    fetch("/healthz", {"cache": "no-store", "signal": ctl.signal}).then(
        lambda (r: any) -> any {
            return r.text().then(
                lambda (t: any) {
                    clearTimeout(timer);
                    beat_busy = False;
                    data: any = None;
                    try {
                        data = JSON.parse(t);
                    } except Exception {
                        data = None;
                    }
                    if int(r.status) == 200 and data is not None and data.ok {
                        if data.build {
                            saw_build(String(data.build));
                        }
                        came_online();
                    } else {
                        went_offline();
                    }
                },
            );
        },
    ).catch(
        lambda (e: any) {
            clearTimeout(timer);
            beat_busy = False;
            went_offline();
        },
    );
}

impl tick {
    if ui.get("canvas") is None {
        return;
    }
    stamp = float(Date.now());
    if not online {
        if stamp - beat_at >= (1000.0 if fails < 20 else 3000.0) {
            fails += 1;
            beat();
        }
    } else {
        if stamp - last_ok >= 5000.0 and stamp - beat_at >= 5000.0 {
            beat();
        }
        if source is None and loaded and stamp - stream_at >= 1000.0 {
            open_stream();
            load_notes();
        }
        if len(ops) > 0 and not busy {
            pump();
        }
    }
    if new_build != "" and drag is None {
        waited = stamp - build_seen;
        if (waited >= 3000.0 and stamp - last_input >= 2000.0) or waited >= 20000.0 {
            reload_page();
        }
    }
}

impl saw_build(name: str) {
    if name == "" or name == my_build or name == new_build {
        return;
    }
    if String(sessionStorage.getItem("canvas_reloaded") or "") == name {
        return;
    }
    new_build = name;
    build_seen = float(Date.now());
}

impl reload_page {
    sessionStorage.setItem("canvas_reloaded", new_build);
    new_build = "";
    save_queue();
    save_view();
    window.location.reload();
}

impl save_view {
    sessionStorage.setItem(
        "canvas_view", JSON.stringify({"board": board_id, "ox": ox, "oy": oy, "picked": picked})
    );
}

impl load_view {
    want_pick = "";
    try {
        text: any = sessionStorage.getItem("canvas_view");
        if not bool(text) {
            return;
        }
        sessionStorage.removeItem("canvas_view");
        data: any = JSON.parse(String(text));
        if String(data.board) == board_id {
            ox = float(data.ox);
            oy = float(data.oy);
            want_pick = String(data.picked);
        }
    } except Exception {}
}

impl status_bar(top: any) {
    foot = add(top, make("div", "foot"));
    ui["status"] = add(foot, make("span", "net on", "connection-status", "online"));
    add(foot, make("span", "muted", "", "Edits waiting to be sent:"));
    ui["pending"] = add(foot, make("span", "", "pending-count", "0"));
    add(foot, make("span", "grow"));
    add(foot, make("span", "muted", "", "Build"));
    add(foot, make("span", "", "build-id", my_build));
}

impl export_png {
    pics: dict[str, any] = {};
    left = 0;
    for sid in shapes {
        s: any = shapes[sid];
        if String(s["type"]) == "image" {
            src = "/images/" + String(s.imageId);
            if src not in pics {
                pics[src] = document.createElement("img");
                left += 1;
            }
        }
    }
    if left == 0 {
        draw_png(pics);
        return;
    }
    ready = lambda (e: any) {
        left -= 1;
        if left == 0 {
            draw_png(pics);
        }
    };
    for src in list(pics.keys()) {
        pic: any = pics[src];
        pic.onload = ready;
        pic.onerror = ready;
        pic.src = src;
    }
}

impl draw_png(pics: dict[str, any]) {
    lo_x = 0.0;
    lo_y = 0.0;
    hi_x = 0.0;
    hi_y = 0.0;
    first = True;
    for sid in shapes {
        box = box_of(sid);
        a = min(box[0], box[0] + box[2]);
        b = min(box[1], box[1] + box[3]);
        c = max(box[0], box[0] + box[2]);
        d = max(box[1], box[1] + box[3]);
        if first {
            lo_x = a;
            lo_y = b;
            hi_x = c;
            hi_y = d;
            first = False;
        } else {
            lo_x = min(lo_x, a);
            lo_y = min(lo_y, b);
            hi_x = max(hi_x, c);
            hi_y = max(hi_y, d);
        }
    }
    wide = hi_x - lo_x + 40.0;
    tall = hi_y - lo_y + 40.0;
    scale = min(1.0, 4096.0 / wide, 4096.0 / tall);
    if scale != scale or wide != wide or tall != tall or wide > 1e12 or tall > 1e12 {
        say("The board is too large for a picture.");
        return;
    }
    cv: any = document.createElement("canvas");
    cv.width = max(1, int(Math.round(wide * scale)));
    cv.height = max(1, int(Math.round(tall * scale)));
    g: any = cv.getContext("2d");
    g.fillStyle = "#ffffff";
    g.fillRect(0, 0, cv.width, cv.height);
    g.setTransform(scale, 0, 0, scale, (20.0 - lo_x) * scale, (20.0 - lo_y) * scale);
    for turn in [0, 1] {
        for sid in shapes {
            s: any = shapes[sid];
            kind = String(s["type"]);
            if (kind == "frame") == (turn == 0) {
                draw_shape(g, sid, s, kind, pics);
            }
        }
    }
    wanted = board_id;
    cv.toBlob(
        lambda (blob: any) {
            if not bool(blob) {
                say("The picture could not be made.");
                return;
            }
            url = String(URL.createObjectURL(blob));
            link: any = document.createElement("a");
            link.href = url;
            link.download = "board-" + wanted + ".png";
            document.body.appendChild(link);
            link.click();
            link.remove();
            setTimeout(lambda { URL.revokeObjectURL(url); }, 30000);
        },
        "image/png",
    );
}

impl draw_shape(g: any, sid: str, s: any, kind: str, pics: dict[str, any]) {
    box = box_of(sid);
    x = box[0];
    y = box[1];
    w = box[2];
    h = box[3];
    left = min(x, x + w);
    top = min(y, y + h);
    wide = abs(w);
    tall = abs(h);
    color = String(s.color);
    edge_color = "rgba(0, 0, 0, 0.45)";
    g.lineWidth = 1;
    g.setLineDash([]);
    if kind == "line" {
        g.strokeStyle = color;
        g.lineWidth = 3;
        g.lineCap = "round";
        g.beginPath();
        g.moveTo(x, y);
        g.lineTo(x + w, y + h);
        g.stroke();
    } elif kind == "ellipse" {
        g.fillStyle = color;
        g.beginPath();
        g.ellipse(left + wide / 2, top + tall / 2, wide / 2, tall / 2, 0, 0, Math.PI * 2);
        g.fill();
        g.strokeStyle = edge_color;
        g.stroke();
    } elif kind == "frame" {
        g.fillStyle = color;
        g.fillRect(left, top, wide, tall);
        g.strokeStyle = "#7a8499";
        g.lineWidth = 2;
        g.setLineDash([6, 4]);
        g.strokeRect(left, top, wide, tall);
        g.setLineDash([]);
    } elif kind == "image" {
        pic: any = pics.get("/images/" + String(s.imageId));
        if pic is not None and bool(pic.complete) and int(pic.naturalWidth) > 0 {
            g.drawImage(pic, left, top, wide, tall);
        } else {
            g.fillStyle = "#ffffff";
            g.fillRect(left, top, wide, tall);
            g.strokeStyle = edge_color;
            g.strokeRect(left, top, wide, tall);
        }
    } else {
        g.fillStyle = color;
        g.fillRect(left, top, wide, tall);
        if kind != "sticky" {
            g.strokeStyle = edge_color;
            g.strokeRect(left, top, wide, tall);
        }
    }
    words = String(s.text);
    k = held.get(sid);
    if k is not None {
        t = k.text;
        if t is not None {
            words = t;
        }
    }
    if words != "" {
        draw_words(g, words, kind, left, top, wide, tall);
    }
}

impl draw_words(g: any, words: str, kind: str, left: float, top: float, wide: float, tall: float) {
    corner = kind == "sticky" or kind == "frame";
    pad = 8.0 if corner else 4.0;
    room = max(wide - 2 * pad, 20.0);
    g.font = ("600 " if kind == "frame" else "") + "14px system-ui, sans-serif";
    g.fillStyle = "#4b5563" if kind == "frame" else "#1f2430";
    g.textBaseline = "top";
    lines: list[str] = [];
    for para in words.split("\n") {
        line = "";
        for word in para.split(" ") {
            longer = word if line == "" else line + " " + word;
            if line != "" and float(g.measureText(longer).width) > room {
                lines.append(line);
                line = word;
            } else {
                line = longer;
            }
        }
        lines.append(line);
        if len(lines) > 200 {
            break;
        }
    }
    high = 17.5;
    fit = max(1, int(Math.floor(max(tall - 2 * pad, high) / high)));
    if kind != "line" and len(lines) > fit {
        lines = lines[:fit];
    }
    g.save();
    if kind != "line" {
        g.beginPath();
        g.rect(left, top, max(wide, 1.0), max(tall, 1.0));
        g.clip();
    }
    start = top + pad if corner else top + (tall - high * len(lines)) / 2;
    for (i, line) in enumerate(lines) {
        if corner {
            g.textAlign = "left";
            g.fillText(line, left + pad, start + high * i);
        } else {
            g.textAlign = "center";
            g.fillText(line, left + wide / 2, start + high * i);
        }
    }
    g.restore();
}

impl base_path -> str {
    return "/api/boards/" + board_id + "/shapes";
}

impl release(sid: str, mark: int) {
    k = held.get(sid);
    if k is not None and k.mark == mark {
        del held[sid];
        paint(sid);
    }
}

impl send_patch(sid: str, body: dict[str, any], mark: int) {
    enqueue("PATCH", base_path() + "/" + sid, body, sid, "patch", mark);
}

impl create_at(kind: str, x: float, y: float) {
    sid = new_id();
    body: dict[str, any] = {
        "id": sid,
        "type": kind,
        "x": x,
        "y": y,
        "w": 400 if kind == "frame" else 120,
        "h": 300 if kind == "frame" else 80,
        "text": "",
        "color": "#a0c4ff" if kind == "frame" else ("#333333" if kind == "line" else "#ffd966"),
    };
    place_new(body);
}

impl place_new(body: dict[str, any]) {
    sid = String(body["id"]);
    ghost: any = JSON.parse(JSON.stringify(body));
    ghost.frameId = None;
    ghost.version = 0;
    shapes[sid] = ghost;
    paint(sid);
    counted();
    pick(sid);
    enqueue("POST", base_path(), body, sid, "create", 0);
}

impl delete_picked {
    sid = picked;
    if sid == "" or sid not in shapes {
        return;
    }
    del shapes[sid];
    if sid in held {
        del held[sid];
    }
    paint(sid);
    counted();
    gone[sid] = True;
    enqueue("DELETE", base_path() + "/" + sid, None, sid, "delete", 0);
}

impl on_text_key(e: any) {
    if e.key != "Enter" {
        return;
    }
    e.preventDefault();
    sid = picked;
    if sid == "" or sid not in shapes {
        return;
    }
    words = String(e.target.value);
    if len(words) > 2000 {
        say("A text has at most 2000 characters.");
        return;
    }
    marks += 1;
    hold_on(sid, Hold(mark=marks, text=words));
    paint(sid);
    send_patch(sid, {"text": words}, marks);
}

impl spot(e: any) -> Point {
    canvas: any = ui.get("canvas");
    r: any = canvas.getBoundingClientRect();
    return Point(x=float(e.clientX) - float(r.left) + ox, y=float(e.clientY) - float(r.top) + oy);
}

impl on_down(e: any) {
    if e.button != 0 {
        return;
    }
    at = spot(e);
    if tool != "select" {
        e.preventDefault();
        kind = tool;
        choose("select");
        create_at(kind, float(Math.round(at.x)), float(Math.round(at.y)));
        return;
    }
    target: any = e.target;
    if bool(target.closest("[data-testid=\"resize-handle\"]")) and picked in shapes {
        e.preventDefault();
        begin_drag(picked, "size", at);
        return;
    }
    hit: any = target.closest("[data-testid=\"shape\"]");
    if not bool(hit) {
        pick("");
        return;
    }
    e.preventDefault();
    box: any = ui.get("text");
    if box is not None and document.activeElement is box {
        box.blur();
    }
    sid = String(hit.getAttribute("data-shape-id"));
    pick(sid);
    if sid in shapes {
        begin_drag(sid, "move", at);
    }
}

impl begin_drag(sid: str, mode: str, at: Point) {
    s: any = shapes.get(sid);
    box = box_of(sid);
    marks += 1;
    drag = Drag(
        sid=sid,
        mode=mode,
        mx=at.x,
        my=at.y,
        x=box[0],
        y=box[1],
        w=box[2],
        h=box[3],
        line=String(s["type"]) == "line",
        mark=marks,
    );
    window.addEventListener("mousemove", on_drag);
    window.addEventListener("mouseup", on_up);
}

impl on_drag(e: any) {
    d = drag;
    if d is None {
        return;
    }
    if d.sid not in shapes {
        end_drag();
        return;
    }
    at = spot(e);
    k = drag_hold(d, at);
    body = hold_body(k);
    d.moved = True;
    hold_on(d.sid, k);
    paint(d.sid);
    stamp = float(Date.now());
    if stamp - d.sent >= 50 {
        d.sent = stamp;
        send_patch(d.sid, body, 0);
    }
    move_cursor(at);
}

impl end_drag {
    drag = None;
    window.removeEventListener("mousemove", on_drag);
    window.removeEventListener("mouseup", on_up);
}

impl on_up(e: any) {
    d = drag;
    if d is None {
        return;
    }
    k = drag_hold(d, spot(e));
    end_drag();
    if not d.moved or d.sid not in shapes {
        return;
    }
    body = hold_body(k);
    hold_on(d.sid, k);
    paint(d.sid);
    send_patch(d.sid, body, d.mark);
}

impl on_hover(e: any) {
    if drag is None {
        move_cursor(spot(e));
    }
}

impl move_cursor(at: Point) {
    cursor_at = at;
    if cursor_timer {
        return;
    }
    send_cursor();
}

impl send_cursor {
    at = cursor_at;
    if at is None or board_id == "" or ui.get("canvas") is None or not online {
        cursor_at = None;
        cursor_timer = False;
        return;
    }
    cursor_at = None;
    cursor_timer = True;
    request(
        "POST",
        "/api/boards/" + board_id + "/cursor",
        {"x": at.x, "y": at.y},
        lambda (status: int, data: any) {},
    );
    setTimeout(lambda { send_cursor(); }, 50);
}

impl place_peer(p: Peer) {
    p.el.style.left = String(p.x) + "px";
    p.el.style.top = String(p.y) + "px";
}

impl peer_at(name: str, x: float, y: float) {
    layer: any = ui.get("layer");
    if layer is None {
        return;
    }
    p = peers.get(name);
    if p is None {
        e = make("div", "peer", "peer-cursor");
        e.setAttribute("data-user", name);
        add(e, make("div", "dot"));
        add(e, make("div", "tag", "", name));
        layer.appendChild(e);
        p = Peer(el=e, x=x, y=y, at=0.0);
        peers[name] = p;
    }
    p.x = x;
    p.y = y;
    p.at = float(Date.now());
    place_peer(p);
}

impl drop_idle_peers {
    stamp = float(Date.now());
    for name in list(peers.keys()) {
        p = peers[name];
        if stamp - p.at > 30000 {
            p.el.remove();
            del peers[name];
        }
    }
}

impl on_wheel(e: any) {
    e.preventDefault();
    ox += float(e.deltaX);
    oy += float(e.deltaY);
    if not repaint_due {
        repaint_due = True;
        requestAnimationFrame(lambda (t: any) { repaint(); });
    }
}

impl on_key(e: any) {
    if ui.get("canvas") is None or picked == "" {
        return;
    }
    tag = String(e.target.tagName);
    if tag == "INPUT" or tag == "TEXTAREA" {
        return;
    }
    if e.key == "Delete" or e.key == "Backspace" {
        e.preventDefault();
        delete_picked();
    } elif e.key == "Escape" {
        pick("");
    }
}

impl show {
    path = String(window.location.pathname);
    board_id = "";
    if token == "" {
        show_auth();
        return;
    }
    if path.startswith("/boards/") and len(path) > 8 {
        board_id = path[8:].split("/")[0];
        show_board();
    } else {
        show_home();
    }
}

impl drag_hold(d: Drag, at: Point) -> Hold {
    dx = at.x - d.mx;
    dy = at.y - d.my;
    if d.mode == "move" {
        return Hold(mark=d.mark, x=d.x + dx, y=d.y + dy);
    }
    w = d.w + dx;
    h = d.h + dy;
    if not d.line {
        w = max(w, 8.0);
        h = max(h, 8.0);
    }
    return Hold(mark=d.mark, w=w, h=h);
}

impl hold_body(k: Hold) -> dict[str, any] {
    body: dict[str, any] = {};
    if k.x is not None {
        body["x"] = k.x;
    }
    if k.y is not None {
        body["y"] = k.y;
    }
    if k.w is not None {
        body["w"] = k.w;
    }
    if k.h is not None {
        body["h"] = k.h;
    }
    return body;
}

impl side_panel(side: any) {
    add(side, make("h3", "", "", "Board"));
    shot = add(side, make("button", "", "export-png", "Export as PNG"));
    shot.addEventListener("click", lambda (e: any) { export_png(); });
    add(side, make("h3", "", "", "Image"));
    file = add(side, make("input", "", "image-file"));
    file.setAttribute("type", "file");
    file.setAttribute("accept", "image/png,image/jpeg");
    file.addEventListener("change", on_image);
    add(side, make("h3", "", "", "Comments"));
    ui["notes"] = add(side, make("div", "notes"));
    row = add(side, make("form", "row"));
    words = add(row, make("input", "", "comment-input"));
    words.setAttribute("placeholder", "Comment on the selected shape");
    words.setAttribute("maxlength", "2000");
    ui["note"] = words;
    go = add(row, make("button", "", "comment-submit", "Add"));
    go.setAttribute("type", "submit");
    row.addEventListener(
        "submit",
        lambda (e: any) {
            e.preventDefault();
            send_note();
        },
    );
    add(side, make("h3", "", "", "History"));
    row2 = add(side, make("div", "row"));
    opener = add(row2, make("button", "", "history-open", "Show history"));
    opener.addEventListener("click", lambda (e: any) { open_history(); });
    back = add(row2, make("button", "", "history-restore", "Restore"));
    back.addEventListener("click", lambda (e: any) { restore_picked(); });
    ui["history"] = add(side, make("div", "history"));
    more = add(side, make("button", "more", "", "Earlier changes"));
    more.addEventListener("click", lambda (e: any) { more_history(); });
    more.style.display = "none";
    ui["more"] = more;
    show_notes();
}

impl load_notes {
    wanted = board_id;
    request(
        "GET",
        "/api/boards/" + wanted + "/comments",
        None,
        lambda (status: int, data: any) {
            if wanted != board_id or ui.get("canvas") is None or status != 200 or data is None {
                return;
            }
            notes = {};
            note_ids = {};
            for c in data.comments {
                take_note(c);
            }
            show_notes();
        },
    );
}

impl take_note(c: any) {
    cid = String(c.id);
    if cid in note_ids {
        return;
    }
    note_ids[cid] = True;
    sid = String(c.shapeId);
    if sid not in notes {
        notes[sid] = [];
    }
    notes[sid].append(c);
    if sid == picked {
        show_notes();
    }
}

impl show_notes {
    box: any = ui.get("notes");
    if box is None {
        return;
    }
    box.textContent = "";
    if picked == "" {
        add(box, make("div", "muted", "", "Select a shape to see its comments."));
        return;
    }
    mine: any = notes.get(picked);
    if mine is None {
        return;
    }
    for c in mine {
        item = add(box, make("div", "note", "comment", String(c.text)));
        item.setAttribute("data-comment-id", String(c.id));
        item.setAttribute("data-author", String(c.author.username));
        item.setAttribute("title", String(c.author.username) + ", " + String(c.createdAt));
    }
    box.scrollTop = box.scrollHeight;
}

impl send_note {
    field: any = ui.get("note");
    sid = picked;
    words = String(field.value);
    if sid == "" or sid not in shapes {
        say("Select a shape to comment on.");
        return;
    }
    if len(words) < 1 or len(words) > 2000 {
        say("A comment has 1 to 2000 characters.");
        return;
    }
    field.value = "";
    enqueue("POST", base_path() + "/" + sid + "/comments", {"text": words}, sid, "note", 0);
}

impl open_history {
    hist_open = True;
    wanted = board_id;
    request(
        "GET",
        "/api/boards/" + wanted + "/history?limit=100",
        None,
        lambda (status: int, data: any) {
            if wanted == board_id and ui.get("canvas") is not None {
                take_history(status, data, True);
            }
        },
    );
}

impl more_history {
    wanted = board_id;
    request(
        "GET",
        "/api/boards/" + wanted + "/history?limit=200&before=" + String(hist_low),
        None,
        lambda (status: int, data: any) {
            if wanted == board_id and ui.get("canvas") is not None {
                take_history(status, data, False);
            }
        },
    );
}

impl take_history(status: int, data: any, fresh: bool) {
    box: any = ui.get("history");
    if status != 200 or data is None {
        say(reason(status, data, "The history could not be loaded"));
        return;
    }
    if fresh {
        box.textContent = "";
        hist_top = 0;
        hist_low = 0;
    }
    for ch in data.changes {
        n = int(ch.seq);
        if hist_low == 0 or n < hist_low {
            hist_item(n, String(ch.kind), String(ch.shapeId), False);
        }
    }
    more: any = ui.get("more");
    more.style.display = "" if hist_low > 1 else "none";
    hist_mark();
}

impl hist_item(seq: int, kind: str, sid: str, first: bool) {
    box: any = ui.get("history");
    if box is None {
        return;
    }
    label = "#" + String(seq) + " " + ("deleted " if kind == "delete" else "changed ") + sid;
    item = make("button", "hist", "history-item", label);
    item.setAttribute("data-seq", String(seq));
    item.setAttribute("data-kind", kind);
    item.setAttribute("data-selected", "true" if seq == hist_pick else "false");
    item.addEventListener(
        "click",
        lambda (e: any) {
            hist_pick = seq;
            hist_mark();
        },
    );
    if first and box.firstChild is not None {
        box.insertBefore(item, box.firstChild);
    } else {
        box.appendChild(item);
    }
    if seq > hist_top {
        hist_top = seq;
    }
    if hist_low == 0 or seq < hist_low {
        hist_low = seq;
    }
}

impl hist_mark {
    box: any = ui.get("history");
    if box is None {
        return;
    }
    for item in box.children {
        on = String(item.getAttribute("data-seq")) == String(hist_pick);
        item.setAttribute("data-selected", "true" if on else "false");
        item.className = "hist on" if on else "hist";
    }
}

impl restore_picked {
    if hist_pick < 0 {
        say("Choose a change in the history first.");
        return;
    }
    enqueue("POST", "/api/boards/" + board_id + "/restore", {"seq": hist_pick}, "", "restore", 0);
}

impl on_image(e: any) {
    field: any = e.target;
    if not bool(field.files) or int(field.files.length) == 0 {
        return;
    }
    file: any = field.files[0];
    kind = String(file.type or "");
    name = String(file.name or "").lower();
    if kind == "" {
        if name.endswith(".png") {
            kind = "image/png";
        } elif name.endswith(".jpg") or name.endswith(".jpeg") {
            kind = "image/jpeg";
        }
    }
    if kind != "image/png" and kind != "image/jpeg" {
        say("An image must be a PNG or a JPEG.");
        field.value = "";
        return;
    }
    if int(file.size) > 2 * 1024 * 1024 {
        say("An image has at most 2 MB.");
        field.value = "";
        return;
    }
    wanted = board_id;
    fetch(
        "/api/boards/" + wanted + "/images",
        {
            "method": "POST",
            "headers": {"Authorization": "Bearer " + token, "Content-Type": kind},
            "body": file,
        },
    ).then(
        lambda (r: any) -> any {
            return r.json().then(
                lambda (data: any) {
                    field.value = "";
                    if wanted != board_id or ui.get("canvas") is None {
                        return;
                    }
                    if int(r.status) == 201 {
                        say("");
                        image_ready(String(data.imageId), String(data.url));
                    } else {
                        say(reason(int(r.status), data, "The image was not uploaded"));
                    }
                },
            );
        },
    ).catch(
        lambda (err: any) {
            field.value = "";
            say("The image was not uploaded.");
        },
    );
}

impl image_ready(iid: str, url: str) {
    probe: any = document.createElement("img");
    done = False;
    put = lambda (w: float, h: float) {
        if done or ui.get("canvas") is None {
            return;
        }
        done = True;
        x = float(Math.round(ox + 40));
        y = float(Math.round(oy + 40));
        for i in range(12) {
            free = True;
            for sid in shapes {
                box = box_of(sid);
                if min(box[0], box[0] + box[2]) < x + w
                    and max(box[0], box[0] + box[2]) > x
                    and min(box[1], box[1] + box[3]) < y + h
                    and max(box[1], box[1] + box[3]) > y
                {
                    free = False;
                    break;
                }
            }
            if free {
                break;
            }
            x += 40.0;
            y += 30.0;
        }
        place_new({
            "id": new_id(),
            "type": "image",
            "x": x,
            "y": y,
            "w": w,
            "h": h,
            "text": "",
            "color": "#ffffff",
            "imageId": iid,
        });
    };
    probe.onload = lambda (e: any) {
        nw = float(probe.naturalWidth);
        nh = float(probe.naturalHeight);
        if nw <= 0 or nh <= 0 {
            put(240.0, 180.0);
            return;
        }
        scale = min(320.0 / nw, 320.0 / nh);
        put(float(Math.round(max(40.0, nw * scale))), float(Math.round(max(40.0, nh * scale))));
    };
    probe.onerror = lambda (e: any) { put(240.0, 180.0); };
    probe.src = url;
}
