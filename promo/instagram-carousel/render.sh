#!/bin/sh
# Renders carousel.html into 1080×1350 PNGs: en/slide-1.png … id/slide-6.png
set -e
cd "$(dirname "$0")"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
for lang in en id; do
  mkdir -p "$lang"
  for n in 1 2 3 4 5 6; do
    "$CHROME" --headless --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
      --allow-file-access-from-files --window-size=1080,1350 \
      --screenshot="$PWD/$lang/slide-$n.png" "file://$PWD/carousel.html?slide=$n&lang=$lang" 2>/dev/null
  done
done
