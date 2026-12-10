graph layers {
    layer service { svc | core; }
    layer ui { ui.*; }
    layer pages { web | pages.*; }
}

graph spaces {
    space api: native { svc | core; }
    space site: browser { entry web; pages.* | ui.*; }

    app drop { run api; serve site; }
}

graph import {
    edge Ui: ui --> pages;

    core ++> svc {
        Reply,
        Abort,
        WouldWait,
        mark_loop_thread,
        err,
        ok,
        log,
        signup,
        login,
        logout,
        authenticate,
        create_buyers,
        create_venue,
        create_event,
        list_events,
        event_detail,
        event_seats,
        create_hold,
        queue_join,
        queue_state,
        get_hold,
        release_hold,
        checkout,
        my_orders,
        my_tickets,
        create_listing,
        withdraw_listing,
        event_listings,
        buy_listing,
        ensure_sweeper,
        checkpoint_early,
        big_seat_map,
    }
    ui.client ++> pages.layout {
        ApiResult,
        call_api,
        saved_user,
        save_session,
        clear_session,
        explain,
    }
    ui.client ++> pages.index { ApiResult, call_api, clear_session, money }
    ui.client ++> pages.tickets { ApiResult, call_api, clear_session, explain, money }
    ui.client ++> pages.events { ApiResult, call_api, clear_session, explain, money }
}
