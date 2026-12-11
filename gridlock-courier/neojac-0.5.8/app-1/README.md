# Gridlock Courier

A top-down delivery driving game with accounts and a leaderboard, written in Jac and built with neojac.

## Layout

- `archwire.jac`: layers, spaces and the app. `web` runs the native space `api` and serves the browser space `site`.
- `scores.jac`: the server's score endpoints. `POST /api/score` (signed-in only) checks that a score is a whole number from 0 to 4500. `my_best` and `leaderboard` are crossings the page calls. `GET /healthz` is the health check.
- `model.jac`: `Row`, a leaderboard row. Both sides use it.
- `game/engine.jac`: the game rules: city generated from a seed, the car, the police, deliveries, scoring. Everything moves by the time since the last frame (in steps of at most 1/120 s): the car accelerates, brakes and steers gradually (steering eases in and out at `STEER_RATE`), police cars speed up to `POLICE_SPEED` at `POLICE_ACCEL` and turn their heading smoothly.
- `game/view.jac`: the frame loop, the keyboard, the HUD (drawn on an offscreen 2D canvas and shown as a texture), the chase camera's state, and `window.game`, the test interface. `state()` also gives `camera` (`{x, y, z}`, the camera's position in scene units) and `heading`.
- `game/render.jac`: the WebGL renderer on `game-canvas`. Scene units: X is the map's x, Z is the map's y, Y is height; one scene unit is one map unit, so `state()` positions are unchanged. The city (buildings with heights, a procedural window texture, roads, lane marks, parks, the city wall) is built once per seed into vertex buffers, in chunks drawn front to back with back faces culled; cars, markers, the goal arrow, shadows and beacons are boxes and discs drawn with per-object matrices. Lighting and fog are per vertex to keep software WebGL fast. The camera sits behind and above the car and turns smoothly toward its heading. While no round runs, the scene is redrawn only a few times a second.
- `game/sound.jac`: sound, synthesised with the Web Audio API (no audio files). The engine is a sawtooth plus a sub-octave square through a lowpass filter; its pitch and filter rise with speed. The siren is a triangle wave swept by a slow sine LFO. The audio context is made on the first key press, click or `start()`. `view` calls `update_sound` every frame and in `state()`: the engine plays while the round runs and speed is not 0, the siren while the round runs and `chasing` is true. `state()` gives `chasing` and `sound: {engine, siren}`.
- `game/net.jac`: sends a score to the server with the session's token.
- `pages/index.jac`: the single page: canvas, sign-up and login forms, the player's best score, the leaderboard.
- `plugins/courier_auth`, `plugins/accountbook`: copies of neojac's standard `accounts` auth plugin and its library (MIT). They are changed so that usernames are 3 to 20 letters, digits or `_`, keep the case they were typed in and are unique ignoring case, and so that the per-address sign-in limits allow many accounts from one address. Passwords are stored as salted PBKDF2-HMAC-SHA256 hashes.

## Build and run

    neojac check web
    neojac build web
    /work/start.sh        # runs dist/web-linux-x86_64/web on 127.0.0.1:8080, data in ./data
