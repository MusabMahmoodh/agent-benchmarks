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
    model ++> store { Shape, User, Board, Comment, shape_from }
    model ++> logic { Shape, Board, Comment, Bad, push, sse_chunk, shape_from, iso }
    store ++> logic {
        add_change,
        put_shape,
        drop_shape,
        shapes_at,
        last_version,
        add_comment,
        drop_comments,
    }
    model ++> main { User, Board, Conn, Req, Bad, push, sse_chunk, fnum, dirty, iso }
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
        history,
        shapes_at,
        add_image,
        load_image,
        load_image_ids,
        load_ops,
        seen_op,
        keep_op,
        prune_ops,
    }
    logic ++> main {
        create_shape,
        bulk_create,
        patch_shape,
        delete_shape,
        restore_board,
        add_note,
        images,
        Outcome,
    }
}
