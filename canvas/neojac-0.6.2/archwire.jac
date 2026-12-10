graph layers {
    layer server { main | model | store | logic; }
    layer client { web.*; }
}

graph spaces {
    space srv: native { entry main; model | store | logic; }
    space site: browser { entry web.client; }

    app canvas { run srv; }
}

graph import {
    model ++> store { Shape, User, Board }
    model ++> logic { Shape, Board, Bad, push, sse_chunk }
    store ++> logic { add_change, put_shape, drop_shape }
    model ++> main { User, Board, Conn, Req, Bad, push, sse_chunk, fnum, dirty }
    store ++> main {
        flush_store,
        load_users,
        load_tokens,
        add_user,
        add_token,
        drop_token,
        add_board,
        load_board,
        list_boards,
        changes_since,
    }
    logic ++> main { create_shape, bulk_create, patch_shape, delete_shape, Outcome }
}
