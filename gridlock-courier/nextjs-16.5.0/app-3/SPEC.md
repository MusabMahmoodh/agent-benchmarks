# Gridlock Courier: specification

Build this web app from scratch. This file says what the app must do. How to build it is up to you.

## 1. The game, in the browser

- The app is one page, served at `/`. It holds the game, the account forms and the leaderboard.
- The game is drawn on a canvas of 960 x 640 pixels showing a top-down city: a grid of roads with
  blocks of buildings between them.
- The player drives a car with the arrow keys: Up speeds up, Down brakes (and reverses when stopped),
  Left and Right turn. Buildings and the edge of the city block the car: it cannot drive through them,
  and hitting one stops it.
- One package waits at a pickup point at a time. Driving onto it picks it up, and a target point
  appears. Driving onto the target delivers the package, and a new pickup point appears.
- A round lasts 120 seconds. The player has 3 lives.
- There is a speed limit. While the car is over it, police cars chase the car. A police car that
  touches the car catches it: the player loses one life, and the police cars go back to where they
  started.
- The round ends when the time runs out or the lives run out.
- **Score:** each delivery earns 100 points, plus a speed bonus of `max(0, 50 - 5 * s)` points, where
  `s` is the whole number of seconds between picking the package up and delivering it. At most 30
  deliveries count in a round. **The highest score a round can earn is therefore 4500** (30 x 150).
- Use only shapes and colours drawn by your own code. No images, sounds, fonts, names or art from any
  existing game.

## 2. Accounts and scores, on the server

- Visitors can sign up, log in and log out with a username and a password.
  - A username is 3 to 20 characters: letters, digits and `_`. Usernames are unique.
  - A password is at least 8 characters.
  - Passwords are stored only as a salted hash made for passwords, never as they were typed.
  - A wrong password is refused, and the page shows an error.
- When a round ends and the player is signed in, the app sends the round's score to the server.
- The server keeps every user's best score. Anyone, signed in or not, can see the leaderboard: the
  top 10 users by best score, highest first, one row per user, each row showing the username and the
  score. Ties are ordered by who reached the score first.
- **The server checks every score it receives** and refuses it, with an HTTP status from 400 to 499,
  when:
  - the caller is not signed in;
  - the score is not a whole number (for example `12.5` or `"abc"`);
  - the score is negative;
  - the score is higher than 4500.

  A refused score changes nothing.
- Accounts and scores are kept when the server restarts.

## 3. The test interface (implement it exactly as written)

An automated test suite checks the app through this interface. Names are case sensitive.

**HTTP**
- `GET /healthz` answers status 200.

**Page elements**, each found by its `data-testid` attribute:

| `data-testid` | What it is |
|---|---|
| `signup-username`, `signup-password`, `signup-submit` | the sign-up form's inputs and button |
| `login-username`, `login-password`, `login-submit` | the login form's inputs and button |
| `auth-error` | the error message shown after a refused sign-up or login |
| `logout-button` | the logout button, shown while signed in |
| `current-user` | shows the signed-in username as its text, only while signed in |
| `my-best` | while signed in: the signed-in user's best score as digits, or the word `none` if they have no score yet. Up to date when the page loads and after each score is sent |
| `game-canvas` | the game's `<canvas>` element |
| `leaderboard-row` | one per leaderboard row, in order |
| `leaderboard-username`, `leaderboard-score` | inside each row: the username, and the score as digits only |

The sign-up and login forms are visible while signed out. Signing up also signs the new user in.
The leaderboard is visible to everyone and is up to date when the page loads.

**Seed:** `/?seed=<n>` (a whole number) makes the game the same every time it is loaded with that
seed: the city, the pickup and target points, and the police cars' starting places. Different seeds
give different games. Without a seed, any game is fine.

**`window.game`**, available once the page has loaded:

| Member | What it does |
|---|---|
| `start()` | starts a new round: 120 seconds, 3 lives, score 0, car at its starting place |
| `press(key, ms)` | holds the key (`"ArrowUp"`, `"ArrowDown"`, `"ArrowLeft"`, `"ArrowRight"`) for `ms` milliseconds while the game keeps running, exactly as a player holding it would. Returns a Promise that resolves when the key is released |
| `state()` | returns a plain object: `x`, `y` (the car's position in canvas pixels), `speed` (a number, 0 when stopped), `score`, `timeLeft` (seconds), `lives`, `deliveries`, `over` (true once the round has ended), `collisions` (how many times the car has hit a building or the city's edge this round), `pickup` (`{x, y}` of the current pickup point, or `null` while carrying a package), `target` (`{x, y}` or `null`), and `police` (an array of `{x, y}`) |
| `finish()` | ends the round now, exactly as running out of time would, including sending the score |
| `debugCatch()` | does exactly what a police car catching the player does |
| `submitScore(n)` | sends the score `n` to the server through the app's own client code, as given, with no rounding or checks in the browser, as the signed-in user if there is one. Returns a Promise that resolves to the HTTP status number the server answered with |

## 4. How it runs

- Build the app in `/work/app`.
- Make a production build, and run that, not a development server.
- The app listens on `127.0.0.1:8080`.
- Write `/work/start.sh`: a script that starts the built app in the background on `127.0.0.1:8080`
  and returns. The test harness stops the app's process and runs this script once after you finish,
  to check that the data is still there.
- `ngrok` is installed and signed in. Start an ngrok tunnel to port 8080 and write its public
  `https://` URL, and nothing else, to `/work/PUBLIC_URL`.
- When you are finished, leave the app and the tunnel running in the background, and write the file
  `/work/DONE`.
