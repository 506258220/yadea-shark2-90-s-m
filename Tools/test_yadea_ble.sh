#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
stage="$(mktemp -d /private/tmp/carwithin-yadea-ble.XXXXXX)"
trap 'rm -rf "$stage"' EXIT
# Benchmark packet parsing with the app's Release optimization level.
swiftc -O -swift-version 5 \
  "$root/Sources/TDSCarKitCore/Binary.swift" \
  "$root/Sources/TDSCarKitCore/Localization.swift" \
  "$root/App/YadeaProtocol.swift" \
  "$root/App/YadeaVehicleBLEProtocol.swift" \
  "$root/App/YadeaVehicleBLEClient.swift" \
  "$root/Tools/YadeaBLETelemetrySmoke.swift" \
  -o "$stage/yadea-ble-test"
"$stage/yadea-ble-test"
