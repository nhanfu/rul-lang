# Opcode SIMD dạng cột và dataflow (`.rl`, mục 2 của ISA card): đo và tối ưu

Ngày 29/12, nhánh `claude/perf-op-simd`, tách từ `claude/perf-ftlc` (`2afb65e7`). Chỉ x86_64.

## Đã đổi

| File | Nội dung |
|---|---|
| `rux/x6/colvec.rux` (mới) | vòng lặp AVX2 của chương trình arena: giá trị nằm trong `ymm2..ymm15`, cột đọc một lần thành toán hạng bộ nhớ, bộ tích lũy nằm trong thanh ghi; thêm đường vector cho `Gather` và `FilterCompact` |
| `rux/x6/colkern.rux` (mới) | vòng lặp AVX2 của `kernel fn` (`RegionColumn`): trước đây mỗi phần tử đi qua ô stack |
| `rux/x6/col2.rux`, `col1.rux`, `dyn.rux`, `defs.rux` | nối hai vòng lặp mới; bỏ `c_vnode`; `RT_COLN` sang `defs` |

Kết quả giống bản cũ từng bit: mỗi lệnh giữ thứ tự toán hạng, phần tử `k` của phép gộp vào lane `k & 7`, `Max` và `Min` sau `Gather` hoặc `FilterCompact` gộp từng phần tử theo thứ tự. Kiểm tra lúc chạy giữ nguyên: `Gather` kiểm 4 chỉ số một lượt rồi thoát 71, `AssertContract` thoát 70.

Đường scalar cũ vẫn chạy khi: dưới 4 phần tử; chương trình có `Gather` hoặc `FilterCompact` kèm `Ln` hay `Exp` (bản scalar tính bằng x87, bit cuối khác bản vector); `kernel fn` ghi cột mask, có hơn 6 phép gộp, hoặc có nhiều giá trị sống cùng lúc hơn số thanh ghi (14 trừ 2 cho mỗi phép gộp).

## Hai lỗi của bản cũ, đã sửa

Cả hai nằm trong `kernel fn` và cho kết quả sai mà không báo gì.

- Phép tính scalar trên kết quả gộp (`sum(v) * 2.0`) chạy bên trong vòng lặp, trước khi phép gộp xong: trả 0 thay vì 32 trong thử nghiệm. Nay chạy sau vòng lặp. Một phép tính theo phần tử đọc kết quả gộp thì bị từ chối (`unsupported program shape 16`).
- `store_col` vào arena `bool` ghi 8 byte mỗi phần tử vào arena 1 byte: ghi ra ngoài arena. Nay ghi đúng 1 byte.

Kèm theo: hằng số của kernel được đặt trước vòng lặp, nên kernel chạy 0 phần tử không còn đọc ô chưa ghi.

## Số đo

Máy: container Linux x86_64, Xeon 2,1 GHz (AVX2, AVX-512 không dùng), GCC 13.3, máy ảo dùng chung nên số dao động cỡ 10%.

Chương trình arena: `python3 tools/perf/col_bench.py DIR old=BUILD_CU new=rux/build`. 262144 phần tử, trung vị 500 lần chạy, micro giây, tính cả khởi động process. Mỗi kernel là: đọc cột, chạy opcode, `ReduceSum`. Bản C++ viết bằng intrinsic AVX2 và cho cùng bit (`Ln`, `Exp` dùng libm).

