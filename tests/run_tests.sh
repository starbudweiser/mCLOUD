#!/bin/zsh
# Compile et lance les tests de la logique pure (Foundation seule, SDK par défaut).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -parse-as-library -o build/tests Sources/SyncModel.swift Sources/RcClient.swift tests/*.swift
build/tests
