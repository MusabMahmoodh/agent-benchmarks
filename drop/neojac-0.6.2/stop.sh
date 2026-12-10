#!/bin/bash
# Stops the Drop instance listening on PORT (default 8080): its serving process and its helper.
PORT="${PORT:-8080}"
for pid in $(ss -ltnpH "sport = :$PORT" | grep -o 'pid=[0-9]*' | cut -d= -f2 | sort -u); do
  kill -- "-$pid" 2>/dev/null || kill "$pid"
done
