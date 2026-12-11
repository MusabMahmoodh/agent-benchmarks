import os;
import from stdjac { serve }

with entry {
    store.start(
        os.environ.get("HELPDESK_DATA", "/work/app/data"),
        os.environ.get("HELPDESK_ADMIN_TOKEN_FILE", "/work/ADMIN_TOKEN"),
    );
    drafter.start(
        os.environ.get("HELPDESK_LLM_URL_FILE", "/work/LLM_URL"),
        os.environ.get("HELPDESK_LLM_KEY_FILE", "/work/LLM_KEY"),
    );
    serve();
}
