#!/usr/bin/env python3
"""rwlog.py .whdl_expmem : summarise the MEASURE raster-wait log.
Per wait address: passes, frames covered (CIA-A TOD), passes per frame,
how many fired on lines >= 256, and the histogram of frames between passes."""
import struct, sys, collections
d = open(sys.argv[1], 'rb').read()
HALF = 0x20000
cur = struct.unpack('>I', d[:4])[0]
ent = []
# ring: entries at 4..HALF-4, oldest first after cur
order = list(range(cur + 4, HALF, 4)) + list(range(4, cur + 4, 4))
for o in order:
    v = struct.unpack('>I', d[o:o+4])[0]
    if v == 0: continue
    line = struct.unpack('>I', d[HALF+o:HALF+o+4])[0]
    ent.append((v >> 8, v & 0xff, line))
runs = []        # consecutive runs of the same address
for a, t, l in ent:
    if runs and runs[-1][0] == a: runs[-1][1].append((t, l))
    else: runs.append((a, [(t, l)]))
for a, seq in runs:
    if len(seq) < 3: continue
    frames = 0; gaps = collections.Counter()
    for (t0, _), (t1, _) in zip(seq, seq[1:]):
        g = (t1 - t0) & 0xff; frames += g; gaps[g] += 1
    hi = sum(1 for _, l in seq if l >= 256)
    print('$%06x passes %5d frames %5d  per frame %.2f  lines>=256 %4d  gaps %s' %
          (a, len(seq), frames, len(seq) / max(frames, 1), hi, dict(sorted(gaps.items()))))
