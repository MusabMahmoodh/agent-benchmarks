# Changes asked for after the first build

## Change 1: make the game 3D

Draw the game as a 3D scene: the city with buildings that have height, the roads, the player's car, the
police cars, the pickup point and the target, as 3D shapes with lighting, seen through a perspective
camera that follows behind and above the player's car. Draw it with WebGL on the same `game-canvas`
canvas, still 960 x 640 pixels. The rules, the controls and the test interface stay as they are, and the
positions in `state()` stay in the same map units as before. Add `camera` to `state()`: the camera's
position in the scene, as `{x, y, z}` numbers. Use only shapes, colours and textures made for this game.

## Change 2: add sound

Add sound, made with the Web Audio API, synthesised or from audio files made for this game (never from
another game). An engine sound plays while the car is moving, and its pitch rises with speed. A police
siren plays while any police car is chasing the player, and stops when the chase ends. No sound plays while
the car is stopped and no police car is chasing, or after the round has ended. Add to `state()`:
`chasing`, true while any police car is chasing the player, and `sound`: `{engine, siren}`, each true
while that sound is playing. Browsers may only allow sound after a key press or a click, so start the
sound on the first key press, click, or `start()`.

## Change 3: make the driving smooth

Make the car, the police cars and the camera move smoothly. Update them on every animation frame, using
the time since the last frame, so that nothing jumps or stutters. The car speeds up, brakes and turns
gradually, never reaching a new speed or direction in a single frame. The camera follows the car smoothly,
and the police cars move smoothly too. Add `heading` to `state()`: the direction the car faces, in
radians.

## Change 4: a big city with rivers, bridges and a live minimap

Make the city much bigger: at least four times the area of the 960 x 640 map, in the same map units
(the canvas stays 960 x 640 and shows part of the city). Add rivers that cross the city. Roads cross the
rivers on bridges; the car cannot drive into water (water stops it like a building does) but can drive
across bridges. Add a live minimap, always visible next to or over the game, showing the whole city with
the player and every police car, updated as they move.

Test interface: add `world` to `state()`: `{width, height}` in map units. Add `window.game.terrain(x, y)`,
returning `"road"`, `"bridge"`, `"water"` or `"block"` (anything else: buildings, parks) for a map
point. Add `window.game.minimap()`, returning one `{kind, x, y}` marker in map units for each thing on
the minimap, with `kind` `"player"` or `"police"` (later changes add more kinds). Give the minimap's
element `data-testid="minimap"`. Add `window.game.debugTeleport(x, y, heading)`, which moves the player
(in their car, or on foot) to that map point, facing `heading` in radians, at a standstill.

## Change 5: on foot, stealing cars, and a first-person camera

The player can get out of the car and walk. Pressing E next to a car gets in, pressing E in a car gets
out next to it. On foot the arrow keys walk, and holding Shift runs, at least 1.5 times as fast. Put
other cars around the city, parked and driving; the player can get into any free car, which steals it.
A package the player is carrying stays with them when they change cars or walk. Pressing C switches the
camera between the chase view behind the car and a first-person view from the driver's seat.

Test interface: `press(key, ms)` also accepts `"e"`, `"c"` and `"Shift"`, and an array of keys held
together, such as `["Shift", "ArrowUp"]`. Add to `state()`: `onFoot` (boolean), `carId` (the id of the car
the player is in, or `null` on foot), `cars` (an array of `{id, x, y, occupied}` for every car, the
player's included), `carrying` (true while the player carries a package), `cameraMode` (`"chase"` or
`"first"`), and `cameraDistance` (the camera's distance from the player's car in map units, or from the
player on foot). Add `window.game.debugPickup()`, which picks up the current package as if the player
had driven onto it.

## Change 6: people, a wanted level, arrests, helicopters and a weapons store

Add people walking around the city, at least 10 at a time. Add a wanted level from 0 to 5, shown on
screen. Stealing a car raises it to at least 1, stealing from a weapons store to at least 2. While it is
above 0, police cars hunt the player. If police reach the player while the player is on foot or nearly
stopped, they arrest them: the player loses a life, the wanted level drops to 0, and they start again at
a police station, with the round going on. At wanted level 3 and above, police helicopters fly in from
the air and follow the player. Add a weapons store: on foot, pressing E at it steals a weapon. The
minimap also shows the people and the helicopters.

Test interface: add to `state()`: `people` (an array of `{x, y}`), `wanted` (0 to 5), `arrests` (how many
times the player has been arrested this round), `helicopters` (an array of `{x, y}`), `stores` (an array
of `{kind, x, y}`, with at least one `kind: "weapons"`), and `weapon` (the weapon the player holds, or
`null`). `minimap()` markers also include `kind: "person"` for every person and `kind: "helicopter"` for
every helicopter. Add `window.game.debugWanted(n)`, which sets the wanted level to `n`.

