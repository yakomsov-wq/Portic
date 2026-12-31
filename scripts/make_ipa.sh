#!/bin/bash
# Упаковывает собранный Portic.app в Portic.ipa и проверяет, что внутри то, что нужно.
# Использование: make_ipa.sh <путь к Portic.app> <куда положить Portic.ipa>
set -euo pipefail
app=$1 ipa=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")
work=$(mktemp -d)
mkdir "$work/Payload"
ditto "$app" "$work/Payload/Portic.app"
rm -f "$ipa"
(cd "$work" && zip -qry -9 "$ipa" Payload)

plist="$work/Payload/Portic.app/Info.plist"
read_key() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist"; }
fail() { echo "::error::$1"; exit 1; }
[ "$(read_key CFBundleIdentifier)" = com.yakoms.portic ] || fail "не тот bundle id"
[ "$(read_key MinimumOSVersion)" = 17.0 ] || fail "не та минимальная iOS"
[ "$(read_key DTPlatformName)" = iphoneos ] || fail "сборка не для устройства"
[ "$(read_key UIDeviceFamily | tr -dc 12)" = 12 ] || fail "нужны и iPhone, и iPad"
[ "$(lipo -archs "$work/Payload/Portic.app/Portic")" = arm64 ] || fail "нужен arm64"
[ -f "$work/Payload/Portic.app/Assets.car" ] || fail "нет иконки"
[ ! -e "$work/Payload/Portic.app/embedded.mobileprovision" ] || fail "лишний профиль"
sdk=$(read_key DTSDKName); [ "${sdk//[^0-9.]/}" ] && [ "$(echo "${sdk//[^0-9.]/}" | cut -d. -f1)" -ge 26 ] || fail "нужен SDK iOS 26"
[ "$(read_key PorticRepository)" ] || fail "не указан репозиторий каталога"
echo "Portic $(read_key CFBundleShortVersionString) ($(read_key CFBundleVersion)), $sdk, $(stat -f %z "$ipa") байт"
