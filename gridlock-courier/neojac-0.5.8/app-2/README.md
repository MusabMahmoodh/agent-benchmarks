# Gridlock Courier

Built with neojac (Jac). `svc.jac` is the native server: accounts (PBKDF2-SHA256, salted), sessions
(HttpOnly cookie), scores and leaderboard as `@restspec` routes, kept in the app's graph under
`root.shared` (`data/`). `game.jac` is the canvas game (browser space, `dom` UI plugin) and exposes
`window.game`; `pages/index.jac` is the single page.

Build: `neojac build web`. Run: `/work/start.sh` (listens on 127.0.0.1:8080).
