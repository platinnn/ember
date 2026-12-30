#!/bin/zsh
# Builds Ember on this Mac and installs it for you only. No password, nothing outside your home folder.
#
#   ~/Applications/Ember.app                        the app
#   ~/Library/Application Support/Ember             the add-on for Claude Code, and the numbers it saves
#   the "ember-limits" plugin in Claude Code        so the strip can show your plan limits
#
# Your calendar and fingerprint approvals stay off until you connect them in Ember's settings.
set -e
cd "${0:A:h}"
[[ -d $HOME ]] || { echo "No home folder is set."; exit 1; }
APP=~/Applications/Ember.app
FULL=1; [[ $1 == --files-only ]] && FULL=0      # for tests: leaves the running app and Touch Bar alone
if [[ -d $APP && $(defaults read "$APP/Contents/Info" CFBundleIdentifier 2>/dev/null) != local.ember.touchbar ]]; then
  echo "$APP is a different app with the same name, so it was left alone. Move it, then try again."; exit 1
fi

echo "Building Ember (about half a minute)…"
LOG=$(mktemp); ./build.sh >$LOG 2>&1 || { cat $LOG; echo "Ember did not build, so nothing was installed."; exit 1; }; rm -f $LOG

if Ember.app/Contents/MacOS/Ember --status | grep -q 'Touch Bar: none'; then
  echo "This Mac has no Touch Bar, so nothing was installed."; exit 1
fi
if [[ -n $CLAUDE_CONFIG_DIR && ${CLAUDE_CONFIG_DIR:A} != ${HOME:A}/.claude ]]; then
  echo "Note: Ember only reads ~/.claude, and your CLAUDE_CONFIG_DIR is $CLAUDE_CONFIG_DIR. It will not see those sessions."
fi

mkdir -p ~/Applications
if (( FULL )); then
  osascript -e 'quit app id "local.ember.touchbar"' >/dev/null 2>&1 || true; sleep 1
  # macOS ties the Esc key's permission to one exact build. Clear the old one, or it looks allowed and is not.
  if [[ -d $APP ]]; then for s in PostEvent Accessibility; do tccutil reset $s local.ember.touchbar >/dev/null 2>&1 || true; done; fi
fi
rm -rf "$APP.new"; ditto Ember.app "$APP.new"; rm -rf "$APP"; mv "$APP.new" "$APP"
echo "Installed $APP"

if WHY=$("$APP/Contents/Resources/limits" on --installing); then
  echo "Connected plan limits. They show up after Claude's next reply in a new session."
else
  echo "Plan limits are not connected yet. $WHY"
  echo "Everything else works. To try again, open Ember's settings and click Connect."
fi

if (( FULL )); then open "$APP" --args --settings; echo "Ember is on your Touch Bar. The flame in the menu bar has its settings."; fi
