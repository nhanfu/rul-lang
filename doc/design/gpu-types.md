# GPU và TPU: kiểu số riêng

Một phần của kế hoạch GPU (N8), tách từ `gpu.md` ngày 2026-12-28, không đổi nội dung. Số mục giữ như trước khi tách: 0 và 12 ở `gpu.md`; 1 đến 3 ở `gpu-memory.md`; 4, 6, 7 ở `gpu-proof.md`; 5, 8, 9 ở `gpu-backends.md`; 10 ở `gpu-types.md`; 11 ở `gpu-matrix.md`. Chỉ mục và sơ đồ: `gpu.md`.

## 10. Kiểu số riêng của GPU và TPU (bổ sung 2026-12-28)

Chủ dự án hỏi có cần các kiểu đặc biệt như BF16 không. Có: đơn vị ma trận (tensor core của NVIDIA, MXU của TPU, MFMA/WMMA của AMD, XMX của Intel, `simdgroup_matrix` của Apple) đạt tốc độ cao nhất với kiểu hẹp, nhân bằng kiểu hẹp và cộng dồn bằng kiểu rộng hơn. Không có các kiểu này thì backend nào cũng chỉ chạy được một phần nhỏ tốc độ của phần cứng.

### 10.1 Các kiểu

| Kiểu | Là gì | Dùng để |
|---|---|---|
| `bf16` | 1 bit dấu, 8 bit mũ, 7 bit phần lẻ: cùng khoảng giá trị với `f32`, ít chữ số hơn | huấn luyện và chạy mô hình; kiểu chính của TPU |
| `f16` | 1, 5, 10 bit | đồ hoạ, mô hình nhỏ |
| `fp8e4m3` | 1, 4, 3 bit; không có vô cực (theo đặc tả OCP FP8), lớn nhất 448 | trọng số và dữ liệu khi chạy mô hình |
| `fp8e5m2` | 1, 5, 2 bit; có vô cực, lớn nhất 57344 | đạo hàm khi huấn luyện |
| `i8`, `u8` | số nguyên 8 bit (N7 đã có trong kế hoạch) | mô hình lượng tử hoá, nhân với cộng dồn `i32` |
| `i4`, `u4` | số nguyên 4 bit, **chỉ để lưu**, hai số trong một byte | trọng số lượng tử 4 bit; đổi sang `bf16`/`f16` ngay trước khi nhân |
| `tf32` | **không phải kiểu lưu**: một chế độ của phép nhân ma trận trên NVIDIA (đầu vào `f32` bị làm tròn còn 10 bit phần lẻ, cộng dồn `f32`) | ghi ở phép nhân: `mma(a, b, acc) precision tf32` |

Ghi chú: các số bit và giá trị lớn nhất theo đặc tả công khai (OCP FP8, tài liệu của các hãng); cần đối chiếu lại khi viết thiết kế chi tiết.

### 10.2 Phép nhân ma trận nhiều độ chính xác

`mma(a, b, acc)` trên khối cố định (ví dụ 16x16x16): `a`, `b` là kiểu hẹp, `acc` là kiểu rộng.

| Đầu vào | Cộng dồn | Ghi chú |
|---|---|---|
| `bf16`, `f16` | `f32` | phổ biến nhất |
| `fp8e4m3`, `fp8e5m2` | `f32` (một số phần cứng `f16`) | |
| `i8`, `u8` | `i32` | |
| `f32` với `precision tf32` | `f32` | chỉ NVIDIA |
| `f64` | `f64` | NVIDIA và AMD dòng datacenter |

### 10.3 Phần cứng nào có gì (theo tài liệu công khai của hãng, cần kiểm lại theo từng thế hệ)

