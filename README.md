# AutoRunSteer

Steer your autorun with the camera stick (or, optionally, the left stick) in **World of Warcraft:
Forever**'s gamepad mode, and look around with the other one.

Out of the box, the gamepad camera only turns your character while you're moving the left stick, so
during autorun the right stick just swings the camera around and you can't change direction without
cancelling the run. AutoRunSteer adds a simple gesture for it:

- **Tap** the autorun button: plain autorun, the sticks work as usual.
- **Tap and keep holding** the autorun button for about half a second: autorun starts in steering
  mode. You get a short controller rumble and an "Autorun steering on" message.
- In steering mode, left/right on the camera stick turns your character and up/down aims the camera
  up and down, and left/right on the left stick swings the camera around, so you can look around
  while you run. Neither stick moves you, and turning never slows you to a walk.
- Steering mode lasts until you press autorun again (or stop some other way: a movement key, a
  loading screen). Pushing a stick can't end it by accident.

`/autorunsteer turnspeed <0.1 – 20>` (or the options page's turn speed slider) sets how fast you
turn (default 1).

The first time you log in, a short introduction shows what it does and lets you pick the steering
stick. Options → AddOns → AutoRunSteer has a button to show it again (or type `/autorunsteer intro`).

## Steering with the left stick

If you'd rather steer with one hand, set **Steering stick** to *Left stick* in Options → AddOns →
AutoRunSteer, or type `/autorunsteer leftstick`. Steering mode is then mirrored: left/right on the
left stick turns you, up/down on it aims the camera, and the camera stick looks around.

With autorun on the left stick click, it all works with the left hand: hold the click to start
steering, push the stick sideways to steer, click again to stop.

## How it works

It never changes your saved settings. While you steer, it temporarily turns on the game's tank-turn
setting (so the steering stick turns you rather than moving you sideways) and sets the run threshold
to 0, and it uses a controller layout that puts movement's left/right and the camera's up/down on the
steering stick, the camera's left/right on the other stick, and takes movement's up/down away. All
of it goes back the moment steering ends.

The game saves the controller layout to `WTF\GamePadConfig_AddOns.json`. If the game closes
while you steer, the addon removes it at your next login; if you've removed the addon by then and your
sticks are mixed up, delete that file. On a controller with a touchpad, moving a finger up or down on
the touchpad moves you while you steer.

In combat the game doesn't let addons change the controller layout, so the addon doesn't ask: if
combat starts while you steer, the layout comes out just before, and it goes back in when combat ends.
A run in combat, or one where the game won't take the layout (it says so in chat), steers as in 1.4: the camera stick turns you through "Turn Player with Camera" (the turn speed
then sets the game's camera speed, up to 5, once you've picked one), and the left stick turns you but
pushing it up or down can end the run. Without the tank-turn setting, the camera stick steers that
way every time, and the options page says so.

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
| `/autorunsteer leftstick` | Steer with the left stick instead of the camera stick, on/off (`leftstick on` / `leftstick off`; off by default) |
| `/autorunsteer turnspeed 2` | How fast you turn while steering, with either stick (0.1 – 20, default 1) |
| `/autorunsteer status` | Show the current state and which button it sees bound to autorun |
| `/autorunsteer intro` | Show the introduction again |

All of these except `status` are also in Options → AddOns → AutoRunSteer.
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
lets the addon change).

## Testing

`tests/run.sh` runs the stub tests (needs `luajit`, or Neovim for `nvim -l`).

In game, before a release (`/console scriptErrors 1` and `/console taintLog 1` first):

1. Camera stick steering (`/autorunsteer leftstick off`): a quick tap is a plain autorun with the
   sticks as usual. Tap and hold: left/right on the camera stick turns you, up/down on it aims the
   camera, the left stick swings the camera around, and pushing either stick never ends the run;
   autorun again does. While steering, `/autorunsteer status` shows `layout=right`.
2. Left stick steering (`/autorunsteer leftstick on`): the same, mirrored. On foot and mounted;
   `turnspeed` changes the speed at once on either stick. After stopping, `/autorunsteer status`
   shows `layout=nil` and the tank-turn and run-threshold values back to yours. Once in combat too.
3. A cast while steering changes nothing.
4. `leftstick` and a bare `/autorunsteer` each flip on, then off.
5. The options page with the controller: the D-pad reaches every control, including the sliders' < >
   arrows (A steps); A on the steering stick dropdown picks the other stick without opening a menu;
   and after toggling, stepping, Defaults and closing with B, the interact icon and RB targeting
   still work.
6. The introduction: `/run AutoRunSteerDB.introSeen = nil`, then log out and in: it shows after 3
   seconds, with the D-pad cursor on the steering stick dropdown; A switches the stick and the line
   above it follows; down goes to Done; Done, the X or B closes it for good. From the options page's button it opens over Options; B goes back to
   Options, and after closing Options the interact icon and RB targeting still work. Combat closes it
   and it comes back after.

## License

[MIT](LICENSE)
