impl Shell(me: dict[str, any], ready: bool, children: any) -> JsxElement {
    signed = len(me) > 0;
    agent = me.get("role") == "agent" or me.get("role") == "admin";

    async def log_out {
        await call("POST", "/api/logout");
        drop_token();
        window.location.assign("/");
    }

    def go(e: any, path: str) {
        e.preventDefault();
        navigate(path);
    }

    return <div class="shell">
        <header class="top">
            <a class="brand" href="/" onClick={lambda (e: any) { go(e, "/"); }}>Helpdesk</a>
            {<nav>
                <a href="/inbox" onClick={lambda (e: any) { go(e, "/inbox"); }}>Inbox</a>
                <a
                    href="/articles"
                    onClick={lambda (e: any) { go(e, "/articles"); }}
                >Help articles</a>
                <a href="/reports" onClick={lambda (e: any) { go(e, "/reports"); }}>Reports</a>
            </nav>
                if agent
                else None}
            {<div class="who">
                <span data-testid="current-user">{str(me.get("username", ""))}</span>
                <span class="role">{str(me.get("role", ""))}</span>
                <button type="button" data-testid="logout" onClick={log_out}>Log out</button>
            </div>
                if signed
                else None}
        </header>
        <main>
            {(children if signed else <AuthForms />) if ready else <p class="hint">Loading…</p>}
        </main>
    </div>;
}
