#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
javac --release 17 -d "$out" apps/android/app/src/main/java/org/worthkind/studentcreators/CatalogTransport.java apps/android/tests/CatalogTransportTest.java apps/android/app/src/main/java/org/worthkind/studentcreators/CatalogPaging.java apps/android/app/src/main/java/org/worthkind/studentcreators/MobileSessionBoundary.java apps/android/tests/MobileSessionBoundaryTest.java apps/android/tests/MobileSessionResponseRecheckTest.java apps/android/app/src/main/java/org/worthkind/studentcreators/NativeAccountTransport.java apps/android/app/src/main/java/org/worthkind/studentcreators/NativeAccountClient.java apps/android/tests/NativeAccountClientTest.java apps/android/app/src/main/java/org/worthkind/studentcreators/NativeFinanceProjection.java apps/android/tests/NativeFinanceProjectionTest.java
java -cp "$out" org.worthkind.studentcreators.CatalogTransportTest
java -cp "$out" org.worthkind.studentcreators.MobileSessionBoundaryTest
java -cp "$out" org.worthkind.studentcreators.MobileSessionResponseRecheckTest
java -cp "$out" org.worthkind.studentcreators.NativeAccountClientTest
java -cp "$out" org.worthkind.studentcreators.NativeFinanceProjectionTest

bash scripts/test-android-instrumentation-result.sh

bash scripts/test-android-apk-verification.sh
