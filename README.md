# Ember

**Your Claude Code sessions, on the MacBook Pro's Touch Bar.**

[![Build](../../actions/workflows/build.yml/badge.svg)](../../actions/workflows/build.yml)

<img src="docs/ember.webp" width="800" alt="A MacBook Pro in the dark. The mascot walks along the token chart as sparks fly, the strip turns blue to say Checkout redesign needs your OK, brightness slides down and up, then the whole keyboard.">

You start Claude on something, switch to another window, and then wonder: is it done? Is it stuck
waiting for me? Will my limit last until tonight? Ember answers all three on the strip above your
keyboard, without you switching back.

- **See it work.** What Claude is doing, for how long, and how many tokens it is using.
- **Know when it needs you.** The mascot waves, and you can approve short commands with your fingerprint.
- **Never be surprised by a limit.** Your 5-hour and weekly use, and whether it will last at this pace.
- **Keep your Mac's controls.** Brightness, volume and your next meeting are still there.

It works with Claude Code in the terminal and in the desktop app. It is free, native, and makes no
network requests of its own.

```sh
git clone https://github.com/platinnn/ember.git && cd ember && ./install.sh
```

[Which Macs](#which-macs) · [Install](#install) · [Settings](#settings) · [Touch ID](#approving-with-touch-id) · [Privacy](#what-it-reads-and-changes) · [Security](SECURITY.md) · [Design](DESIGN.md)

## What is on the strip

![Ember on the Touch Bar: a session at work, sparks as one finishes, Claude asking to run a command, then the session list and the volume slider](docs/demo.gif)

- **The mascot.** He types while Claude works, sweats when tokens burn fast, waves when Claude
  needs you and walks along the chart when he has time. When a session finishes he cheers and
  sparks fly along the strip.
- **Sessions.** One mark each, up to seven: orange is working, blue is waiting for you. Tap the mascot for the
  list, with how full each session's memory is, and tap a session to open it. Swipe, or use the
  arrows, when there are more than fit.
- **Tokens.** Five-minute bars. Slide a finger along them to read any moment.
- **Plan limits.** Your 5-hour and weekly use. The white mark is how much of the time has gone.
  Green will last. Amber will run out early or is nearly gone, and red is both.
- **Your next meeting**, from an hour before, with a Join button for the last ten minutes when the
  invitation has a link. It goes away once you are on the call (on macOS 13, once you tap Join).
- **Brightness and volume.** Each shows its level. Press and slide in one go, or tap to open the
  slider and tap again to go back. Grab the handle to slide to any level; − and + go to the next 10%.

Everything lights up under your finger, and nothing opens until you lift it. Slide to correct a miss,
or slide onto the chart to cancel. Only brightness and volume act at once. A soft key sound goes with
each touch. It follows macOS: the alert volume, and **Play user interface sound effects**, in the Mac's
Sound settings.

There are also a few surprises. Go looking for them before you open
[the file that explains them](Sources/Eggs.swift).

## Which Macs

| MacBook Pro | macOS | Status |
|---|---|---|
| 13-inch, M1 (2020) | 27 | Tested |
| 13-inch, M2 (2022) | 13.5 or later | Same strip and Esc key, not tested |
| 16-inch, 2019, and 13-inch Intel, 2020 | 13.5 or later | Same strip and Esc key, not tested |
| 13- and 15-inch, 2017 to 2019 | 13.5 or later | Wider strip. Ember adds an Esc key, not tested |

If yours is not tested yet, please [say how it went](../../issues/new?template=my-mac.yml). It takes a minute.

On Macs without a physical Esc key, Ember covers the one on the strip, so it draws its own:

![The same strip with an Esc key on the left](docs/strip-with-esc.png)

The first tap asks for Accessibility access, which macOS requires for pressing a key on your
behalf. Until you allow it, a tap brings back the system's own Esc.

## Install

You need [Claude Code](https://code.claude.com/docs/en/setup) and Apple's free Command Line Tools
(`xcode-select --install`). Ember is built on your own Mac, which takes about half a minute.

```sh
git clone https://github.com/platinnn/ember.git
cd ember
./install.sh
```

To update, run `git pull` and `./install.sh` again. To remove everything, run `./uninstall.sh`.

## Settings

Click the flame in the menu bar, then **Settings**. It shows what is connected, with a button for
anything that is missing:

- **Claude Code** is found by itself. There is no sign-in, and Ember never asks for your Claude account.
- **Plan limits** need a small plugin in Claude Code. The installer adds it, or click **Connect**.
- **Calendar** is this Mac's own, and **Next meeting** needs it. For Google or Outlook, click **Add account** and add it to your Mac.
  macOS asks again after an update of Ember, because it allows one exact build at a time. The same goes for
  the Esc key on Macs that need it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
  <img src="docs/settings-light.png" width="480" alt="Ember's settings window">
</picture>

## Approving with Touch ID

This is off until you turn it on in the settings.

1. Claude asks to run a command, and the strip shows it in full.
2. Tap **Allow**.
3. macOS asks for your fingerprint and shows the command again. A match approves that one command.

Only short, single-line commands can be approved this way. Everything else shows **Open**. Claude
Code's own dialog appears as well, and you can answer in either place.

> **If a Touch ID prompt appears and you did not just tap Allow, cancel it.** Read the command
> every time. [SECURITY.md](SECURITY.md) explains what this protects against and what it does not.

## What it reads and changes

| | |
|---|---|
| Reads | Session status and token counts from `~/.claude`. Your calendar, if you allow it. Around a meeting, whether an app is using the microphone. It never listens. |
| Writes | `~/Library/Application Support/Ember`: percentages, and waiting commands until they are answered. Its own preferences, and its click sounds in the temporary folder. A copy of `~/.claude/settings.json` each time you turn approvals on or off. |
| Adds to Claude Code | The `ember-limits` plugin. One hook, only if you turn on approvals. |
| Sends | Nothing. |

Message text in your logs is never kept or shown. Ember does not read your Claude login.

## Good to know

- It uses private Apple features, as every full-width Touch Bar app must. A macOS update could break it.
- It relies on files Claude Code keeps for itself, so a Claude Code update could too.
- Limits come from Claude Code on this Mac. They fade when they are more than half an hour old, unless they are a warning.
- It reads `~/.claude`. If you moved that with `CLAUDE_CONFIG_DIR`, Ember does not see your sessions yet.
- It takes over the whole strip. **Show System Controls** in the menu gives it back.
- If macOS takes the strip back, Ember returns within 15 seconds. Opening Ember again brings it back at once.

## Contributing

The most useful thing you can do is try Ember on a Mac from the table above and
[report back](../../issues/new?template=my-mac.yml). Fixes and ideas are welcome too.

```sh
./build.sh                                                  # build Ember.app here
EMBER_STRIP=1085 Ember.app/Contents/MacOS/Ember             # the wider strip, in a window
Ember.app/Contents/MacOS/Ember --status                     # what it found, for bug reports
python3 tests/approvals.py                                  # after a build
```

Everything is plain Swift, with no packages to install.

[DESIGN.md](DESIGN.md) has the rules for shapes, colour and type. Read it before adding something to
the strip. Motion follows [Emil Kowalski](https://emilkowal.ski)'s rules on what should move and how fast, with
timings from [transitions.dev](https://transitions.dev). Neither is involved in this project.

## Licence

[MIT](LICENSE). Ember is an independent project. It is not made, endorsed or supported by Anthropic
or Apple. Claude is a trademark of Anthropic. Touch Bar, Touch ID and MacBook Pro are trademarks of Apple.

The video at the top is a 3D render, and what the strip shows in it was recorded from Ember. It uses
[Macbook Pro 13 inch 2020](https://sketchfab.com/3d-models/macbook-pro-13-inch-2020-efab224280fd4c3993c808107f7c0b38)
by timblewee, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), with new keys, materials and light.
