#!/bin/bash
# 테스트 실행 / Run tests:  ./test.sh
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
SOURCES=$(ls Sources/*.swift | grep -v '/main.swift$')
swiftc -swift-version 5 $SOURCES Tests/*.swift -o build/tests
./build/tests
