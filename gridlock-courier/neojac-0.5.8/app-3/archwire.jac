graph layers {
    layer service { svc; }
    layer game { engine | client; }
    layer pages { web | pages.*; }
}

graph spaces {
    space api: native { svc; }
    space site: browser { entry web; pages.* | engine | client; }

    app gridlock { run api; serve site; }
}

graph import {
    edge Engine: game --> pages;

    engine ++> pages.index { Game }
    client ++> pages.index {
        Row,
        api_signup,
        api_login,
        api_logout,
        api_me,
        api_score,
        api_board,
        best_text,
        error_text,
        read_seed,
        get_token,
    }
}
