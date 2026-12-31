#!/bin/zsh
# Runs the built app through its main actions on copies of the given images. Usage: scripts/check.sh <image>...
# Needs the model, from Tuck's own folder or TUCK_MODELS. Pictures of each step land in .build/check/out.
set -e
cd "${0:A:h}/.."
D=$PWD/.build/check
rm -rf $D; mkdir -p $D/home $D/shots $D/out
for f in "$@"; do cp -p "$f" $D/shots/; done
export TUCK_HOME=$D/home TUCK_SHOTS=$D/shots
export TUCK_MODELS=${TUCK_MODELS:-$HOME/Library/Application Support/Tuck/Models}
exec dist/Tuck.app/Contents/MacOS/Tuck --check $D/out
