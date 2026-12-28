# Phép ma trận trong ISA `.rl`

Một phần của kế hoạch GPU (N8), tách từ `gpu.md` ngày 2026-12-28, không đổi nội dung. Số mục giữ như trước khi tách: 0 và 12 ở `gpu.md`; 1 đến 3 ở `gpu-memory.md`; 4, 6, 7 ở `gpu-proof.md`; 5, 8, 9 ở `gpu-backends.md`; 10 ở `gpu-types.md`; 11 ở `gpu-matrix.md`. Chỉ mục và sơ đồ: `gpu.md`.

## 11. Phép ma trận trong ISA `.rl` (bổ sung 2026-12-28)

Chủ dự án hỏi có cần thêm phép ma trận vào ISA không. **Có, một bộ nhỏ, trong cùng profile ISA mới với các lane (`minor = 2`), không phải cả một thư viện BLAS.** Lý do: đơn vị ma trận của phần cứng (tensor core, `simdgroup_matrix`, cooperative matrix, MXU của TPU, AMX và SME trên CPU) chỉ dùng được khi chương trình nói rõ "nhân một khối", còn vòng lặp từng phần tử thì backend không đoán lại được. Convolution, softmax, attention, FFT vẫn là code thư viện viết bằng các phép này.

Hai tầng, khớp với hai lớp giữa của `gpu-backends.md` mục 9:

### 11.1 Tầng khối (trong `gpu kernel fn` và `kernel fn` trên CPU)

Khối (tile) là một giá trị SSA mới: một mảnh ma trận nhỏ cỡ cố định, nằm trong thanh ghi. Mã hoá trong `type_lane`: 4 bit cao là kiểu phần tử (`bf16`, `f16`, `fp8e4m3`, `fp8e5m2`, `i8`, `u8`, `f32`, `i32`, `f64`, của N7 và `gpu-types.md` mục 10), 4 bit thấp là một mã độ rộng mới nghĩa là "khối". Cỡ khối và cách xếp (theo hàng hay theo cột) nằm trong một bản ghi proof mới (`rule=tile_shape`), trỏ tới bằng `proof_idx`, như `FuncSig` hôm nay.

Số opcode dưới đây là đề xuất (khoảng `0xA0` trở đi còn trống; ISA v1 dùng tới `0x92`).

| Opcode | Dạng | Làm gì | Nghĩa vụ chứng minh |
|---|---|---|---|
| `TileArg` (`0xA0`) | `TileArg a=$stride b=$extra` | toán hạng thứ ba và thứ tư cho node sau nó, như `CallArg` (khung lệnh chỉ có hai toán hạng) | |
| `TileZero` (`0xA1`) | `TileZero <acc tile> proof=<shape>` | khối cộng dồn bằng 0 | |
| `TileLoad` (`0xA2`) | `TileArg a=$stride` rồi `TileLoad <tile> proof=<shape> a=<arena slot> b=$offset` | nạp một khối từ arena (thường `on workgroup` hoặc `on gpu`), bước hàng là `stride` | `0 <= offset`, `stride >= số cột`, `offset + (số hàng - 1) * stride + số cột <= len(arena)`: cùng loại nghĩa vụ chỉ số đã có |
| `TileMma` (`0xA3`) | `TileArg a=$acc` rồi `TileMma <acc tile> proof=<shape> a=$A b=$B` | `acc + A x B`; kiểu của `A`, `B`, `acc` theo bảng 10.2; chế độ `tf32` là một bit trong `schedule_hint` | kiểu khớp bảng 10.2; với `i8` cộng dồn `i32`: số lần `TileMma` vào cùng khối nhân K không quá 2^17 (từ `@bound` của vòng lặp, `gpu-types.md` mục 10.4) |
| `TileStore` (`0xA4`) | `TileArg a=$stride b=$tile` rồi `TileStore proof=<shape> a=<arena slot> b=$offset` | ghi khối ra arena | như `TileLoad`; trên GPU thêm luật ghi không chồng của `gpu-proof.md` mục 4 |
| `TileConvert` (`0xA5`) | `TileConvert <tile kiểu mới> a=$tile` | đổi kiểu cả khối (ví dụ `f32` sang `bf16` để lưu) | đổi làm mất thông tin phải dùng dạng tường minh (`_sat`), `gpu-types.md` mục 10.4 |

Cỡ khối được phép (bản ghi `tile_shape`, verifier kiểm): `16x16x16` cho `bf16`/`f16`, `16x16x32` cho `fp8`/`i8`, `16x16x8` cho `f32` chế độ `tf32`, `8x8x4` cho `f64`. Backend có khối nhỏ hơn (ví dụ `simdgroup_matrix` 8x8 của Apple) tự chia; backend có khối lớn hơn tự ghép.

**Luật riêng trên GPU:** một phép khối do cả một nhóm con (warp, wave, simdgroup) cùng làm, nên nó chỉ được ở luồng điều khiển đồng nhất, cùng luật với `gpu_barrier()` (`gpu-proof.md` mục 4). Verifier từ chối phép khối trong nhánh phụ thuộc chỉ số lần chạy.

### 11.2 Tầng mảng (cả arena, cỡ biết lúc compile)

