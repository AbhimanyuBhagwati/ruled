#!/bin/sh
# Checks in a few seconds, on the Mac, that no line gets lost: broken files, a lost list of pages, a disk that refuses.
#   Tools/check.sh
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
mkdir -p build/check
xcrun swiftc -O -o build/check/checks Tools/Checks/main.swift Ruled/Engine/*.swift Ruled/Notebook/*.swift || exit 1
build/check/checks
