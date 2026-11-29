# AutoRunSteer

Steer your autorun with the camera stick (or, optionally, the left stick) in **World of Warcraft:
Forever**'s gamepad mode.

Out of the box, the gamepad camera only turns your character while you're moving the left stick, so
during autorun the right stick just swings the camera around and you can't change direction without
cancelling the run. AutoRunSteer adds a simple gesture for it:

- **Tap** the autorun button: plain autorun, the camera stick only moves the camera.
- **Tap and keep holding** the autorun button for about half a second: autorun starts and the camera
  stick now steers it. You get a short controller rumble and an "Autorun steering on" message.
- Steering ends by itself when the autorun does (you stop, toggle autorun off, or press forward/back).

It does the same while you cast: during a cast or channel the camera stick turns your character
(turning doesn't interrupt a cast), and once the cast ends it only moves the camera again. The game's
own "moving, combat or casting" option also turns you whenever you're in combat; this only does it
during the cast. `/autorunsteer cast off` turns this part off.

It never changes your saved settings: while steering or casting, it temporarily switches the game's
"Turn Player with Camera" option to "always" and puts it back the moment the autorun or cast ends.

## Steering with the left stick

If you'd rather steer with one hand, the left stick can do the steering instead of the camera stick.
Turn on **Steer with the left stick** in Options → AddOns → AutoRunSteer, or type
`/autorunsteer leftstick`. It's off by default.

- Start steering the same way: tap and keep holding the autorun button.
- While you steer, left/right on the left stick turns your character instead of strafing, and the
  camera stick only moves the camera. It's one stick or the other, never both.
- Pushing the left stick forward or back can still end the autorun, as it normally does, so keep your
  push sideways.
- `/autorunsteer turnspeed <0.1 – 20>` (or the page's turn speed buttons) sets how fast it turns
  (default 1).
- Turning while you cast still uses the camera stick. Forward or back on the left stick would
  interrupt the cast.

For true one-handed play, bind Toggle Autorun (in the game's key bindings, under movement) to a
button your left hand can reach without the stick, such as a D-pad direction. If autorun is on the
left stick click, clicking the stick while you steer turns the autorun off.

It uses the game's own tank-turn setting, temporarily, the same way as above. If the game doesn't
allow that, the camera stick steers instead, and the options page says why.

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
| `/autorunsteer cast` | Turn casting with the camera stick on/off (`cast on` / `cast off`; on by default) |
| `/autorunsteer leftstick` | Steer with the left stick instead of the camera stick, on/off (`leftstick on` / `leftstick off`; off by default) |
| `/autorunsteer turnspeed 2` | How fast the left stick turns you while steering (0.1 – 20, default 1) |
| `/autorunsteer status` | Show the current state and which button it sees bound to autorun |
| `/autorunsteer debug` | Print what happens on each autorun press and cast (for troubleshooting) |

All of these except `status` and `debug` are also in Options → AddOns → AutoRunSteer.

## Works best with

Options → Gameplay → Gamepad → Camera:

- **Movement Face Angle** and **Movement Face Angle Combat** at 180, so forward follows the camera and
  left/right strafe.
- **Turn Player with Camera** set to "Player turns with camera when moving", so the camera only orbits
  while you stand still.

## Troubleshooting

If holding the button doesn't turn steering on, run `/autorunsteer debug`, do one long hold, and open
an issue with the chat lines it prints.

## Testing

`tests/run.sh` runs the stub tests (needs `luajit`, or Neovim for `nvim -l`).

In game, before a release (`/console scriptErrors 1` and `/console taintLog 1` first):

1. Camera stick steering: a quick tap is a plain autorun; tap and hold steers with the camera stick;
   forward or back ends it.
2. Left stick steering (`/autorunsteer leftstick on`): tap and hold says "(left stick)", left/right
   turns you on foot and mounted, the camera stick only moves the camera, `turnspeed` changes the
   speed at once, and after stopping `/autorunsteer status` shows `GamePadTankTurnSpeed` back at 0.
3. Casting while steering: the camera stick turns you during the cast.
4. `cast`, `leftstick` and a bare `/autorunsteer` each flip on, then off.
5. The options page with the controller: the D-pad reaches every control, and after toggling,
   stepping, Defaults and closing with B, the interact icon and RB targeting still work.

## License

[MIT](LICENSE)
