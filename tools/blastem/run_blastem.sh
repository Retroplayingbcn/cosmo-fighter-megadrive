#!/bin/sh
# run_blastem: Xvfb + BlastEm 0.6.3, keys by xdotool, screenshots by ImageMagick
ROM=$1; OUT=$2; DUR=${3:-180}
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p $OUT; OUT=$(cd "$OUT" && pwd); ROM=$(realpath "$ROM")
Xvfb :99 -screen 0 640x480x24 >/dev/null 2>&1 &
XV=$!
sleep 1
export DISPLAY=:99 SDL_AUDIODRIVER=dummy HOME=$OUT/home
mkdir -p $HOME/.config/blastem; 
# optional: BLASTEM_CFG=file (the tests used BlastEm's default.cfg with vsync on and gl off)
[ -n "$BLASTEM_CFG" ] && cp "$BLASTEM_CFG" $HOME/.config/blastem/blastem.cfg
cd $OUT && /usr/games/blastem -g $ROM 640 448 > $OUT/blastem.log 2>&1 &
BE=$!
python3 $HERE/drive.py $OUT $DUR
kill $BE; sleep 0.5; kill -9 $BE 2>/dev/null; kill $XV
