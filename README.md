# AutoRunSteer

Steer your autorun with the camera stick (or, if you'd rather, one-handed with the left stick) in
**World of Warcraft: Forever**'s gamepad mode.

Out of the box, the gamepad camera only turns your character while you're moving the left stick, so
during autorun the right stick just swings the camera around and you can't change direction without
cancelling the run. AutoRunSteer adds a simple gesture for it:

- **Tap** the autorun button: plain autorun, the sticks work as usual.
- **Tap and keep holding** the autorun button for about half a second: autorun starts in steering
  mode. You get a short controller rumble and an "Autorun steering on" message.
- In steering mode your character turns with the camera stick, so you steer the run where you look.
  The left stick works as usual: it strafes, and pulling it back stops the run.
- Steering mode lasts until the run stops: pull the left stick back, press autorun again, or stop
  some other way (a movement key, a loading screen).

That's the Default control scheme: AutoRunSteer leaves your controller layout as the game has it, so
the radial menu, flyouts and everything else work as usual while you steer, in combat too. The
Alternative scheme (below) is 1.5's: only autorun again stops the run.

`/autorunsteer turnspeed <0.1 – 20>` (or the options page's turn speed slider) sets how fast you
turn (default 1).

The first time you log in, a short introduction shows what it does and lets you pick the steering
stick and the control scheme. Options → AddOns → AutoRunSteer has a button to show it again (or type
`/autorunsteer intro`).

## Steering with the left stick

If you'd rather steer with one hand, set **Steering stick** to *Left stick* in Options → AddOns →
AutoRunSteer, or type `/autorunsteer stick 2`. While you steer, left/right on the left stick then
turns your character instead of strafing, and turning never slows you to a walk. The camera stick
only moves the camera, in combat too, so you can look around while you run. Pushing or pulling the
left stick still stops the run, as it does without steering, so keep your thumb level as you turn
(or set Ignore Left Stick Forward, below).

With autorun on the left stick click, it all works with the left hand: hold the click to start
steering, push the stick sideways to steer, click again to stop.

## Control schemes

Pick one under **Control scheme** in Options → AddOns → AutoRunSteer or the introduction, or type
`/autorunsteer scheme 1` (Default) or `/autorunsteer scheme 2` (Alternative):

- **Default** (as in 1.4): your controls stay the game's, so pressing the left stick forward or back,
  or clicking it, disengages autorun, as it does without steering. Set **Ignore Left Stick Forward**
  (off by default) to *Left stick only* (`/autorunsteer ignoreforward 1`) and, while the left stick
  steers, pushing it forward no longer ends the run (nor slows it to a walk); pulling it back about a
  third still does. *Both sticks* (`2`) does the same whichever stick steers - but with the camera
  stick steering, the left stick is the one you move with, and its forward only works again once
  you stop moving. It works through a controller layout while you steer, so not in combat (the game
  doesn't let addons change the layout then).
- **Alternative** (as in 1.5): only autorun again (pressing the left stick down) disengages autorun,
  and no stick moves you while you steer. Left/right on the steering stick turns you and its up/down
  aims the camera; left/right on the other stick orbits the camera (the left stick when the camera
  stick steers, the right stick when the left stick steers). While the radial menu, a flyout or a
  panel that scrolls with the right stick is up, the right stick picks in it and the camera holds still
  (the game lets nothing else move it meanwhile): steering with the left stick, you steer on; steering
  with the camera stick, the run goes straight. In combat, you steer the Default way until it ends.

## How it works

It never changes your saved settings. While you steer with the camera stick, it temporarily holds
the game's "Turn Player with Camera" setting at "always" (and, once you've picked a turn speed, sets
the camera's turn speed to it, up to 5). While you steer with the left stick, it temporarily turns
on the game's tank-turn setting at the turn speed, sets the run threshold to 0, holds "Turn Player
with Camera" at "when moving" and holds Follow Camera off, so the camera stick looks around freely (the
Alternative scheme does the same). All of it goes back the moment steering ends. Without the tank-turn
setting, the camera stick steers, and the options page says so.

The Alternative scheme also uses a controller layout while you steer, which puts the sticks that way
(the steering stick tank-turns). The game doesn't let addons change the controller layout in combat,
so the layout comes out when combat starts and goes back in when it ends. The game saves the layout to
`WTF\GamePadConfig_AddOns.json`: if the game closes while you steer, the addon removes it at your next
login; if you've removed the addon by then and your sticks are mixed up, delete that file. Without a
controller layout the game lets the addon change, the Alternative scheme steers the Default way, and
says so.

## Install

- **CurseForge app:** search for *Autorun Steer* with *World of Warcraft: Forever* selected, or open
  [its CurseForge page](https://www.curseforge.com/wow/addons/autorun-steer).
- **Manually:** download `AutoRunSteer-<version>-forever.zip` from the
  [latest release](https://github.com/sememtac/AutoRunSteer/releases/latest) and extract it into
  `World of Warcraft\_forever_\Interface\AddOns\`, so you end up with
  `...\AddOns\AutoRunSteer\AutoRunSteer.toc`. Restart the game (a `/reload` doesn't pick up new addons).

## Commands

| Command | What it does |
|---|---|
| `/autorunsteer` | Turn the addon on/off |
| `/autorunsteer on` / `off` | Turn it on or off |
| `/autorunsteer hold 0.8` | How long to hold the button before steering kicks in (0.2 – 2 seconds, default 0.5) |
| `/autorunsteer stick 1` / `2` | Steering stick: 1 = right (the default), 2 = left (`leftstick on` / `off` from 1.4 still works) |
| `/autorunsteer scheme 1` / `2` | Control scheme: 1 = Default (the default), 2 = Alternative |
| `/autorunsteer ignoreforward 0` / `1` / `2` | Ignore Left Stick Forward (Default scheme): 0 = off (the default), 1 = left stick only (while it steers), 2 = both sticks (whichever steers) |
| `/autorunsteer turnspeed 2` | How fast you turn while steering, with either stick (0.1 – 20, default 1) |
| `/autorunsteer systemtext 0` / `1` | Display System Text: AutoRunSteer's own messages in chat (combat, the controller layout, what this client can't do), 0 = off (the default), 1 = on. Chat commands always answer |
| `/autorunsteer status` | Show the current state and which button it sees bound to autorun |
| `/autorunsteer intro` | Show the introduction again |

All of these except `status` are also in Options → AddOns → AutoRunSteer, which lists the commands too.
There, hold time and turn speed are sliders: drag them, or press their < > arrows (with a controller,
the D-pad goes to an arrow and A steps: 0.1 seconds, or half a turn speed).

## Works best with

Options → Gameplay → Gamepad → Camera:

- **Movement Face Angle** and **Movement Face Angle Combat** at 180, so forward follows the camera and
  left/right strafe.
- **Turn Player with Camera** set to "Player turns with camera when moving", so the camera only orbits
  while you stand still.

## Troubleshooting

If holding the button doesn't turn steering on, do one long hold, then run `/autorunsteer status` and
open an issue with the line it prints (it shows the button it sees bound to autorun, and what the game
lets the addon change). Turning on **Display System Text** shows AutoRunSteer's own messages in chat,
such as what this client can't do.

## Testing

`tests/run.sh` runs the stub tests (needs `luajit`, or Neovim for `nvim -l`).

In game, before a release (`/console scriptErrors 1` and `/console taintLog 1` first):

1. Camera stick steering (`/autorunsteer stick 1`): a quick tap is a plain autorun with the
   sticks as usual. Tap and hold: the camera stick turns you, the left stick strafes, and pulling it
   back stops the run. While steering, open the radial menu and a crossbar flyout: the right stick
   picks, and the run goes on. Once in combat too.
2. Left stick steering (`/autorunsteer stick 2`): left/right on the left stick turns you without
   slowing to a walk; the camera stick swings and tilts the camera without turning you, in combat
   too (also with "Turn Player with Camera" at the game's default); pushing or pulling the left
   stick stops the run. On foot and mounted; `turnspeed` changes the speed at once on either stick.
3. After stopping, `/autorunsteer status` shows the four settings back to yours. A cast while
   steering changes nothing.
4. Alternative scheme (`/autorunsteer scheme 2`), with each stick: the steering stick turns
   you and aims the camera, the other stick orbits it, and only autorun again ends the run. The radial
   menu and a crossbar flyout mid-steer: the right stick picks; the left stick steers on (left stick
   steering) or does nothing (camera stick steering); no stick ends the run; steering and orbiting come
   back when it closes. Into combat mid-steer: one chat note, steering the default way, the layout back
   after combat. Switch the scheme mid-steer both ways. After stopping, `status` shows `layout=nil`.
5. Ignore Left Stick Forward, Default scheme. Left stick only (`/autorunsteer ignoreforward 1`), the
   left stick steering: the character doesn't creep or turn with the stick at rest; a forward push
   does nothing, a diagonal only turns, a pull back of about a third stops the run; the camera stick
   still only moves the camera. Into combat mid-steer: forward stops the run again, and works again
   after. After stopping, `status` shows `layout=nil`. Left stick only with the camera stick steering:
   forward ends the run as usual, and `status` mid-steer shows `layout=nil`. Both sticks
   (`ignoreforward 2`), the camera stick steering: a forward push does nothing, a diagonal only
   strafes, a slight push never slows the run to a walk, a pull back of about a third stops it, and
   forward works again once you stop moving.
6. `stick`, `scheme`, `systemtext` and a bare `/autorunsteer` each flip, then flip back, and `ignoreforward` steps
   through off, left stick only and both sticks; a wrong number (`stick 3`) says which it takes; 1.4's `leftstick on`
   / `off` still works.
7. The options page with the controller: the D-pad goes down Enable, hold time, steering stick,
   control scheme, Ignore Left Stick Forward, turn speed, Display System Text, Show Introduction and reaches every control,
   including the sliders' < >
   arrows (A steps); A on a dropdown picks the next choice without opening a menu, and the scheme
   lines under the control scheme dropdown swap which is bright; with Alternative picked, the Ignore
   Left Stick Forward dropdown is greyed out and A on it changes nothing;
   and after toggling, stepping, Defaults and closing with B, the interact icon and RB targeting
   still work.
8. The introduction: `/run AutoRunSteerDB.introSeen = nil`, then log out and in: it shows after 3
   seconds, with the D-pad cursor on the steering stick dropdown; A switches the stick and the lines
   follow; down goes to the control scheme, then Done; nothing overlaps; Done, the X or B closes it for good. From the options page's button it opens over Options; B goes back to
   Options, and after closing Options the interact icon and RB targeting still work. Combat closes it
   and it comes back after.

## License

[MIT](LICENSE)
