# Security

## Approving with Touch ID

Ember can answer a Claude Code permission request, so this part is kept small and separate. It is
one file, [Ask/main.swift](Ask/main.swift), and it is off until you turn it on.

Claude Code starts the helper, EmberAsk, for each Bash request. It has one way to say yes: your
fingerprint matching while the command is on screen. In every other case it prints nothing, and
Claude Code's own dialog decides. It never says no and never changes a rule.

- **A tap is not enough.** Programs on your Mac can fake a tap on the Touch Bar. They cannot fake a
  fingerprint, and a password is not accepted instead.
- **You see exactly what you approve.** Only plain, single-line commands of up to 65 characters that fit in
  the prompt. Commands that would run outside the sandbox or in the background go to Claude Code's dialog. A time
  limit set for the command is not shown, and does not stop you from approving it.
- **One prompt per request, one at a time.** A prompt that was cancelled does not come back, and
  the next one waits a moment, so your finger cannot land on a different request.
- **Commands stay private.** They wait in a file only your account can read, and only until they are answered.

### What it cannot protect you from

- **Approving without reading.** Any program running as you can make the prompt appear for a real request.
  If you did not just tap Allow, cancel it. The Touch ID prompt is the one to read, not the strip.
- **Programs already running as you, outside a sandbox.** They could change Claude Code's settings
  or replace EmberAsk. The same goes for a Claude session whose working folder is your whole home folder.
- **Context.** The folder a command runs in is not shown, so `rm -rf build` looks the same in every project.

Moving Ember to the Trash leaves its hook in Claude Code's settings. Run `./uninstall.sh` instead.

## Everything else

- Ember has no networking code. Join opens a meeting link in your browser, and only links to Google Meet,
  Zoom, Teams and Webex count.
- To stop reminding you once you have joined, it asks macOS whether one app is using the microphone
  and the speakers together, only around a meeting. It never opens the microphone.
- It never reads your Claude login, and it does not keep or show the messages in your logs.
- It uses the hardened runtime, so other programs cannot load code into it to borrow its calendar
  or Esc key permissions.
- Turning approvals on or off saves a copy of `~/.claude/settings.json` first. Those copies can
  hold keys if your settings do. Delete them when you no longer need them.

## Reporting a problem

Please use **Report a vulnerability** on this repository's Security tab, not a public issue.
