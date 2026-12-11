graph layers {
    layer shared { model; }
    layer service { scores; }
    layer client { web | pages.* | game.*; }
}

graph spaces {
    space api: native { scores; }
    space site: browser { entry web; pages.* | game.*; }

    app web { run api; serve site; }
}

graph import {
    edge Calls: service --> client;
    edge Shared: shared --> service | client;

    scores ++> pages.index { my_best, leaderboard }
    model ++> scores | pages.index { Row }
    game.engine ++> game.view {
        Game,
        Keys,
        Point,
        make_game,
        COLS,
        ROWS,
        TILE,
        WIDTH,
        HEIGHT,
        SPEED_LIMIT,
        MAX_DELIVERIES,
        START_LIVES,
    }
    game.view ++> pages.index { install, start_round }
    game.net ++> pages.index { send_score }
}
