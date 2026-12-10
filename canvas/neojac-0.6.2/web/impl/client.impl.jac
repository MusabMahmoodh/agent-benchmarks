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

impl request(method: str, path: str, body: any, done: Callable[[int, any], None]) {
    headers: dict[str, str] = {};
    if token != "" {
        headers["Authorization"] = "Bearer " + token;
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
    gone = add(bar, make("button", "", "delete-selected", "Delete"));
    gone.addEventListener("click", lambda (e: any) { delete_picked(); });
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
    choose("select");
    load_board();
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
                title: any = ui.get("title");
                title.textContent = String(data.name);
                document.title = String(data.name) + " - Canvas";
                repaint();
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
            setTimeout(
                lambda {
                    if source is None and wanted == board_id and ui.get("canvas") is not None {
                        open_stream();
                        load_notes();
                    }
                },
                1000,
            );
        }
    };
}

impl on_event(ev: any) {
    kind = String(ev.kind);
    if kind == "shape" {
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

impl enqueue(
    method: str, path: str, body: dict[str, any] | None, sid: str, done: Callable[[int, any], None]
) {
    if method == "PATCH" and len(ops) > 0 and body is not None {
        last = ops[len(ops) - 1];
        into = last.body;
        if last.method == "PATCH" and last.sid == sid and not last.sent and into is not None {
            for key in body {
                into[key] = body[key];
            }
            last.done = done;
            return;
        }
    }
    ops.append(Op(method=method, path=path, body=body, sid=sid, done=done));
    pump();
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
            if status == 0 {
                op.sent = False;
                say("The server cannot be reached; trying again.");
                setTimeout(lambda { pump(); }, 1000);
                return;
            }
            ops.pop(0);
            finish = op.done;
            finish(status, data);
            pump();
        },
    );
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
    enqueue(
        "PATCH",
        base_path() + "/" + sid,
        body,
        sid,
        lambda (status: int, data: any) {
            if status == 200 and data is not None {
                say("");
                take_shape(data);
            } elif status == 404 {
                say("That shape was deleted.");
            } else {
                say(reason(status, data, "The change was not saved"));
            }
            if mark != 0 {
                release(sid, mark);
            }
        },
    );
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
    enqueue(
        "POST",
        base_path(),
        body,
        sid,
        lambda (status: int, data: any) {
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
        },
    );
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
    enqueue(
        "DELETE",
        base_path() + "/" + sid,
        None,
        sid,
        lambda (status: int, data: any) {
            if status == 204 or status == 404 {
                say("");
            } else {
                say(reason(status, data, "The shape was not deleted"));
            }
        },
    );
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
    held[sid] = Hold(mark=marks, text=words);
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
    d.moved = True;
    held[d.sid] = k;
    paint(d.sid);
    stamp = float(Date.now());
    if stamp - d.sent >= 50 {
        d.sent = stamp;
        send_patch(d.sid, hold_body(k), 0);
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
    held[d.sid] = k;
    paint(d.sid);
    send_patch(d.sid, hold_body(k), d.mark);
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
    if at is None or board_id == "" or ui.get("canvas") is None {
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
    enqueue(
        "POST",
        base_path() + "/" + sid + "/comments",
        {"text": words},
        sid,
        lambda (status: int, data: any) {
            if status == 201 and data is not None {
                say("");
                take_note(data);
            } else {
                say(reason(status, data, "The comment was not added"));
            }
        },
    );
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
    enqueue(
        "POST",
        "/api/boards/" + board_id + "/restore",
        {"seq": hist_pick},
        "",
        lambda (status: int, data: any) {
            if status == 200 {
                say("");
            } else {
                say(reason(status, data, "The board was not restored"));
            }
        },
    );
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
        }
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
