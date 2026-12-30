// Test shim for the FTLC header src/front/intarith.h, which includes "support/common.h".
// Only the names intarith.h uses are provided here (the FTLC common.h is not needed).
// shift_count is the one of FTLC src/targets.h, restricted to widths up to 64.
#pragma once
#include <cstdint>

using i64 = std::int64_t;
using u64 = std::uint64_t;
using u32 = std::uint32_t;

inline u32 shift_count(i64 n, u32 bits) { return u32(n) & (bits <= 32 ? 31 : bits <= 64 ? 63 : 127); }
