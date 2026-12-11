impl tags_text(a: dict[str, any]) -> str {
    held: any = a.get("tags");
    if isinstance(held, list) {
        return ", ".join([str(x) for x in held]);
    }
    return "";
}

impl page -> JsxPage {
    has me: dict[str, any] = {};
    has ready: bool = False;
    has articles: list[dict[str, any]] = [];
    has editing: str = "";
    has title: str = "";
    has body: str = "";
    has tags: str = "";
    has error: str = "";
    has busy: bool = False;

    staff = me.get("role") == "agent" or me.get("role") == "admin";

    async def refresh {
        r = await call("GET", "/api/articles");
        if r.ok {
            found: any = r.data.get("articles");
            if isinstance(found, list) {
                articles = found;
            }
        } else {
            error = r.error;
        }
    }

    async can with entry {
        who = await whoami();
        me = who;
        ready = True;
        if who.get("role") == "agent" or who.get("role") == "admin" {
            await refresh();
        }
    }

    def clear {
        editing = "";
        title = "";
        body = "";
        tags = "";
    }

    async def save(e: any) {
        e.preventDefault();
        busy = True;
        error = "";
        fields: dict[str, any] = {
            "title": title,
            "body": body,
            "tags": [t.strip() for t in tags.split(",") if t.strip() != ""],
        };
        r = await (
            call("PATCH", "/api/articles/" + editing, fields)
                if editing != ""
                else call("POST", "/api/articles", fields)
        );
        busy = False;
        if r.ok {
            clear();
            await refresh();
        } else {
            error = r.error;
        }
    }

    def edit(a: dict[str, any]) {
        editing = text_of(a.get("id"));
        title = text_of(a.get("title"));
        body = text_of(a.get("body"));
        tags = tags_text(a);
        error = "";
        window.scrollTo(0, 0);
    }

    async def remove(aid: str) {
        error = "";
        r = await call("DELETE", "/api/articles/" + aid);
        if not r.ok {
            error = r.error;
        }
        if editing == aid {
            clear();
        }
        await refresh();
    }

    return <Shell me={me} ready={ready}>
        {<div>
            <section class="card">
                <h2>{"Change the article" if editing != "" else "Write a help article"}</h2>
                {<p class="error" role="alert" data-testid="error">{error}</p>
                    if error != ""
                    else None}
                <form onSubmit={save}>
                    <label>Title
                        <input
                            data-testid="article-title"
                            maxlength="200"
                            value={title}
                            onInput={lambda (e: any) { title = e.target.value; }}
                        /></label>
                    <label>Body
                        <textarea
                            data-testid="article-body"
                            rows="6"
                            maxlength="20000"
                            value={body}
                            onInput={lambda (e: any) { body = e.target.value; }}
                        ></textarea></label>
                    <label>Tags, separated by commas
                        <input
                            data-testid="article-tags"
                            value={tags}
                            onInput={lambda (e: any) { tags = e.target.value; }}
                        /></label>
                    <div class="bar">
                        <button type="submit" data-testid="article-submit" disabled={busy}>
                            {"Save changes" if editing != "" else "Add article"}
                        </button>
                        {<button
                            type="button"
                            class="quiet"
                            onClick={lambda { clear(); }}
                        >Cancel</button>
                            if editing != ""
                            else None}
                    </div>
                </form>
            </section>
            <section class="card">
                <h2>Help articles</h2>
                {<p class="hint">No articles yet.</p> if len(articles) == 0 else None}
                <ul class="list" data-testid="article-list">
                    {[
                        <li
                            class="article"
                            data-testid="article-item"
                            data-article-id={text_of(a.get("id"))}
                        >
                            <h3>{text_of(a.get("title"))}</h3>
                            <p class="text">{text_of(a.get("body"))}</p>
                            <p class="tags">{tags_text(a)}</p>
                            <div class="bar">
                                <button
                                    type="button"
                                    class="quiet"
                                    data-testid="article-edit"
                                    onClick={lambda { edit(a); }}
                                >Edit</button>
                                <button
                                    type="button"
                                    class="quiet danger"
                                    data-testid="article-delete"
                                    onClick={lambda { remove(text_of(a.get("id"))) }}
                                >Delete</button>
                            </div>
                        </li>
                        for a in articles
                    ]}
                </ul>
            </section>
        </div>
            if staff
            else <p class="card">Help articles are kept by the support team. <a
                    href="/"
                >Back to your tickets</a></p>}
    </Shell>;
}