| Kiểu, phép | WGSL | SPIR-V (Vulkan) | PTX (NVIDIA) | MSL (Apple) | StableHLO (TPU) | AMDGCN | CPU (x64, ARM) |
|---|---|---|---|---|---|---|---|
| `f16` | phần mở rộng `shader-f16` | có | có | có | có | có | lưu; tính bằng `f32` (trừ AVX-512 FP16, ARM FP16) |
| `bf16` | không | phần mở rộng mới, cần kiểm mức hỗ trợ | Ampere trở đi | Metal 3.1 trở đi, cần kiểm | kiểu chính | CDNA2 trở đi, RDNA3 | AVX-512 BF16, AMX, ARMv8.6 BF16 |
| `fp8` | không | chưa phổ biến | Ada, Hopper trở đi | không | các thế hệ mới, cần kiểm | CDNA3 (MI300) | giả lập |
| `i8` nhân cộng dồn `i32` | `dot4I8Packed` | có | có | có | có | có | AVX-VNNI, ARM SDOT |
| `i4` | lưu | lưu | lưu; một số thế hệ có phép nhân | lưu | lưu | lưu | lưu |
| `tf32` | không | không | Ampere trở đi | không | không (TPU dùng `bf16`) | không | không |
| đơn vị ma trận | không | `VK_KHR_cooperative_matrix` | tensor core | `simdgroup_matrix` | MXU | MFMA, WMMA | AMX (Intel), SME (ARM) |

Một kernel ghi `needs bf16` hay `needs fp8` (`gpu-backends.md` mục 9) mà backend không có thì là lỗi compile, không phải chạy chậm âm thầm.

### 10.4 Luật cho proof kernel

- **Đổi kiểu làm mất thông tin phải tường minh**, như quyết định D-P106 (`i64_sat`): `bf16(x)` làm tròn về số gần nhất, nếu hoà thì về số chẵn; `fp8e4m3_sat(x)` kẹp về ±448 vì kiểu này không có vô cực (không có dạng không `_sat`); `fp8e5m2(x)` cho vô cực khi tràn; `i8_sat`, `i4_sat` kẹp về khoảng. Không có phép đổi ngầm.
- **Số thực hẹp không trap:** tràn cho vô cực hoặc giá trị kẹp, như trên; NaN đi qua như `f32`.
- **Số nguyên hẹp:** cùng luật D-V2 của N7: phép thường phải chứng minh không tràn, hoặc dùng `wrapping_`/`sat_`.
- **Cộng dồn `i32` của `mma` với `i8`:** mỗi tích có trị tuyệt đối không quá 2^14 (−128 × −128), nên cộng K tích không tràn `i32` khi K dưới 131.072 (2^17); kernel chứng minh từ `@bound` của vòng lặp theo K. Đây là chỗ Rux chứng minh được điều mà thư viện C chỉ giả định.
- **Thứ tự cộng:** cộng dồn trên đơn vị ma trận không có thứ tự cố định, nên gate so trong sai số (`gpu-proof.md` mục 6), không so từng bit.

### 10.5 Giả lập trên CPU để test

Tier 0 và bộ giả lập có cài đặt tham chiếu bằng phần mềm, theo cách `rux/softf64.rux` đã làm cho `f64`: đổi kiểu đúng từng bit theo đặc tả (làm tròn, kẹp, NaN), và `mma` tham chiếu cộng dồn `f32` theo một thứ tự cố định. Mọi backend so với bản tham chiếu này trong sai số; phép đổi kiểu thì so từng bit.

### 10.6 Thứ tự

`bf16` trước (TPU cần, hầu hết phần cứng mới có), rồi `i8` với cộng dồn `i32`, rồi `fp8` (hai dạng), rồi `i4` để lưu, cuối cùng chế độ `tf32`. Mỗi kiểu đi theo cùng đường của N7: thiết kế ISA (profile `minor = 2`), Tier 0 và verifier và front end (hàng đợi front end), rồi mỗi backend một agent. Bước G12 trong roadmap, sau G6 (lớp giữa) và trước các backend G7 đến G11.
