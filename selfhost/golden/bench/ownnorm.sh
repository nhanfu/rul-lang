# selfhost/golden/bench/ownnorm.sh (sourced by own_regen.sh and check_bench.sh): ownnorm, the
# normalization of the port's own default-benchmark and --fuzz output: times (ns, us, ms, a
# MIN..MAX range), bandwidths (GB/s), speed-ups (x), the telemetry vector's numbers and the fuzz
# Elapsed become N, and runs of spaces one space.
ownnorm() {
  sed -E -e 's/[0-9]+(\.[0-9]+)?\.\.[0-9]+(\.[0-9]+)?/N..N/g' -e 's/ +/ /g' \
    -e 's/[0-9]+(\.[0-9]+)? (ns|us|ms|GB\/s)/N \2/g' -e 's/[0-9]+\.[0-9]+x$/Nx/' \
    -e '/^ ?\{ "verify_ns"/s/[0-9]+(\.[0-9]+)?/N/g' -e 's/Elapsed=[0-9.]+ ms/Elapsed=N ms/'
}
