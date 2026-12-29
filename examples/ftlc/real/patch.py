#!/usr/bin/env python3
# patch.py FTLC_DIR: in a COPY of the FTLC sources, make src/backend/liveness.h run its fixed point in
# liveness.rux (under -DFTL_RUX_LIVENESS; without it the C++ loop is unchanged). --stats also counts the time stamp
# counter around the fixed point (-DFTL_LIVE_STATS), in both builds. Fails if a line it looks for is not there once.
import sys

path = sys.argv[1] + "/src/backend/liveness.h"
text = open(path).read()


def put(anchor, new, before):
    global text
    if text.count(anchor) != 1:
        sys.exit("patch.py: expected exactly one of: " + anchor)
    text = text.replace(anchor, new + anchor if before else anchor + new)


put('#include "ir/ir.h"\n', """#ifdef FTL_RUX_LIVENESS
#include "rux/glue.h"
#endif
#ifdef FTL_LIVE_STATS
#include "rux/stats.h"
#endif
""", False)
put("    Vec<u32> work(nb);\n", """#ifdef FTL_LIVE_STATS
    RuxStats::Timer stats_timer(nb, words);
#endif
#ifdef FTL_RUX_LIVENESS
    if (RuxLiveness::solve(f, nb, words, use, def, live_in, live_out)) {
        s.live_in = std::move(live_in);
        return live_out;
    }
#ifdef FTL_LIVE_STATS
    ++RuxStats::fallbacks;
#endif
#endif
""", True)
open(path, "w").write(text)

path = sys.argv[1] + "/src/driver/main.cpp"
text = open(path).read()
put("        std::fflush(nullptr);\n        _exit(0);\n", """#ifdef FTL_LIVE_STATS
        RuxStats::report();
#endif
""", True)
open(path, "w").write(text)
