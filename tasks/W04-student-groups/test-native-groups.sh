#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
root=apps/android/app/src/main/java/org/worthkind/studentcreators
javac --release 17 -d "$out" "$root/NativeAccountTransport.java" "$root/NativeAccountClient.java" "$root/NativeStudentGroupProjection.java" apps/android/tests/NativeAccountClientTest.java apps/android/tests/NativeStudentGroupProjectionTest.java
java -cp "$out" org.worthkind.studentcreators.NativeAccountClientTest
java -cp "$out" org.worthkind.studentcreators.NativeStudentGroupProjectionTest
