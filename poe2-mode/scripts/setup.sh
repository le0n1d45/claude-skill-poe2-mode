#!/usr/bin/env bash
# Set up headless Path of Building (PoE2) in a working folder.
# Usage: bash setup.sh [DIR] [POB_REF]
#   DIR      where to install (default: ~/pobtools)
#   POB_REF  commit, tag or branch of PathOfBuilding-PoE2 (default: HEAD = latest)
# Needs git, make, gcc and access to github.com. Safe to run again.
set -euo pipefail
SKILL_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mkdir -p "${1:-$HOME/pobtools}"
DIR="$(cd "${1:-$HOME/pobtools}" && pwd)"
REF="${2:-HEAD}"
cd "$DIR"

# Pinned: newer LuaJIT only skips a "#!" first line and fails on PoB's HeadlessWrapper.lua, which starts "#@".
LUAJIT_REF=2460b3ff93a1c955de3d62cfc825de7d68dc272e
LUAUTF8_REF=9980bfe7d616cdf7a911d102beb41792121bcd85
fetch() {  # fetch DIR URL REF
  [ -d "$1/.git" ] || { git init -q "$1"; git -C "$1" remote add origin "$2"; }
  git -C "$1" fetch -q --depth 1 origin "$3"
  git -C "$1" checkout -q FETCH_HEAD
}

fetch pob https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2.git "$REF"

if [ ! -x LuaJIT/src/luajit ]; then
  fetch LuaJIT https://github.com/LuaJIT/LuaJIT "$LUAJIT_REF"
  make -s -C LuaJIT -j"$(nproc)" >/dev/null
fi

if [ ! -f lua-utf8.so ]; then
  fetch luautf8 https://github.com/starwing/luautf8 "$LUAUTF8_REF"
  gcc -O2 -shared -fPIC -I LuaJIT/src luautf8/lutf8lib.c -o lua-utf8.so
fi

# pobrun SCRIPT.lua : runs a script from pob/src, which Path of Building requires.
cat > pobrun <<EOF
#!/usr/bin/env bash
S="\$(cd "\$(dirname "\$1")" && pwd)/\$(basename "\$1")"; shift
export POB_CWD="\$PWD"   # where pobrun was called from, for scripts that take relative paths
cd "$DIR/pob/src"
export POB_LIB="$SKILL_SCRIPTS/pob.lua"
LUA_CPATH="$DIR/?.so;;" exec timeout "\${POB_TIMEOUT:-500}" "$DIR/LuaJIT/src/luajit" "\$S" "\$@"
EOF
chmod +x pobrun
echo "ready: $DIR/pobrun  (PoB commit $(git -C pob log -1 --format='%h %cd' --date=short))"
