#!/bin/zsh
# build.sh            build and test only
# build.sh --install  also install; macOS asks for an administrator password
set -euo pipefail
cd "${0:A:h}"

config=config.example
[[ -f config.local ]] && config=config.local
source "./$config"
if [[ -z "$INTERFACE" ]]; then
    INTERFACE=$(networksetup -listallhardwareports | awk '/^Hardware Port: Wi-Fi$/ { getline; print $2 }')
fi
# These values are substituted into scripts that run as root.
[[ "$APP_NAME" =~ '^[A-Za-z0-9]+$' && "$BUNDLE_ID" =~ '^[A-Za-z0-9.-]+$' &&
   "$SLUG" =~ '^[a-z0-9-]+$' && "$INTERFACE" =~ '^en[0-9]+$' ]] || {
    print -u2 "invalid value in $config"
    exit 1
}

rm -rf build && mkdir -m 700 build
app="build/$APP_NAME.app"
mkdir -p "$app/Contents/MacOS"
for template in templates/*; do
    sed -e "s/@APP_NAME@/$APP_NAME/g" -e "s/@BUNDLE_ID@/$BUNDLE_ID/g" \
        -e "s/@SLUG@/$SLUG/g" -e "s/@INTERFACE@/$INTERFACE/g" "$template" > "build/${template:t}"
done
chmod +x build/*.sh build/read-state.py
mv build/Info.plist "$app/Contents/"
ditto resources "$app/Contents/Resources"
swiftc -O main.swift Throttle.swift -o "$app/Contents/MacOS/$APP_NAME" & app_build=$!
swiftc tests/main.swift Throttle.swift -o build/tests & test_build=$!
wait $app_build
wait $test_build
codesign --force --sign - "$app"
build/tests
/usr/bin/python3 tests/test_read_state.py

if [[ "${1:-}" == --install ]]; then
    # A root shell may not read protected folders such as ~/Documents.
    stage=$(mktemp -d /private/tmp/wifi-throttle.XXXXXX)
    trap 'rm -rf "$stage"' EXIT
    ditto build "$stage"
    chmod 700 "$stage"
    /usr/bin/osascript - "$stage/install.sh" "$stage" "$(id -un)" <<'APPLESCRIPT'
on run {installer, stage, userName}
    do shell script quoted form of installer & " " & quoted form of stage & " " & quoted form of userName with administrator privileges
end run
APPLESCRIPT
fi
