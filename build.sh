#!/bin/zsh
# 编译并运行 SnowTale（macOS 13.0+）
set -e
cd "$(dirname "$0")"
ARCH="$(uname -m)"
swiftc -O -target "${ARCH}-apple-macos13.0" -Xlinker -dead_strip Sources/*.swift -o WinterIsComing || exit 1
echo "Build complete. Open the snowflake in the menu bar for settings."
./WinterIsComing
