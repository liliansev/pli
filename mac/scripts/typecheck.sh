#!/bin/sh
# Vérifie les types de l'interface sans produire l'app : quelques secondes. PliKit doit avoir été compilé une fois.
cd "$(dirname "$0")/.." || exit 1
out=.build/out/Products/Debug
xcrun swiftc -typecheck -parse-as-library -module-name Pli -swift-version 6 -target arm64-apple-macos14.0 -DDEBUG -DSWIFT_PACKAGE \
  -I "$out" -F "$out" -F .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64 -module-cache-path .build/typecheck $(find Sources/Pli -name '*.swift') $(find .build/out/Intermediates.noindex -path '*Pli-p.build*' -name 'resource_bundle_accessor.swift' | head -1) > .build/typecheck.log 2>&1
status=$?
grep -E '(error|warning): ' .build/typecheck.log | sed "s#$PWD/##g" | cut -c1-300 | sort -u | head -80
exit $status
