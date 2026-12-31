#!/bin/zsh
# Builds dist/Tuck.app, signed for this Mac only. The model runner (llama.cpp, MIT) is a pinned, checksummed download.
set -e
cd "${0:A:h}/.."
TAG=b13876
SHA=00d8e5e170b6a7a8eee03b3ba10d630a93c9a533906bff896550b654cf65c1e8
TGZ=.cache/llama-$TAG.tar.gz
mkdir -p .cache
[[ -f $TGZ ]] || curl -fL -o $TGZ https://github.com/ggml-org/llama.cpp/releases/download/$TAG/llama-$TAG-bin-macos-arm64.tar.gz
echo "$SHA  $TGZ" | shasum -a 256 -c - >/dev/null || { echo "The runner download does not match its checksum. Delete $TGZ and try again."; exit 1; }
rm -rf .cache/llama; mkdir -p .cache/llama
tar xzf $TGZ -C .cache/llama --strip-components 1

swift build -c release --product Tuck --scratch-path .build/app
APP=dist/Tuck.app
rm -rf $APP; mkdir -p $APP/Contents/{MacOS,Resources,Helpers/llama}
cp .build/app/release/Tuck $APP/Contents/MacOS/
cp Resources/Tuck.icns $APP/Contents/Resources/
# Only the server and the libraries it loads.
H=$APP/Contents/Helpers/llama
cp .cache/llama/llama-server $H/
cp .cache/llama/LICENSE $APP/Contents/Resources/llama.cpp-LICENSE
typeset -A seen; todo=(llama-server)
while (( $#todo )); do
  f=$todo[1]; shift todo
  for l in $(otool -L .cache/llama/$f | awk '/@rpath/{sub("@rpath/","",$1); print $1}'); do
    [[ -n $seen[$l] ]] && continue
    seen[$l]=1; cp -L .cache/llama/$l $H/$l; todo+=($l)
  done
done
cat > $APP/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.crackedresearcher.tuck</string>
<key>CFBundleName</key><string>Tuck</string>
<key>CFBundleExecutable</key><string>Tuck</string>
<key>CFBundleIconFile</key><string>Tuck</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSDesktopFolderUsageDescription</key><string>Tuck shows the screenshots macOS saves on your Desktop.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Tuck shows screenshots from the folders you choose.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Tuck shows screenshots from the folders you choose.</string>
</dict></plist>
P
for f in $H/*; do codesign --force --sign - $f 2>/dev/null; done
codesign --force --sign - $APP
echo "Built $APP ($(du -sh $APP | cut -f1 | tr -d ' '))"
