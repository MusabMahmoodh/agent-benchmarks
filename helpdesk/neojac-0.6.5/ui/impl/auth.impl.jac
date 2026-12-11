impl AuthForms -> JsxElement {
    has login_name: str = "";
    has login_password: str = "";
    has signup_name: str = "";
    has signup_email: str = "";
    has signup_password: str = "";
    has error: str = "";
    has busy: bool = False;

    async def enter(path: str, fields: dict[str, any]) {
        busy = True;
        error = "";
        r = await call("POST", path, fields);
        busy = False;
        if r.ok {
            token: any = r.data.get("token");
            if isinstance(token, str) {
                keep_token(token);
                window.location.reload();
                return;
            }
        }
        error = r.error if r.error != "" else "That did not work.";
    }

    async def log_in(e: any) {
        e.preventDefault();
        await enter(
            "/api/login", {"username": login_name.strip().lower(), "password": login_password}
        );
    }

    async def sign_up(e: any) {
        e.preventDefault();
        await enter(
            "/api/signup",
            {
                "username": signup_name.strip(),
                "email": signup_email.strip(),
                "password": signup_password,
            },
        );
    }

    return <div class="auth">
        {<p class="error" role="alert" data-testid="error">{error}</p> if error != "" else None}
        <div class="auth-forms">
            <form class="card" onSubmit={log_in}>
                <h2>Log in</h2>
                <label>Username
                    <input
                        data-testid="login-username"
                        autocomplete="username"
                        value={login_name}
                        onInput={lambda (e: any) { login_name = e.target.value; }}
                    /></label>
                <label>Password
                    <input
                        data-testid="login-password"
                        type="password"
                        autocomplete="current-password"
                        value={login_password}
                        onInput={lambda (e: any) { login_password = e.target.value; }}
                    /></label>
                <button type="submit" data-testid="login-submit" disabled={busy}>Log in</button>
            </form>
            <form class="card" onSubmit={sign_up}>
                <h2>Sign up</h2>
                <label>Username
                    <input
                        data-testid="signup-username"
                        autocomplete="username"
                        value={signup_name}
                        onInput={lambda (e: any) { signup_name = e.target.value; }}
                    /></label>
                <label>Email
                    <input
                        data-testid="signup-email"
                        type="email"
                        autocomplete="email"
                        value={signup_email}
                        onInput={lambda (e: any) { signup_email = e.target.value; }}
                    /></label>
                <label>Password
                    <input
                        data-testid="signup-password"
                        type="password"
                        autocomplete="new-password"
                        value={signup_password}
                        onInput={lambda (e: any) { signup_password = e.target.value; }}
                    /></label>
                <p
                    class="hint"
                >A username is 3 to 32 of a-z, 0-9 and _; a password has at least 8 characters.</p>
                <button
                    type="submit"
                    data-testid="signup-submit"
                    disabled={busy}
                >Create account</button>
            </form>
        </div>
    </div>;
}
