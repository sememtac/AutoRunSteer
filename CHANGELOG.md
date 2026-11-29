# AutoRunSteer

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
