#!/bin/bash
# Runs on the Mac: the whole assistant against a drawn WeChat and a stand-in for DeepSeek. Nothing real is touched.
set -uo pipefail
cd "$(dirname "$0")/.."
root=$PWD; t=$root/build/test; rm -rf "$t"; mkdir -p "$t"; cd "$t"
o="-swift-version 5 -O -target arm64-apple-macos14.0 -parse-as-library"
swiftc $o -D TESTING "$root"/mac/{Machine,API,Input,ReplyCore,Assistant,Stats}.swift "$root"/tests/{simcore,auto}.swift -o auto & a=$!
swiftc $o "$root/mac/ReplyCore.swift" "$root"/tests/{simcore,sim}.swift -o sim & b=$!
wait $a && wait $b || { echo "BUILD FAILED"; exit 1; }
python3 "$root/tests/fake.py" 17899 > fake.log 2>&1 & fake=$!
trap 'kill $fake 2>/dev/null' EXIT
jobs=()
for m in off basic held busy at slow; do cp auto auto_$m; WXCAGE_AI=http://127.0.0.1:17899 ./auto_$m $m > auto.$m.log 2>&1 & jobs+=($!); done # a copy each: settings go by the name
for n in 20 37 100 160 300 rest; do ./sim $n > sim.$n.log 2>&1 & jobs+=($!); done
wait "${jobs[@]}"
bad=0
for f in auto.*.log sim.*.log; do l=$(tail -1 "$f"); echo "$f: $l"; [ "$l" = "ALL OK" ] || { bad=1; grep FAIL "$f" | cut -c1-600; }; done
for m in off basic held busy at slow; do defaults delete auto_$m >/dev/null 2>&1; done
[ $bad = 0 ] && echo TESTS_OK || { echo TESTS_FAILED; exit 1; }
