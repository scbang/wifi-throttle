#!/bin/zsh
set -euo pipefail

# Run as root by build.sh: install.sh <stage directory> <user name>
stage=${1:?staging directory required}
user=${2:?user name required}
uid=$(id -u "$user")
home=$(/usr/bin/dscl . -read "/Users/$user" NFSHomeDirectory | /usr/bin/sed 's/^NFSHomeDirectory: //')
[[ "$uid" -ge 501 && -d "$home" ]]
support='/Library/Application Support/@APP_NAME@'
app='/Applications/@APP_NAME@.app'
agent="$home/Library/LaunchAgents/@BUNDLE_ID@.plist"
daemon='/Library/LaunchDaemons/@BUNDLE_ID@.root.plist'

[[ -d "$stage" && ! -L "$stage" ]]
[[ "$(stat -f %Su "$stage")" == "$user" && "$(stat -f %Lp "$stage")" == 700 ]]
[[ -d "$stage/@APP_NAME@.app" && ! -L "$stage/@APP_NAME@.app" ]]
[[ -f "$stage/root-agent.sh" && -f "$stage/read-state.py" && -f "$stage/rules.pf" ]]
[[ -f "$stage/agent.plist" && -f "$stage/daemon.plist" ]]
for name in root-agent.sh read-state.py rules.pf agent.plist daemon.plist; do
    [[ ! -L "$stage/$name" ]]
done
interface=$(<"$stage/interface")
if [[ -z "$interface" ]]; then
    interface=$(/usr/sbin/networksetup -listallhardwareports | /usr/bin/awk '/^Hardware Port: Wi-Fi$/ { getline; print $2 }')
fi
[[ "$interface" =~ '^en[0-9]+$' ]] || { print -u2 'no Wi-Fi interface found'; exit 1; }
/usr/bin/sed -i '' "s/@INTERFACE@/$interface/g" "$stage/root-agent.sh" "$stage/rules.pf"
/usr/bin/codesign --verify --deep --strict "$stage/@APP_NAME@.app"

/bin/launchctl bootout gui/$uid/@BUNDLE_ID@ 2>/dev/null || true
/bin/launchctl bootout system/@BUNDLE_ID@.root 2>/dev/null || true
for attempt in {1..20}; do
    if ! /bin/launchctl print gui/$uid/@BUNDLE_ID@ >/dev/null 2>&1 &&
       ! /bin/launchctl print system/@BUNDLE_ID@.root >/dev/null 2>&1; then
        break
    fi
    /bin/sleep 0.5
done
if /bin/launchctl print gui/$uid/@BUNDLE_ID@ >/dev/null 2>&1 ||
   /bin/launchctl print system/@BUNDLE_ID@.root >/dev/null 2>&1; then
    print -u2 'old throttle jobs are still loaded'
    exit 1
fi
rm -f "$support/user-state/state"

runtime='/private/var/run/@SLUG@'
owned=false
[[ -f "$runtime/active" || -s "$runtime/pf-token" ]] && owned=true
child_rules=$(/sbin/pfctl -a com.apple/@SLUG@ -s dummynet 2>/dev/null)
if [[ "$owned" == false && "$child_rules" == *'dummynet '* ]]; then
    print -u2 'unowned rules in reserved anchor'
    exit 1
fi
# Remove the dedicated rules before deleting any associated pipe.
/sbin/pfctl -a com.apple/@SLUG@ -F dummynet >/dev/null
for pipe in 59712 59713; do
    if ! output=$(/usr/sbin/dnctl pipe delete "$pipe" 2>&1); then
        if [[ "$output" != *'setsockopt(IP_DUMMYNET_DEL): Invalid argument'* ]]; then
            print -u2 -- "$output"
            exit 1
        fi
    fi
done
if [[ -s "$runtime/pf-token" ]]; then
    token=$(cat "$runtime/pf-token")
    references=$(/sbin/pfctl -s References 2>/dev/null)
    if print -r -- "$references" | /usr/bin/awk -v expected="$token" '"x" $3 == "x" expected { found=1 } END { exit !found }'; then
        /sbin/pfctl -X "$token"
    fi
fi
rm -rf "$runtime"

mkdir -p "$support"
mkdir -p "$support/user-state"
chown "${user}:staff" "$support/user-state"
chmod 700 "$support/user-state"
ditto "$stage/@APP_NAME@.app" "$app"
install -o root -g wheel -m 755 "$stage/root-agent.sh" "$support/root-agent.sh"
install -o root -g wheel -m 755 "$stage/read-state.py" "$support/read-state.py"
install -o root -g wheel -m 644 "$stage/rules.pf" "$support/rules.pf"
print -r -- off > "$support/applied"
chown root:wheel "$support/applied"
chmod 644 "$support/applied"
install -o root -g wheel -m 644 "$stage/daemon.plist" "$daemon"
install -d -o "$user" -g staff -m 755 "$home/Library/LaunchAgents"
install -o "$user" -g staff -m 644 "$stage/agent.plist" "$agent"
chown -R root:wheel "$app"
chown root:wheel "$support"
chmod 755 "$support" "$app"

/bin/launchctl bootstrap system "$daemon"
/bin/launchctl bootstrap gui/$uid "$agent"
print -r -- installed
