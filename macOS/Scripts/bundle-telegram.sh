#!/bin/bash
set -euo pipefail
studio_app="$1"
studio_root="$(cd "$(dirname "$0")/../.." && pwd)"
studio_td="$(brew --prefix tdlib)"
studio_ssl="$(brew --prefix openssl@4)"
studio_frameworks="$studio_app/Contents/Frameworks/Telegram"
mkdir -p "$studio_frameworks" "$studio_app/Contents/Resources/ThirdParty"
cp -L "$studio_td/lib/libtdjson.dylib" "$studio_frameworks/libtdjson.dylib"
cp -L "$studio_ssl/lib/libssl.4.dylib" "$studio_frameworks/libssl.4.dylib"
cp -L "$studio_ssl/lib/libcrypto.4.dylib" "$studio_frameworks/libcrypto.4.dylib"
chmod u+w "$studio_frameworks/"*.dylib
for studio_library in "$studio_frameworks/"*.dylib; do
  install_name_tool -id "@loader_path/$(basename "$studio_library")" "$studio_library"
  while IFS= read -r studio_dependency; do
    install_name_tool -change "$studio_dependency" "@loader_path/$(basename "$studio_dependency")" "$studio_library"
  done < <(otool -L "$studio_library" | awk 'NR > 1 && $1 ~ /^\/opt\/homebrew\// {print $1}')
  codesign --force --sign - "$studio_library"
done
cp "$studio_root/macOS/ThirdParty/"*.txt "$studio_app/Contents/Resources/ThirdParty/"
