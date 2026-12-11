# Gridlock Courier

A top-down delivery driving game with accounts and a leaderboard, written in Jac and built with neojac.

## Layout

- `archwire.jac`: layers, spaces and the app. `web` runs the native space `api` and serves the browser space `site`.
- `scores.jac`: the server's score endpoints. `POST /api/score` (signed-in only) checks that a score is a whole number from 0 to 4500. `my_best` and `leaderboard` are crossings the page calls. `GET /healthz` is the health check.
- `model.jac`: `Row`, a leaderboard row. Both sides use it.
- `game/engine.jac`: the game rules: city generated from a seed, the car, the police, deliveries, scoring.
- `game/view.jac`: canvas drawing, the frame loop, the keyboard, and `window.game`, the test interface.
- `game/net.jac`: sends a score to the server with the session's token.
- `pages/index.jac`: the single page: canvas, sign-up and login forms, the player's best score, the leaderboard.
- `plugins/courier_auth`, `plugins/accountbook`: copies of neojac's standard `accounts` auth plugin and its library (MIT). They are changed so that usernames are 3 to 20 letters, digits or `_`, keep the case they were typed in and are unique ignoring case, and so that the per-address sign-in limits allow many accounts from one address. Passwords are stored as salted PBKDF2-HMAC-SHA256 hashes.

## Build and run

    neojac check web
    neojac build web
    /work/start.sh        # runs dist/web-linux-x86_64/web on 127.0.0.1:8080, data in ./data
