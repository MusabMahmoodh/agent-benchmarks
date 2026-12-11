# Gridlock Courier

Built with neojac (Jac). `svc.jac` is the native server: accounts (PBKDF2-SHA256, salted), sessions
(HttpOnly cookie), scores and leaderboard as `@restspec` routes, kept in the app's graph under
`root.shared` (`data/`). `game.jac` is the game (browser space, `dom` UI plugin) and exposes
`window.game`; it is drawn as a 3D scene with WebGL (`impl/game.render.impl.jac`: city mesh built per
seed in chunks, lit boxes for cars and markers, a chase camera behind and above the car reported as
`state().camera`, and the HUD drawn into textures on the same canvas). Scene coordinates are map units:
scene x = map x, scene z = map y, scene y is height; `pages/index.jac` is the single page.

Sound (`impl/game.sound.impl.jac`) is synthesised with the Web Audio API: an engine (sawtooth + sub square through a low-pass filter, pitch and filter rising with speed) while the car moves, and a swept triangle-wave siren while police chase (`state().chasing`). `state().sound` reports `{engine, siren}`. The audio context starts on the first key press, click or `start()`; all sound fades out when the round ends.

Build: `neojac build web --release`. Run: `/work/start.sh` (listens on 127.0.0.1:8080).

Smooth driving (Change 3): the game loop runs on `requestAnimationFrame` (`frame` → `tick`), one update per animation frame using the real time since the last frame (capped at 50 ms so a slow frame can't make anything jump); a 100 ms `setInterval` watchdog keeps the round ticking if the browser stops sending frames (hidden tab). Speed changes by acceleration/brake rates, steering input ramps in (`World.steer`, `STEER_RATE`) so the heading turns gradually, the camera eases toward its chase position and yaw, and police cars move at a fixed speed with an eased `Cop.heading`. `state().heading` is the car's facing in radians.