| Opcode | g++ -O2 | g++ -O3 | Rux trước | Rux sau |
|---|---:|---:|---:|---:|
| `ArenaInput`, `ReduceSum` | 278 | 274 | 357 | 282 |
| `ConstF64` | 290 | 289 | 444 | 280 |
| `ArenaSlice` | 290 | 272 | 430 | 295 |
| `ArenaMutate` | 424 | 401 | 507 | 430 |
| `Add` | 436 | 422 | 515 | 437 |
| `Sub` | 421 | 462 | 546 | 469 |
| `Mul` | 450 | 461 | 500 | 445 |
| `Div` | 506 | 496 | 538 | 498 |
| `Min` | 438 | 453 | 496 | 433 |
| `Max` | 413 | 414 | 508 | 440 |
| `Abs` | 286 | 279 | 457 | 332 |
| `Sqrt` | 588 | 580 | 582 | 590 |
| `Floor` | 318 | 334 | 462 | 303 |
| `Ceil` | 334 | 313 | 445 | 328 |
| `Ln` | 1623 | 1283 | 972 | 992 |
| `Exp` | 1557 | 1413 | 944 | 964 |
| `Fma` | 407 | 462 | 511 | 416 |
| `CmpGt` + `SelectZero` | 426 | 440 | 524 | 444 |
| `CmpLt` | 463 | 445 | 532 | 433 |
| `CmpEq` | 431 | 423 | 507 | 421 |
| `MaskAnd` | 434 | 455 | 700 | 412 |
| `MaskOr` | 419 | 420 | 720 | 427 |
| `SelectZero` | 446 | 406 | 529 | 374 |
| `FilterCompact` | 1689 | 1699 | 2531 | 615 |
| `Gather` | 1126 | 1118 | 1610 | 930 |
| `ReduceMax` | 352 | 334 | 529 | 290 |
| `ReduceMin` | 283 | 289 | 517 | 280 |
| `RingEnqueue` | 263 | 263 | 348 | 271 |
| `AssertContract` | 261 | 269 | 349 | 254 |
| biểu thức 8 phép | 489 | 499 | 764 | 479 |

`ArenaMutate` chỉ chuyển giá trị cho nơi đọc: bản cũ và bản mới đều không ghi vào arena, nên bản C++ cũng không ghi. `RingEnqueue` không có ring thật, giá trị đi qua.

Chuỗi dài (không có trong bảng): Horner 50 bước bằng `Fma` 8,8 ms còn 1,7 ms; bằng `Mul` + `Add` 11,5 ms còn 2,7 ms (phần tử nằm sẵn trong cache, một lần chạy).

`kernel fn`: `python3 tools/perf/kernel_bench.py DIR old=BUILD_CU new=rux/build`. 20000 lần gọi trên 4096 phần tử, mili giây.

| Kernel | gcc -O2 | gcc -O3 | Rux trước | Rux sau |
|---|---:|---:|---:|---:|
| `Add` + ghi cột | 13,8 | 13,8 | 161 | 13,7 |
| `Mul`, `Sub`, `Add`, `Div` + ghi cột | 52,2 | 52,4 | 264 | 51,7 |
| `ReduceSum` của tích | 12,5 | 12,6 | 164 | 12,4 |
| `ReduceMax` | 13,2 | 13,1 | 146 | 13,9 |
| `ReduceMin` | 13,2 | 13,1 | 147 | 13,9 |
| `SelectZero` | 11,1 | 11,1 | 182 | 10,9 |

## Đã kiểm

`bootstrap.sh` (stage 2 == stage 3), `rul test rux/tests/rux` 846/0, `check_x64` (thêm `col/pressure.rul`, `filter_max.rul`, `gather_min.rul`, đầu ra lấy từ bản cũ) và các gate khác của `rux-guide.md` chạy được ở đây, gồm `check_bench` sau khi ghi lại 3 golden riêng (chỉ đổi cỡ file ELF). Fuzz so bản cũ từng bit: `tools/perf/fuzz_col.py` (chương trình arena, có NaN, vô cực, 0 âm, trap) và `tools/perf/fuzz_kernel.py` (kernel; với `--post` thì so vòng lặp vector với vòng lặp scalar).

Chưa chạy: gate `aarch64`, `windows`, `macos`, `zig`, `arena` (cần lean), `proof`. Chưa làm mới seed.

## Còn lại

- `aarch64` chưa đổi.
- `kernel fn` chỉ nhận `col`, `store_col`, `+ - * /`, `select`, `sum`, `max_of`, `min_of`: các opcode khác của nhóm bị từ chối trong kernel như trước.
- Giá trị tràn thanh ghi trong `kernel fn` làm cả kernel chạy scalar; chưa có spill.
- Chương trình arena chỉ chạy một nhân; C++ cũng vậy trong phép đo này.
