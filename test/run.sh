#!/bin/bash
# run.sh NAME SECONDS INTERVAL [fs-uae options...]
# KEYS="T:KEY[:ms] ..." presses host keys at given seconds (see below).
# Boots the original disk in DF0: (or nothing if ADF="") in FS-UAE and screenshots its window every INTERVAL s.
set -u
name=$1 secs=$2 step=$3; shift 3
here=$(cd "$(dirname "$0")/.." && pwd)
out=${OUT:-${TMPDIR:-/tmp}/md2test/shots}/$name
base=${BASE:-${TMPDIR:-/tmp}/md2test/fsuae}
mkdir -p "$out" "$base"; rm -f "$out"/*.png
# ADF unset: original disk in DF0:; ADF set but empty: no floppy (boot from a hard drive in "$@")
floppy=${ADF-"$here/dl/disk/MegademoFull.adf"}
fargs=(); [ -n "$floppy" ] && fargs=(--floppy_drive_0="$floppy")
# runs inside a private headless sway (test/sway.sh) so tests do not depend on the
# desktop: WAYLAND_DISPLAY is that compositor's socket
export WAYLAND_DISPLAY=${SWAY_DISPLAY:-wayland-2} SDL_VIDEODRIVER=wayland
fs-uae --base_dir="$base" "${fargs[@]}" \
  --fullscreen=1 --fullscreen_mode=fullscreen-window --automatic_input_grab=0 \
  --initial_input_grab=0 --keep_aspect=1 --video_sync=auto "$@" >"$out/fs-uae.out" 2>&1 &
pid=$!
t=0
while [ $t -lt "$secs" ]; do
  sleep "$step"; t=$((t+step))
  kill -0 $pid 2>/dev/null || { echo "fs-uae exited at ${t}s"; break; }
  grim "$out/$(printf %04d $t).png"
  # KEYS="T:KEY[:ms] ...": at second T hold host key KEY (an FS-UAE mapping,
  # e.g. --keyboard_key_f12=action_joy_0_fire_button) for ms (default 300)
  for k in ${KEYS:-}; do
    IFS=: read -r kt kk km <<<"$k"
    [ "$kt" = "$t" ] && wtype -s 2000 -P "$kk" -s "${km:-300}" -p "$kk"
  done
done
# FS-UAE often ignores SIGTERM: force it after 3 s, or emulators pile up
kill $pid 2>/dev/null
for i in 1 2 3; do kill -0 $pid 2>/dev/null || break; sleep 1; done
kill -9 $pid 2>/dev/null; wait $pid 2>/dev/null
ls "$out" | wc -l
