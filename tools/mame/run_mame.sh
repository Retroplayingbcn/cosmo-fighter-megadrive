#!/bin/sh
# Headless MAME wrapper: run_mame.sh <timeout_s> <mame args...>
T=$1; shift
export XDG_RUNTIME_DIR=/tmp/xdg SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy
mkdir -p /tmp/xdg; chmod 700 /tmp/xdg
exec timeout -s KILL "$T" /usr/games/mame "$@" -skip_gameinfo -nowindow
