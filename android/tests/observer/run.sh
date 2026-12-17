#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."

cache="${GRADLE_USER_HOME:-$HOME/.gradle}/caches/modules-2/files-2.1"
jar_file() {
    local jars=("$cache/$1/$2/$3"/*/"$2-$3.jar")
    if [[ ! -f "${jars[0]}" ]]; then
        echo "Missing cached JVM dependency $1:$2:$3" >&2
        return 1
    fi
    printf '%s' "${jars[0]}"
}

kotlin=2.4.20
stdlib=$(jar_file org.jetbrains.kotlin kotlin-stdlib "$kotlin")
compiler="$stdlib"
for artifact in kotlin-compiler-embeddable kotlin-script-runtime kotlin-daemon-embeddable; do
    compiler="$compiler:$(jar_file org.jetbrains.kotlin "$artifact" "$kotlin")"
done
compiler="$compiler:$(jar_file org.jetbrains.kotlin kotlin-reflect 2.4.10)"
compiler="$compiler:$(jar_file org.jetbrains.kotlinx kotlinx-coroutines-core-jvm 1.11.0)"
compiler="$compiler:$(jar_file org.jetbrains annotations 23.0.0)"
cp="$stdlib:$(jar_file com.google.code.gson gson 2.14.0)"
cp="$cp:$(jar_file junit junit 4.13.2):$(jar_file org.hamcrest hamcrest-core 1.3)"
classes=$(mktemp -d)
trap 'rm -rf -- "${classes:?}"' EXIT

javac --release 17 -d "$classes" tests/observer/android/NetworkCapabilities.java
java -cp "$compiler" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler \
    -jvm-target 17 -no-stdlib -no-reflect -cp "$classes:$cp" -d "$classes" \
    service/src/main/java/com/follow/clash/service/NetworkObserver.kt \
    app/src/main/kotlin/com/follow/clash/plugins/DefaultNetworkWatcher.kt \
    core/src/main/java/com/follow/clash/core/*.kt tests/app/NetworkReportsTest.kt \
    tests/observer/*.kt tests/observer/android/*.kt

if (( $# == 0 )); then
    set -- com.follow.clash.plugins.NetworkReportsTest \
        com.follow.clash.service.NetworkControlsTest com.follow.clash.service.NetworkResetTest
fi
for sdk in 35 31 30 28 27 26 25 24; do
    echo "Android API $sdk"
    java -Dobserver.sdk="$sdk" -cp "$classes:$cp" org.junit.runner.JUnitCore "$@"
done
