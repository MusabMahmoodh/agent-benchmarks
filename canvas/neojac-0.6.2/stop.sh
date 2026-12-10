#!/bin/bash
pid=$(pgrep -x canvas || true)
if [ -n "$pid" ]; then
    kill $pid
    for i in $(seq 1 50); do
        pgrep -x canvas >/dev/null || exit 0
        sleep 0.1
    done
fi
