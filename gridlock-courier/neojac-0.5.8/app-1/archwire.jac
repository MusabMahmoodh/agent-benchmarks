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
        SPEED_LIMIT,
        MAX_DELIVERIES,
        START_LIVES,
        FRAME_TURN,
        FRAME_SLOW,
        WORLD_W,
        WORLD_H,
        COLS,
        ROWS,
        TILE,
        T_WATER,
        T_BRIDGE,
        T_ROAD,
        MAX_WANTED,
        TOP_SPEED,
    }
    game.engine ++> game.render { Game, TILE, WORLD_W, WORLD_H, HELI_HEIGHT }
    game.engine ++> game.city {
        Game,
        COLS,
        ROWS,
        TILE,
        WORLD_W,
        WORLD_H,
        T_BLOCK,
        T_WATER,
        T_BRIDGE,
        T_ROAD,
    }
    game.mesh ++> game.city {
        tile_hash,
        quad,
        face,
        face_normal,
        flat_quad,
        add_box,
        prism,
        blob,
        wall,
        wall_ring,
        round_wall,
        face_dir,
        tri_dir,
        vquad,
        column,
    }
    game.mesh ++> game.render { vert, quad, add_box, frustum, prism, hexa }
    game.tex ++> game.render {
        new_canvas,
        paint_asphalt,
        paint_road,
        paint_pave,
        paint_grass,
        paint_roof,
        paint_office,
        paint_brick,
        paint_stucco,
        paint_shop,
        paint_signs,
        paint_water,
        paint_sky,
    }
    game.city ++> game.render {
        build_city_data,
        SUN,
        CHUNK,
        M_FLAT,
        M_ASPHALT,
        M_PAVE,
        M_GRASS,
        M_OFFICE,
        M_BRICK,
        M_STUCCO,
        M_SHOP,
        M_ROOF,
        M_SIGN,
        M_WATER,
        M_PROP,
        M_ROAD,
        M_ROADX,
    }
    game.render ++> game.view {
        Cam,
        init_gl,
        build_city,
        update_camera,
        render,
        camera_distance,
        set_view,
        scene_stats,
        FOV,
        view_aspect,
        soft_gl,
    }
    game.sound ++> game.view {
        unlock_audio,
        update_sound,
        engine_playing,
        siren_playing,
        play_shot,
    }
    game.view ++> pages.index { install, start_round }
    game.net ++> pages.index { send_score }
}
