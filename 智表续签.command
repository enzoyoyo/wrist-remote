#!/bin/zsh
emulate -LR zsh
set -euo pipefail
umask 077
cd "${0:A:h}"
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
print -- '智表 · iPhone 和 Apple Watch 续签'
print -- '请让手机和手表保持解锁并放在 Mac 附近。如果无线连接不稳定，可用数据线连接 iPhone。'
exec ./scripts/install-devices.command --renew "$@"
