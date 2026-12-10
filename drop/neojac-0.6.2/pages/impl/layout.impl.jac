impl layout -> JsxLayout {
    has username: str = saved_user();
    has su_name: str = "";
    has su_pass: str = "";
    has li_name: str = "";
    has li_pass: str = "";
    has error: str = "";
    has working: bool = False;

    async def do_signup(e: any) {
        e.preventDefault();
        if working {
            return;
        }
        working = True;
        error = "";
        r: ApiResult = await call_api(
            "POST", "/api/signup", {"username": su_name, "password": su_pass}
        );
        working = False;
        if r.status == 201 {
            save_session(str(r.data["token"]), su_name);
            username = su_name;
            su_name = "";
            su_pass = "";
        } else {
            error = explain(r);
        }
    }

    async def do_login(e: any) {
        e.preventDefault();
        if working {
            return;
        }
        working = True;
        error = "";
        r: ApiResult = await call_api(
            "POST", "/api/login", {"username": li_name, "password": li_pass}
        );
        working = False;
        if r.status == 200 {
            save_session(str(r.data["token"]), li_name);
            username = li_name;
            li_name = "";
            li_pass = "";
        } else {
            error = explain(r);
        }
    }

    async def do_logout(e: any) {
        await call_api("POST", "/api/logout");
        clear_session();
        error = "";
        username = "";
    }

    return <div class="shell">
        <header class="top">
            <Link to="/">Drop</Link>
            {(<span class="who">
                <Link to="/tickets" data-testid="my-tickets">My tickets</Link>
                <span data-testid="current-user">{username}</span>
                <button type="button" data-testid="logout" onClick={do_logout}>Log out</button>
            </span>)
                if username != ""
                else None}
        </header>
        {(<Outlet />)
            if username != ""
            else (<main class="auth">
                <p
                    class="lead"
                >Tickets for limited events. Sign up or log in to pick your seats.</p>
                <p class="error" data-testid="error" role="alert">{error}</p>
                <div class="forms">
                    <form onSubmit={do_signup}>
                        <h2>Sign up</h2>
                        <label>Username <input
                                data-testid="signup-username"
                                name="username"
                                autocomplete="username"
                                value={su_name}
                                onInput={lambda (e: any) { su_name = e.target.value; }}
                            /></label>
                        <label>Password <input
                                data-testid="signup-password"
                                type="password"
                                name="password"
                                autocomplete="new-password"
                                value={su_pass}
                                onInput={lambda (e: any) { su_pass = e.target.value; }}
                            /></label>
                        <button type="submit" data-testid="signup-submit">Create account</button>
                    </form>
                    <form onSubmit={do_login}>
                        <h2>Log in</h2>
                        <label>Username <input
                                data-testid="login-username"
                                name="username"
                                autocomplete="username"
                                value={li_name}
                                onInput={lambda (e: any) { li_name = e.target.value; }}
                            /></label>
                        <label>Password <input
                                data-testid="login-password"
                                type="password"
                                name="password"
                                autocomplete="current-password"
                                value={li_pass}
                                onInput={lambda (e: any) { li_pass = e.target.value; }}
                            /></label>
                        <button type="submit" data-testid="login-submit">Log in</button>
                    </form>
                </div>
            </main>)}
    </div>;
}
