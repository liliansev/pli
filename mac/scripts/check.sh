#!/bin/sh
# Compile et teste, en ne montrant que les erreurs et le bilan. « check.sh build » compile seulement.
cd "$(dirname "$0")/.." || exit 1
mkdir -p .build
if [ "$1" = build ]; then swift build; else swift test; fi > .build/check.log 2>&1
status=$?
sed 's/\x1b\[[0-9;]*m//g' .build/check.log | grep -E '^/.*(error|warning): |^(error|warning): |✘|Test run with|Crash|Fatal|signal' | sed "s#$PWD/##g; s/: FixIt(.*//" | cut -c1-420 | sort -u | head -40
exit $status
