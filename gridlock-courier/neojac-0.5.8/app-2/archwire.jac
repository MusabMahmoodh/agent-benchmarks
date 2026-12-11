graph layers {
    layer service { svc; }
    layer client { game; }
    layer pages { web | pages.*; }
}

graph spaces {
    space api: native { svc; }
    space site: browser { entry web; game | pages.*; }

    app web { run api; serve site; }
}

graph import {
    edge Ui: client --> pages;

    game ++> pages.index { install_game, attach_canvas, start_round, set_signed_in, set_score_hook }
}
