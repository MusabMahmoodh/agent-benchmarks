graph layers {
    layer data { store; }
    layer work { drafter; }
    layer service { api; }
    layer program { main; }
    layer kit { ui.net; }
    layer parts { ui.auth | ui.shell; }
    layer pages { web | pages.*; }
}

graph spaces {
    space api: native { entry main; store | drafter | api; }
    space site: browser { entry web; pages.* | ui.*; }

    app helpdesk { run api; serve site; }
}

graph import {
    edge DataToWork: data --> work;
    edge DataToService: data --> service;
    edge DataToProgram: data --> program;
    edge WorkToService: work --> service;
    edge WorkToProgram: work --> program;
    edge KitToParts: kit --> parts;
    edge KitToPages: kit --> pages;
    edge PartsToPages: parts --> pages;

    store ++> drafter;
    store ++> api;
    store ++> main;
    drafter ++> api;
    drafter ++> main;
    ui.net ++> ui.auth { call, keep_token }
    ui.net ++> ui.shell { call, drop_token }
    ui.auth ++> ui.shell { AuthForms }
    ui.net ++> pages.index | pages.inbox | pages.tickets { call, whoami, when, text_of }
    ui.net ++> pages.articles { call, whoami, text_of }
    ui.net ++> pages.reports { call, whoami }
    ui.shell ++> pages.index | pages.inbox | pages.tickets | pages.articles | pages.reports {
        Shell,
    }
}
