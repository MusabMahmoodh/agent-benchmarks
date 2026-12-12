graph layers {
    layer all { *; }
}

graph spaces {
    space api: native { bank; }

    app api { run api; }
}
