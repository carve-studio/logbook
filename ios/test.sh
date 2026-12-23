#!/bin/sh
# ./ios/test.sh   runs the model of the iPhone app against a temporary database, without a simulator
set -e
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 Sources/Store.swift Sources/Sync.swift Sources/Poco.swift Sources/Details.swift Sources/Blocks.swift Sources/Focus.swift Sources/Calendars.swift ios/Logbook/Journal.swift ios/Logbook/Planner.swift ios/Shared/Countdown.swift tests/outside.swift tests/ios/main.swift -o build/tests-ios
# Nothing listens there, so no test reaches the real poco.
LOGBOOK_POCO=http://127.0.0.1:9 build/tests-ios
