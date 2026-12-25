#!/bin/zsh
# wifi-throttle setup    install or update the app and its root daemon (asks for your password)
# wifi-throttle remove   remove them
# wifi-throttle version
set -euo pipefail
files=${0:A:h}

case "${1:-}" in
    setup)
        stage=$(mktemp -d /private/tmp/wifi-throttle.XXXXXX)
        trap 'rm -rf "$stage"' EXIT
        ditto "$files" "$stage"
        chmod 700 "$stage"
        sudo "$stage/install.sh" "$stage" "$(id -un)"
        print 'Allow Location Services when asked. The app needs it to read the Wi-Fi name.'
        ;;
    remove)
        sudo "$files/uninstall.sh"
        ;;
    version)
        /usr/bin/plutil -extract CFBundleShortVersionString raw "$files/@APP_NAME@.app/Contents/Info.plist"
        ;;
    *)
        print -u2 'usage: wifi-throttle setup | remove | version'
        exit 2
        ;;
esac
