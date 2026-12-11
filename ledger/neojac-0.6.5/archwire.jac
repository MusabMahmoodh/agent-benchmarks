graph layers {
    layer service { ledger; }
    layer pages { web | wallet | pages.*; }
}

graph spaces {
    space api: native { ledger; }
    space site: browser { entry web; wallet | pages.*; }

    app ledger { run api; serve site; }
}

graph import {
    wallet ++> pages.index { Reply, api_call, to_cents, dollars, new_key }
}
