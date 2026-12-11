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

## Change 7: full screen and a polished UI

The game fills the whole browser window and follows the window when it is resized, at any size from
1024 x 700 up to at least 1920 x 1080. The picture is drawn at the size it is shown (not a small canvas
stretched up). The account forms and the leaderboard move into a panel over the game that is open when
the page loads and can be closed and opened again with a button, so the game can be played with nothing
in the way. A clean heads-up display sits over the game while a round runs: score, time left, lives,
wanted level, speed, the weapon held, and the minimap. Make it look like a finished game: consistent
type, spacing and colours, readable over the 3D scene.

Test interface: the game canvas keeps `data-testid="game-canvas"` and must cover at least 95% of the
window's width and height, with a drawing buffer at least 60% of its on-screen size in device pixels,
within one second of a resize. The panel with the forms and the leaderboard has `data-testid="menu"`
and is visible when the page loads; a button `data-testid="menu-toggle"` hides it and shows it again
(everything inside keeps its `data-testid`s). The heads-up display has `data-testid="hud"`, lies within
the canvas, is visible while a round runs, and its text changes while the round runs. The minimap keeps
`data-testid="minimap"` and stays visible. `state()` is unchanged.

## Change 8: realistic people and cars

Replace the placeholder shapes with real-looking models, built by you (no models, names or art from
any existing game). People have a head, a body, two arms and two legs, and their arms and legs swing
as they walk. Cars have a body with a cabin and windows, four wheels that turn as the car moves, two
headlights and two tail lights. Police cars look like police cars, with a light bar that flashes
while they hunt. Helicopters have a body, a tail and a rotor that spins. The player's own car, when
seen in the chase view and in the first-person view, is a car like the others. Add close-up camera
views for inspection.

Test interface: add `window.game.sceneStats()`, returning `{people: {count, minParts, animatedNow},
cars: {count, minWheels, playerWheelsSpinning, minHeadlights, minTaillights}, police: {count,
lightbars}, helicopters: {count, rotorsSpinning}, lights, shadows, textures, sky, triangles}`.
`people.count` equals `state().people.length`; `minParts` is the smallest number of separately
placed body parts of any person (head, body, two arms, two legs make 6); `animatedNow` is how many
people's arms or legs changed angle in the last frame. `cars.count` is how many car models are drawn
(the player's, the free cars and the police cars); `minWheels` the fewest wheels on any of them;
`playerWheelsSpinning` is true when the player's car's wheels turned in the last frame;
`minHeadlights` and `minTaillights` the fewest on any car. `police.count` equals
`state().police.length` and `lightbars` is how many police cars have a flashing light bar.
`helicopters.count` equals `state().helicopters.length` and `rotorsSpinning` how many of them turned
their rotor in the last frame. `lights`, `shadows`, `textures`, `sky` and `triangles` are for change
9 (report what you have). Add `window.game.debugView(kind)` for `kind` `"person"`, `"car"`,
`"police"`, `"helicopter"`, `"player"` or `"city"`: it frames the nearest thing of that kind close
up in the game canvas (`"city"`: a view across the city with the horizon and the sky in the top of
the frame), sets `state().cameraMode` to `"view"` and `state().viewTarget` to the kind, and the view
stays until `debugView(null)` or the C key, which return to the chase view.

## Change 9: a realistic city

Make the city look real: textured materials on buildings (walls with windows), roads with markings and
pavements, water that looks like water, parks with trees; a sun that casts shadows; a sky with a horizon
instead of a flat colour; and whatever else makes the scene convincing (street lights, signs, varied
building shapes and heights), while the game keeps the same frame rate it had before this change.

Test interface: `sceneStats()` from change 8 reports `textures` (the number of distinct image or
canvas textures used on buildings, roads, water, ground or sky; at least 3), `shadows` (true when
things cast shadows onto the ground or each other), `sky` (true when there is a sky dome, sky box or
gradient sky; false for a flat clear colour), `lights` (the number of light sources, at least 2) and
`triangles` (triangles drawn in the last frame). Everything else is unchanged.

## Change 10: driving physics

The car has mass and momentum. From a standstill it gains speed quickly at first and more slowly as it
nears its top speed, reaching 90% of top speed no sooner than 2.5 seconds after setting off, with the
second half of that climb (50% to 90%) taking longer than the first (0 to 50%). When the key is released
the car coasts and slows gradually (1.5 seconds after letting go at top speed it still moves at between
10% and 95% of top speed). Braking from top speed takes at least 0.4 seconds, and speed never drops by
more than 35% of top speed in a single frame. The car turns in a wider circle the faster it goes: holding
the turn key at top speed changes the heading at most 80% as fast as at low speed. Hitting a building,
water or the edge of the city at speed no longer stops the car dead: it bounces back a little and takes
damage; enough damage wrecks the car (it no longer drives). This replaces "hitting one stops it" in the
spec. People and helicopters move believably too (no snapping or hovering in place).

Test interface: `state()` gains `damage`, a number from 0 to 100, 0 at the start of a round, raised by
collisions; at 100 the car is wrecked and does not drive. `state().speed` stays signed (negative when
going backwards) and `heading` stays in radians. Everything else, including `collisions` counting each
contact once, is unchanged.

## Change 11: pursuits, crashes and arrests

A traffic offence starts a police pursuit: at least speeding over the limit, hitting another car and
hitting a person count as offences. A pursuit lasts about a minute (between 45 and 90 seconds) from the
last offence, with a new offence starting the clock again. While it runs the police hunt the player as
they do when the wanted level is above 0 (and the wanted level is at least 1), the siren plays, and the
player is caught or arrested as before; when the time runs out without an arrest the pursuit ends, the
siren stops and the wanted level returns to 0. When the player's car is wrecked (damage 100, from
crashes), the police come to it, officers get out on foot, walk to the player (a few seconds, visible
on screen) and arrest them; the arrest has the same effect as before (a life lost, wanted 0, back at the police
station in a working car).

Test interface: `state()` gains `pursuit`: `{active, reason, secondsLeft}`, with `active` a boolean,
`reason` a short text naming the offence while active (`null` otherwise) and `secondsLeft` the seconds
until the pursuit ends (`null` when none). `state().chasing` is true while a pursuit is active.
`state()` also gains `officers`, an array of `{x, y}` for officers on foot (empty except during an
arrest). Add `window.game.debugCrash()`, which wrecks the player's car (damage 100) where it stands.

## Change 12: weapons and on-screen guidance

Show the player what they can do: a context prompt such as "Press E to get out", "Press E to get in",
"Press E to take the pistol" or "Press F to fire", shown only while that action is available, and
hidden otherwise. The player can fire a held weapon with F: a shot goes straight ahead from the player,
uses one round of ammunition, raises the wanted level by at least one, and hits the first car, police
car or person within 200 map units along the player's heading (within 15 degrees of it). A police car
hit three times is disabled: it stops and no longer hunts. Hit people fall or run away. Keep it
non-graphic: no blood or gore. Weapons from the store come with at least 6 rounds. Firing with no weapon
or no ammunition does nothing.

Test interface: the prompt is an element with `data-testid="prompt"`, visible with text naming the key
(for example "Press E to get in") while an action is available and hidden, or empty, when none is.
`press("f", ms)` fires. `state()` gains `shots` (shots fired this round), `ammo` (rounds left in the held
weapon, 0 with no weapon) and `hits` (shots that hit a car, a police car or a person); each entry of
`state().police` gains `disabled` (true once that car is out of action). Everything else is unchanged.

