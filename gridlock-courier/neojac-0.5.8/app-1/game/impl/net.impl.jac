impl send_score(n: any) -> int {
    obj_ctor = js_global("Object");
    headers = new(obj_ctor);
    js_set_item(headers, "Content-Type", "application/json");
    token = __getLocalStorage("jac_token");
    if token {
        js_set_item(headers, "Authorization", "Bearer " + str(token));
    }
    payload = new(obj_ctor);
    js_set_item(payload, "score", n);
    init = new(obj_ctor);
    js_set_item(init, "method", "POST");
    js_set_item(init, "headers", headers);
    js_set_item(init, "body", js_global("JSON").stringify(payload));
    js_set_item(init, "keepalive", True);
    try {
        resp = await fetch("/api/score", init);
        return int(resp.status);
    } except Exception as e {
        print("score not sent", e);
        return 0;
    }
}
