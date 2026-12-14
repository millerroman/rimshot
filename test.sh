#!/bin/bash
# Запускає тести логіки жестів (Sources/Core.swift). Потрібні лише Command Line Tools.
set -e
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 Sources/Core.swift Tests/main.swift -o build/RimshotTests
./build/RimshotTests
