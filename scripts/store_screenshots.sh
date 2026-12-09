#!/bin/zsh
# Copies the App Store set from qa/screenshots into release/SCREENSHOTS/<device>/<lang>/ (Aegean look, fictional data).
# The output folder is git-ignored: the store screenshots are brand assets and are not published in this repository.
cd "$(dirname "$0")/.."
typeset -A dirs; dirs=(ios iPhone-6.3 ipad iPad-13 mac Mac)
order=(discover nowplaying favourites station schedule search settings)
for src in ios ipad mac; do
  for lang in en-GB el es-MX; do
    out="release/SCREENSHOTS/${dirs[$src]}/$lang"; mkdir -p "$out"
    i=1
    for scene in $order; do
      f="qa/screenshots/$src/$lang-dark-$scene.png"
      [[ -f $f ]] && cp "$f" "$out/$(printf %02d $i)-$scene.png" && i=$((i+1))
    done
  done
done
find release/SCREENSHOTS -name "*.png" | wc -l
