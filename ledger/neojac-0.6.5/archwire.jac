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
    wallet ++> pages.index { Reply, api_call, dollars, new_key, digits_of, to_minor, fmt_minor }
    wallet ++> pages.admin { api_call, new_key }
}
