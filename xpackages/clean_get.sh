#!/usr/bin/env bash
# flutter clean && flutter pub get in every package of xpackages/.
cd "$(dirname "$0")"
for d in */; do
  [ -f "$d/pubspec.yaml" ] || continue
  echo "==> $d"
  (cd "$d" && flutter clean && flutter pub get)
done
