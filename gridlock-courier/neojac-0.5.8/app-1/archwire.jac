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
        WIDTH,
        HEIGHT,
        SPEED_LIMIT,
        MAX_DELIVERIES,
        START_LIVES,
    }
    game.engine ++> game.render { Game, COLS, ROWS, TILE, WIDTH, HEIGHT }
    game.render ++> game.view { Cam, init_gl, build_city, update_camera, render }
    game.sound ++> game.view { unlock_audio, update_sound, engine_playing, siren_playing }
    game.view ++> pages.index { install, start_round }
    game.net ++> pages.index { send_score }
}
