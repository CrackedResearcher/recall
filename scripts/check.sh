#!/bin/zsh
# Runs the built app through its main actions on copies of the given images. Usage: scripts/check.sh <image>...
# Needs the model, from Recall's own folder or RECALL_MODELS. Pictures of each step land in .build/check/out.
set -e
cd "${0:A:h}/.."
D=$PWD/.build/check
rm -rf $D; mkdir -p $D/home $D/shots $D/out
for f in "$@"; do cp -p "$f" $D/shots/; done
export RECALL_HOME=$D/home RECALL_SHOTS=$D/shots
export RECALL_MODELS=${RECALL_MODELS:-$HOME/Library/Application Support/Recall/Models}
exec dist/Recall.app/Contents/MacOS/Recall --check $D/out
