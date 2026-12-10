impl page -> JsxPage {
    has events: list[any] = [];
    has loaded: bool = False;
    has error: str = "";

    async can with entry {
        r: ApiResult = await call_api("GET", "/api/events");
        if r.status == 200 {
            found: list[any] = r.data["events"];
            events = found;
            loaded = True;
        } elif r.status == 401 {
            clear_session();
            location.reload();
        } else {
            error = "The events could not be loaded. Reload the page to try again.";
        }
    }

    return <main>
        <h1>Events</h1>
        <p class="error" data-testid="error" role="alert">{error}</p>
        {(<p class="muted">No events are on sale yet.</p>) if loaded and len(events) == 0 else None}
        <ul class="events" data-testid="event-list">
            {[
                <li>
                    <Link to={"/events/" + str(ev["id"])} data-testid="event-item" class="event">
                        <span class="name">{str(ev["name"])}</span>
                        <span class="when">{str(ev["startsAt"])}</span>
                        <span class="price">{money(int(ev["priceCents"]))}</span>
                    </Link>
                </li>
                for ev in events
            ]}
        </ul>
    </main>;
}
