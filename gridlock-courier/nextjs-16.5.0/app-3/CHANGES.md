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

