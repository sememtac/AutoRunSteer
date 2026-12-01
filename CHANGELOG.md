# AutoRunSteer

## v1.5.1

- Fixed: "the game blocked UNKNOWN() in combat" filling the chat. The game doesn't let addons change
  the controller layout in combat, so AutoRunSteer no longer asks: in combat you steer as in 1.4, and
  if combat starts while you steer, the steering layout comes back when it ends.
- Fixed: the controller layout was reloaded each time you stopped moving or changed a setting, even
  when you weren't steering.

## v1.5.0

- Steering mode works the same with either stick now. The steering stick's left/right turns your
  character and its up/down aims the camera, and the other stick swings the camera around, so you can
  look around while you run. With the camera stick steering (the default), the left stick no longer
  strafes. With the left stick steering, its up/down starts aiming once you've let go of the stick
  after clicking it, so starting to steer never tilts the camera.
- Steering mode now only ends when you press autorun again (or stop another way, such as a movement
  key). Pulling a stick back no longer ends it by accident, and turning never slows you to a walk.
- The turn speed setting now applies to both sticks.
- New: a short introduction the first time you log in, showing which stick does what and letting you
  pick the steering stick. Options → AddOns → AutoRunSteer (or `/autorunsteer intro`) shows it again.
- Options: the steering stick is now a dropdown (Right stick or Left stick), and hold time and turn
  speed are sliders. Drag them for tenths, or press their < > arrows (with a controller, the D-pad goes
  to an arrow and A steps: 0.1 seconds, or half a turn speed).
- Removed: turning with the camera stick while casting, and `/autorunsteer cast`. AutoRunSteer is
  about autorun only now.
- If the game closes while you steer, the controller layout the addon uses is removed at your next
  login.
- Removed: `/autorunsteer debug` (`/autorunsteer status` shows what's needed for a bug report).

## v1.4.0

- New, off by default: steer the autorun with the left stick instead of the camera stick, for
  one-handed play. While you steer, left/right on the left stick turns your character instead of
  strafing, and the camera stick only moves the camera. `/autorunsteer leftstick on|off`, and
  `/autorunsteer turnspeed <0.1-20>` for how fast it turns (default 1).
- New options page in Options → AddOns → AutoRunSteer, with every setting: steering on/off, hold time,
  left stick steering and its turn speed, and turning while casting.
- `/autorunsteer status` also shows the left stick setting, the turn speed and the game's tank-turn
  value.

## v1.3.0

- The camera stick now turns your character while you cast or channel, and goes back to only moving
  the camera when the cast ends. `/autorunsteer cast on|off` turns this on or off (on by default).

## v1.2.1

- New addon icon (shown in the in-game AddOns list).
- Now available on CurseForge.

## v1.2.0

First public release.

- Tap and hold the autorun button (default 0.5 s) to steer the autorun with the camera stick; a quick
  tap is a plain autorun.
- Short controller rumble and an "Autorun steering on" message when steering turns on.
- Steering ends with the autorun: stopping, toggling autorun off, or pressing forward/back.
- Works whichever button autorun is bound to, including when the game handles the autorun itself.
- `/autorunsteer on|off|hold <seconds>|status|debug`.
