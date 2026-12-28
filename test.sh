#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build/cache
swiftc -module-cache-path .build/cache Sources/Deck.swift Sources/StudyLog.swift Sources/StudyStore.swift Tests/DeckTests.swift -o .build/DeckTests
.build/DeckTests
