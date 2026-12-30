#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Tests of MacTLOU Builder. They need no game files.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
SOURCES=()
for f in builder/Sources/*.swift; do
    case "$f" in */main.swift | */Window.swift) ;; *) SOURCES+=("$f") ;; esac
done
xcrun swiftc -swift-version 5 -target arm64-apple-macos13 -o "$T/tests" "${SOURCES[@]}" builder/Tests/main.swift
"$T/tests"