Đây là tất cả những gì TPU (StableHLO) thấy. Arena cần một dạng có cỡ chính xác: `arena a: bf16 shape [M, K]`, với M, K là hằng (bản ghi proof `rule=array_shape`).

| Opcode | Dạng | Làm gì | Nghĩa vụ |
|---|---|---|---|
| `ArrArg` (`0xA8`) | như `TileArg` | toán hạng thêm | |
| `ArrMatMul` (`0xA9`) | `ArrArg a=<slot C>` rồi `ArrMatMul <lane> a=<slot A> b=<slot B>` | `C = A x B` (có thể theo lô: chiều đầu là lô) | cỡ khớp: `[M,K] x [K,N] -> [M,N]`, kiểm lúc compile; kiểu theo bảng 10.2 |
| `ArrReduce` (`0xAA`) | `ArrArg a=<slot đích> b=<trục>` rồi `ArrReduce <op> a=<slot nguồn>` | tổng, max, min theo một trục | trục trong khoảng; cỡ đích khớp |
| `ArrTranspose` (`0xAB`) | `ArrTranspose a=<slot nguồn> b=<slot đích>` + hoán vị trong bản ghi | đổi chỗ các trục | hoán vị hợp lệ, cỡ khớp |
| `ArrBroadcast` (`0xAC`) | `ArrBroadcast a=<slot nguồn> b=<slot đích>` + danh sách trục | mở rộng theo trục | cỡ khớp |

Phép theo từng phần tử (cộng, nhân, `exp`, so sánh) **không cần opcode mới**: dùng các phép cột đã có trên cả arena; backend StableHLO đổi chúng thành phép từng phần tử của HLO.

### 11.3 Backend hạ thế nào

| Đích | Tầng khối | Tầng mảng |
|---|---|---|
| Tier 0 (tham chiếu) | vòng lặp vô hướng, cộng dồn theo thứ tự cố định | vòng lặp |
| x64 | AMX (`TDPBF16PS`, `TDPBSSD`) khi có; AVX-512 BF16 (`VDPBF16PS`), VNNI (`VPDPBUSD`); nếu không thì vòng lặp SIMD | hạ xuống tầng khối cộng vòng lặp |
| aarch64 | SME khi có; `BFMMLA`, `SMMLA`, `SDOT`; nếu không thì NEON | như x64 |
| WGSL | không có đơn vị ma trận: vòng lặp chia cho các lần chạy (chậm nhưng đúng) | hạ xuống tầng khối |
| SPIR-V | `OpCooperativeMatrixLoadKHR`, `OpCooperativeMatrixMulAddKHR`, `OpCooperativeMatrixStoreKHR` | hạ xuống tầng khối |
| PTX | `ldmatrix`, `mma.sync` (Hopper sau này: `wgmma`) | hạ xuống tầng khối |
| MSL | `simdgroup_load`, `simdgroup_multiply_accumulate`, `simdgroup_store` (khối 8x8) | hạ xuống tầng khối |
| AMDGCN | `v_mfma_*` (CDNA), `v_wmma_*` (RDNA3) | hạ xuống tầng khối |
| StableHLO (TPU) | không dùng: kernel tầng khối bị từ chối, viết bằng tầng mảng | `dot_general`, `reduce`, `transpose`, `broadcast_in_dim` |

Tên lệnh theo tài liệu của từng hãng; cần đối chiếu lại khi viết backend.

### 11.4 Test

- Tier 0 có cài đặt tham chiếu cho mọi opcode; mỗi opcode một test chạy và một test đỏ (`err_tile_load_oob`: nạp vượt arena; `err_tile_shape`: cỡ không được phép; `err_tile_divergent`: phép khối trong nhánh không đồng nhất; `err_arr_shape`: cỡ không khớp).
- So với nhân ma trận ngây thơ bằng `f64`: số thực trong sai số theo kiểu (lớn với `fp8`, nhỏ với `f32`), số nguyên đúng từng giá trị.
- Fuzz giữa các backend: cùng chương trình ngẫu nhiên, mọi backend có trên máy so với Tier 0.
- Tầng mảng: cùng chương trình chạy bằng backend StableHLO trên plugin CPU của PJRT và bằng Tier 0, so trong sai số.
- Chương trình cũ: byte `.rl` không đổi (opcode mới chỉ có trong profile `minor = 2`).

### 11.5 Ở đâu trong roadmap

- Thiết kế ISA (bảng opcode, bản ghi `tile_shape` và `array_shape`, ngữ nghĩa) làm **cùng** V0 của N7: một lần sửa `rul_spec_v1.md` cho cả lane mới, kiểu mới (`gpu-types.md` mục 10) và phép ma trận.
- Tier 0, verifier, front end (`tile_load`, `mma`, `tile_store` trong kernel; `matmul`, `reduce`, `transpose`, `broadcast` trên arena có `shape`): bước G13, hàng đợi front end và hàng đợi ISA, sau G12 (kiểu số).
- Hạ trên CPU (x64, aarch64): trong hàng đợi backend của mỗi CPU, sau N7 V2 và V3.
- Hạ trên GPU và TPU: trong mỗi backend G7 đến G11, mỗi backend một agent, như đã chia.
