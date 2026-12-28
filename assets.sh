#!/bin/zsh
# Compile the icon and accent color of the app. Only needed after changing them.
#
# This requires Xcode, unlike everything else, so the result is part of the
# repository. The icon can be edited with Icon Composer, which is part of Xcode.

set -euo pipefail
cd "${0:A:h}/Resources"

export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app}

mkdir -p Compiled
info=$(mktemp)
trap 'rm $info' EXIT

xcrun actool AppIcon.icon Assets.xcassets --compile Compiled --app-icon AppIcon --accent-color AccentColor \
    --platform macosx --minimum-deployment-target 14.0 --output-partial-info-plist $info \
    --errors --warnings --output-format human-readable-text

echo "Compiled the assets. These keys have to be in Info.plist:"
plutil -p $info
