#!/bin/zsh
# Run with sudo.
set -uo pipefail
user=${SUDO_USER:?run with sudo}
support='/Library/Application Support/@APP_NAME@'
agent="$(eval print -r -- ~$user)/Library/LaunchAgents/@BUNDLE_ID@.plist"

launchctl bootout "gui/$(id -u "$user")/@BUNDLE_ID@" 2>/dev/null
sleep 1
rm -f "$support/user-state/state"
# With no state file the agent removes its own rules, pipes and pf reference.
"$support/root-agent.sh" || { print -u2 'limit cleanup failed; nothing removed'; exit 1; }
launchctl bootout system/@BUNDLE_ID@.root 2>/dev/null
rm -rf "$support" /Applications/@APP_NAME@.app /private/var/run/@SLUG@
rm -f "$agent" /Library/LaunchDaemons/@BUNDLE_ID@.root.plist
