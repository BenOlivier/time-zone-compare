#!/usr/bin/env bash
set -euo pipefail

SCHEME="time-zone-compare"
DEST="platform=iOS Simulator,name=iPhone 15"

xcodebuild \
  -scheme "$SCHEME" \
  -destination "$DEST" \
  build
