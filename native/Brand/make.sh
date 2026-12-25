#!/bin/sh
# Makes the icon files again after changing Brand/AppIcon.icon or Brand/icon.swift. They are kept in git, so a normal build does not need this.
set -e; cd "$(dirname "$0")/.."; export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"; D=$(mktemp -d)
xcrun swift Brand/icon.swift
xcrun actool "$PWD/Brand/AppIcon.icon" --compile "$D" --app-icon AppIcon --platform macosx --minimum-deployment-target 14.0 --output-partial-info-plist "$D/p.plist" --errors --warnings > /dev/null
cp "$D/Assets.car" Resources/; rm -r "$D"; ls -l Resources/AppIcon.icns Resources/Assets.car
