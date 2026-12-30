#!/bin/zsh
# Removes everything install.sh added, and the approvals hook if you turned it on.
cd "${0:A:h}"
[[ -d $HOME ]] || { echo "No home folder is set."; exit 1; }
APP=~/Applications/Ember.app HOME_DIR=~/Library/Application\ Support/Ember

FULL=1; [[ $1 == --files-only ]] && FULL=0      # for tests: leaves the running app and its preferences alone
if [[ -d $APP && $(defaults read "$APP/Contents/Info" CFBundleIdentifier 2>/dev/null) != local.ember.touchbar ]]; then
  echo "$APP is a different app with the same name, so it was left alone. Move it, then try again."; exit 1
fi

# The hook goes first: if Claude Code's settings cannot be edited safely, stop with Ember still whole.
/usr/bin/python3 -I Support/approvals off || exit 1
if (( FULL )); then
  osascript -e 'quit app id "local.ember.touchbar"' >/dev/null 2>&1; sleep 1
  [[ -d $APP ]] && "$APP/Contents/MacOS/Ember" --not-at-login
fi

Support/limits off; PLUGIN=1
if grep -qs 'ember-limits@ember' ~/.claude/settings.json ~/.claude/plugins/installed_plugins.json; then PLUGIN=0; else rm -rf "$HOME_DIR/claude"; fi
rm -rf "$APP" "$HOME_DIR/memory" "$HOME_DIR/asks" "$HOME_DIR/limits.json"
rmdir "$HOME_DIR" 2>/dev/null       # stays if something else is in it
if (( FULL )); then
  defaults delete local.ember.touchbar >/dev/null 2>&1
  tccutil reset All local.ember.touchbar >/dev/null 2>&1    # its calendar and Esc key permissions
fi
[[ -n $TMPDIR ]] && rm -rf "$TMPDIR/Ember"     # its click sounds
if (( PLUGIN )); then echo "Ember is gone."; else
  echo "Ember is gone, but Claude Code still has its plugin. To remove that too, run:"
  echo "  claude plugin uninstall ember-limits@ember && claude plugin marketplace remove ember"
fi
echo "Copies of your Claude Code settings, if any were made, are still here. They can hold keys, so delete them when you are happy:"
echo "  ~/.claude/settings.json.before-ember-*"
