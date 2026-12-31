#!/bin/bash
# Sets the app's build number by itself. `xcodegen generate` runs this first (project.yml,
# preGenCommand), from the ios folder.
#
# The number is how many changes the code has (git commits on this branch). Every merge
# adds at least one, so each TestFlight upload is higher than the one before, and Xcode
# never has to raise it on upload. TestFlight, Settings (under Help) and push_token.build
# on the server then all show the same number.
#
# Never lower than FLOOR: App Store Connect already has build 23 (Dec 28, 2026), and a
# shallow copy of the code (like the GitHub checks) only sees one commit.
set -euo pipefail
cd "$(dirname "$0")/.."

FLOOR=24
count=$(git rev-list --count HEAD 2>/dev/null || echo 0)
if [ "$count" -lt "$FLOOR" ]; then count=$FLOOR; fi

cat > Config/Build.xcconfig <<XC
// Made by tools/build-number.sh when you run \`xcodegen generate\`. Not in git.
CURRENT_PROJECT_VERSION = $count
XC
echo "Build number: $count"
