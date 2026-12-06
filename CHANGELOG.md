# AutoRunSteer

## v1.6.2

- Ignore Left Stick Forward is a dropdown now: Off, Left stick only (while the left stick steers) or
  Both sticks (whichever stick steers); `/autorunsteer ignoreforward 0`, `1` or `2`. If you had it
  on, it's Left stick only.
- Fixed: with the camera stick steering, Ignore Left Stick Forward could leave you stuck in the run:
  the left stick is the one you move with then, and its forward stayed ignored until you came to a
  full stop. Left stick only leaves the camera stick's steering alone; pick Both sticks to have it
  there too.

## v1.6.1

- New, off by default: Ignore Left Stick Forward, in Options → AddOns → AutoRunSteer
  (`/autorunsteer ignoreforward 0` or `1`). With the Default scheme, pushing the left stick forward
  no longer ends a steered run, and a slight push no longer slows it to a walk; pulling it back about
  a third still stops it. It works through a controller layout while you steer, so not in combat:
  the game doesn't let addons change the layout then. In Options it's greyed out while the
  Alternative scheme is picked.
- While you steer tank-style (with the left stick, or the Alternative scheme), the game's Follow
  Camera is held off, so the camera you look around with doesn't swing back behind you. Your setting
  is back the moment steering ends.

## v1.6.0

- New: a control scheme option, in the introduction and in Options → AddOns → AutoRunSteer
  (`/autorunsteer scheme 1` or `2`).
  - Default (as in 1.4, now the default): your controls stay the game's, so pressing the left stick
    forward or back, or clicking it, disengages autorun. Steering with the camera stick, your
    character turns with the camera and the left stick strafes. Steering with the left stick, left/right on it turns you and
    the camera stick looks around without turning you, in combat too.
  - Alternative (as in 1.5): only autorun again (pressing the left stick down) disengages autorun.
    The steering stick turns you and aims the camera, and the other stick orbits the camera. If you
    liked 1.5's steering, pick this.
- Fixed: while you steered, the radial menu and flyouts got the wrong stick, so the right stick
  turned you instead of picking. Now the right stick picks in them. With the Alternative scheme, the
  camera holds still meanwhile (the game lets nothing else move it): steering with the left stick,
  you steer on; steering with the camera stick, the run goes straight.
- New: Display System Text (off by default), in Options → AddOns → AutoRunSteer or
  `/autorunsteer systemtext 0` or `1`. AutoRunSteer's own chat messages (combat, the controller
  layout, what your client can't do) now only show with it on; chat commands always answer. The combat message is
  shorter: "In combat, reverting to default controller layout."
- Options: the page lists every chat command and what it does.
- Chat commands: `/autorunsteer stick 1` (right) or `2` (left) picks the steering stick (1.4's
  `leftstick on` / `off` still works).
- The introduction shows once more at your next login, to show the control scheme option.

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
