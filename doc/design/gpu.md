# Kế hoạch: tính toán trên GPU cho Rux

Trạng thái: PLANNED (2026-12-28). Mục N8 của `doc/design/master-plan.md`; master plan chỉ trỏ tới tài liệu này. Chưa làm gì. Viết trên `develop` tại `2b9af35`, dùng tên `arena` của N7 (`arena-arrow-lanes.md`).

Nguồn: `learn-from-blood.md` mục G (G0 đến G3), thẻ ISA (`doc/rul_isa_card_v1.md`: gợi ý lịch `pol=gpu` (`GpuDispatch`) và bit `CAP_GPU_DISPATCH` đã để dành, chưa backend nào dùng).

Câu hỏi của chủ dự án (2026-12-28): có cần thêm từ khoá ở lệnh cấp phát bộ nhớ để biết cấp phát ở GPU hay CPU không?

Bổ sung cùng ngày, theo chủ dự án: có đủ các loại backend cho từng loại phần cứng tăng tốc, mỗi cái được tối ưu cho đích của nó, kể cả TPU của Google; đây là mặt trận chính để Rux toả sáng (mục 9).

## Mục lục

| Mục | Nội dung |
|---|---|
| 0 | trả lời ngắn: ghi chỗ bộ nhớ ở khai báo `arena` (`on gpu`) |
| 1 đến 3 | hiện trạng, ba cách ghi chỗ, các loại bộ nhớ của GPU |
| 4 | rào, chạy đồng thời và luật chứng minh |
| 5 đến 7 | backend đầu tiên (WGSL qua wgpu), sai số so với CPU, bộ giả lập |
| 8 | các bước G0 đến G5 |
| 9 | ma trận backend: SPIR-V, PTX, MSL, StableHLO (TPU), AMDGCN, chung một lớp giữa |
| 10 | kiểu số của GPU và TPU: `bf16`, `fp8`, `i4`, chế độ `tf32` |
| 11 | phép ma trận trong ISA `.rl`: tầng khối và tầng mảng |
| 12 | quyết định cho chủ dự án (D-G1 đến D-G12) |

## Milestone

Không ghi ngày: mỗi mốc đến sau mốc trước.

```mermaid
flowchart LR
  classDef ms fill:#dbeafe,stroke:#1d4ed8,color:#111
  P0(["G-M0 Điều kiện<br/>tên arena, lane f32 (N7), try (N5)"]):::ms
  P1(["G-M1 Chạy trên bộ giả lập<br/>layout chung, capability Gpu, on gpu"]):::ms
  P2(["G-M2 GPU thật đầu tiên<br/>WGSL qua wgpu, WebGPU"]):::ms
  P3(["G-M3 Bộ nhớ workgroup và rào"]):::ms
  P4(["G-M4 Lớp giữa dùng chung<br/>tầng kernel và tầng mảng"]):::ms
  P5(["G-M5 Kiểu số và phép ma trận<br/>bf16, fp8, i4, tf32, mma"]):::ms
  P6(["G-M6 Đủ các backend<br/>SPIR-V, PTX, MSL, StableHLO, AMDGCN"]):::ms
  P7(["G-M7 Kernel trình diễn<br/>GEMM, FlashAttention, Marlin, ggml"]):::ms
  P0 --> P1 --> P2 --> P3 --> P4 --> P5 --> P6 --> P7
```

## Activity

Các làn dưới một nhánh chạy cùng lúc; điểm gộp chờ tất cả. Ô vàng đi qua hàng đợi front end (một agent mỗi lúc).

```mermaid
flowchart TD
  classDef fork fill:#111,stroke:#111,color:#fff
  classDef queue fill:#fde68a,stroke:#b45309,color:#111
  PRE["Điều kiện: N7 đổi tên arena, lane f32 (N7 V1), try (N5 Q9a)"] --> F1
  F1(["tách"]):::fork
  F1 --> G0["G0 layout struct chung"]
  F1 --> G1["G1 capability Gpu, bộ giả lập trên CPU"]
  G0 --> J1
  G1 --> J1
  J1(["gộp"]):::fork --> G1b["G1b cú pháp on gpu, gpu kernel fn"]:::queue --> G2["G2 backend WGSL, host wgpu-native"] --> F2
  F2(["tách"]):::fork
  F2 --> G2w["G2w host WebGPU, demo trên trang N1"]
  F2 --> G4["G4 bộ nhớ workgroup, rào, luật chứng minh"]
  F2 --> G6["G6 lớp giữa dùng chung"]
  G2w --> J2
  G4 --> J2
  G6 --> J2
  J2(["gộp"]):::fork --> G12["G12 kiểu số bf16, fp8, i4, tf32"]:::queue --> G13["G13 phép ma trận trong ISA"]:::queue --> F3
  F3(["tách: mỗi backend một agent"]):::fork
  F3 --> G7["G7 SPIR-V"]
  F3 --> G8["G8 PTX"]
  F3 --> G9["G9 MSL"]
  F3 --> G10["G10 StableHLO cho TPU"]
  F3 --> G11["G11 AMDGCN, tuỳ chọn"]
  G7 --> J3
  G8 --> J3
  G9 --> J3
  G10 --> J3
  G11 --> J3
  J3(["gộp"]):::fork --> SH["Kernel trình diễn (rewrite-oss.md mục 5):<br/>GEMM kiểu CUTLASS, FlashAttention, Marlin, ggml"]
```

## 0. Trả lời ngắn

**Có, nên ghi chỗ ở ngay khai báo `arena`**, và compiler biết lúc compile arena nào ở đâu:

```
arena xs: f32 on gpu min 0 max 1048576          # bộ nhớ của GPU (storage)
arena ys: f32 on gpu readonly min 0 max 1048576 # GPU chỉ đọc
arena host: f32 min 0 max 1048576               # như hôm nay: CPU

gpu kernel fn scale(n: i64) {
  let i = gpu_id()                    # chỉ số của lần chạy này
  if i < n { xs[i] = ys[i] * 2.0 + 1.0 }
}

entry fn main() -> i64 {
  let g = try gpu_open()                       # capability Gpu, giá trị linear
  try gpu_upload(g, ys, host)                  # chép tường minh CPU -> GPU
  try gpu_run(g, scale, 1048576)               # chạy 1.048.576 lần
  try gpu_download(g, host, xs)                # chép tường minh GPU -> CPU
  gpu_close(g)
  return 0
}
```

Lý do chọn cách này (so với hai cách khác ở mục 2):
- Compiler biết kernel GPU chỉ được chạm arena `on gpu`, và code CPU không được đọc thẳng arena `on gpu`: lỗi để lẫn bộ nhớ thành lỗi compile, không phải crash.
- Mọi lần chép giữa CPU và GPU là một lời gọi nhìn thấy được, có giá, có thể lỗi (`SysResult`, N5). Không có chuyển dữ liệu ngầm như bộ nhớ hợp nhất của CUDA: chi phí ẩn và khó chứng minh.
- GPU tích hợp hoặc bộ nhớ chung (Apple, iGPU): `gpu_upload` có thể không chép gì; code không đổi.

## 1. Hiện trạng

- Chưa có backend GPU. ISA đã để dành `pol=gpu` và `CAP_GPU_DISPATCH`.
- Phần khó nhất thì Rux đã có: `kernel fn` không đệ quy, vòng lặp có `@bound`, chỉ số được chứng minh trong khoảng. Tức là kernel chắc chắn kết thúc và không truy cập ngoài mảng, đúng điều GPU cần. Blood (mục G của `learn-from-blood.md`) chỉ có bộ giả lập `Gpu.Sim` và một ngân sách vòng lặp lúc chạy; Rux chứng minh được thay vì đếm lúc chạy.
- Thiếu: lane `f32` (WGSL không có `f64`; N7 V1), backend sinh WGSL, capability và handle `Gpu`, layout struct chung giữa CPU và shader.

## 2. Ghi chỗ của bộ nhớ: ba cách

| Cách | Ví dụ | Được | Mất |
|---|---|---|---|
| (a) Ghi ở khai báo `arena` | `arena xs: f32 on gpu ...` | biết lúc compile; kernel nào chạm arena nào được kiểm; không cần kiểu mới | arena không đổi chỗ được; muốn ở cả hai nơi thì khai báo hai arena và chép |
| (b) Kiểu có tham số chỗ | `arena xs: Gpu<f32> ...` | cùng ý, viết trong hệ kiểu | thêm kiểu tổng quát chỉ để mang một bit; dài hơn |
| (c) Không ghi, runtime tự chuyển (như CUDA unified memory) | | ít chữ | chi phí ẩn (lỗi trang qua PCIe), không chứng minh được ai đang giữ dữ liệu, khó đo |

Đề xuất (a). Câu hỏi D-G1.

## 3. Các loại bộ nhớ của GPU

WGSL (và mọi API GPU) có bốn loại bộ nhớ. Cách ghi trong Rux:

| Loại (WGSL) | Là gì | Trong Rux | Ghi chú |
|---|---|---|---|
| `storage` (`read` hoặc `read_write`) | bộ nhớ lớn của GPU, mọi lần chạy cùng thấy | `arena NAME: T on gpu` (`readonly` cho `read`) | cỡ tối đa là `max`, như mọi arena |
| `uniform` | nhỏ, chỉ đọc, giống nhau cho mọi lần chạy, có luật căn lề riêng | tham số vô hướng của `gpu kernel fn` (ví dụ `n: i64`) | compiler gom tham số vào một khối uniform, theo layout của G0 |
| `workgroup` | chia sẻ trong một nhóm lần chạy, nhanh, nhỏ (thường vài chục KiB) | `arena tile: f32 on workgroup max 256`, chỉ khai báo được trong `gpu kernel fn` | cần rào (barrier), mục 4 |
| `private` / `function` | riêng của mỗi lần chạy | biến `let`/`var` trong kernel | như hôm nay |

## 4. Rào và chạy đồng thời: chứng minh thế nào

Trên GPU hàng nghìn lần chạy cùng ghi một arena `storage`. Đây là chia sẻ bộ nhớ, điều D4 (`rux-io.md`) cấm giữa các task. Đề xuất giữ tinh thần của D4 bằng chứng minh: **không có hai lần chạy cùng ghi, hoặc một ghi một đọc, cùng một phần tử giữa hai rào**.

- **Bản 1 (G2): chỉ kernel kiểu "map".** Lần chạy `i` chỉ ghi phần tử `i` (hoặc `k*i + c` với `0 <= c < k`) của mỗi arena nó ghi; đọc thì tự do trên arena `readonly` hoặc arena nó không ghi. Bộ sinh nghĩa vụ kiểm chỉ số ghi có đúng dạng đó; cùng cơ chế đã chứng minh chỉ số trong khoảng hôm nay. Tổng, min, max: hàm thư viện viết sẵn (rút gọn theo cây, mục 6), không để người dùng tự viết với nguyên tử.
- **Bản 2 (G4): `on workgroup` và `gpu_barrier()`.** Luật: (1) `gpu_barrier()` chỉ được ở luồng điều khiển đồng nhất (mọi lần chạy trong nhóm cùng tới đó; WGSL cũng tự kiểm điều này); (2) giữa hai rào, các chỉ số ghi của các lần chạy khác nhau trong nhóm không trùng nhau, và không lần chạy nào đọc ô mà lần chạy khác ghi trong cùng đoạn. Kiểm bằng dạng chỉ số tuyến tính theo `local_id` như bản 1; dạng phức tạp hơn bị từ chối.
- **Không có nguyên tử (atomic)** trong bản 1 và 2: cùng quyết định như D-L6 của N6 (chỉ thiết kế khi một việc thật cần).
- **Kết thúc:** mọi vòng lặp có `@bound`, nên kernel chắc chắn dừng. Hệ điều hành có thể giết kernel chạy quá lâu (watchdog của driver); `cost` của kernel (đã có cho vòng lặp cố định) cho ước lượng số bước để chia việc thành nhiều lần chạy.
- **Ngoài mảng:** WGSL tự kẹp chỉ số ngoài mảng (không crash nhưng ra kết quả sai); Rux đã chứng minh chỉ số trong khoảng nên điều đó không xảy ra.
- **Lỗi từ bên ngoài:** mất thiết bị (driver reset), hết bộ nhớ GPU, không có adapter: `gpu_open`, `gpu_upload`, `gpu_run`, `gpu_download` trả `SysResult` (lớp B của `crash-proof-plan.md`), dùng `try` của N5.

## 5. Backend

- **Đầu ra đầu tiên và duy nhất lúc đầu: WGSL**, sinh từ `gpu kernel fn` (lowering: mỗi kernel một entry point `@compute`; arena `on gpu` thành binding `storage`; tham số thành `uniform`). Thư mục mới `rux/gpu/` (`wgsl.rux`).
- **Host trên máy: wgpu-native** qua FFI (API C của `webgpu.h`). wgpu tự dịch WGSL sang Vulkan (Linux, Windows, Android), Metal (macOS, iOS), D3D12 (Windows), nên một đầu ra chạy trên GPU của NVIDIA, AMD, Intel và Apple. Không cần backend riêng cho từng hãng.
- **Host trên web: WebGPU** của trình duyệt, dùng chung với host JS của N1 (W4); một demo GPU trên trang N1.
- **Các backend khác** (SPIR-V, PTX, MSL, StableHLO cho TPU, AMDGCN): mục 9, mỗi cái một backend riêng trên một lớp giữa dùng chung, cùng ngữ nghĩa với WGSL.
- **Kiểu:** `f32`, `i32`, `u32`, `bool` của WGSL; `f16` khi thiết bị hỗ trợ. Không có `f64` và `i64` trong WGSL lõi: kernel `on gpu` dùng `i64` cho chỉ số trong Rux được hạ xuống `u32`/`i32` khi kernel chứng minh được giá trị dưới 2^31; không chứng minh được thì từ chối.

## 6. Kết quả số và so sánh với CPU

- WGSL không bảo đảm đúng IEEE từng bit cho mọi phép (một số phép có sai số cho phép theo ULP, số rất nhỏ có thể bị đưa về 0). Nên gate so kết quả GPU với kernel CPU **trong một sai số khai báo** (ULP), không so từng bit.
- `ReduceSum` của Rux trên CPU có thứ tự cộng cố định (cây 8 lane, giống nhau trên mọi tier). Trên GPU: (a) cài đúng thứ tự cây đó (tất định, chậm hơn), hoặc (b) cây theo workgroup, kết quả khác trong sai số. Câu hỏi D-G3.

## 7. Bộ giả lập trên CPU (test trước khi có GPU)

`Gpu.Sim`: chạy `gpu kernel fn` trên CPU bằng Tier 0, mỗi lần chạy một lượt, theo một thứ tự chọn được. Chạy nhiều thứ tự (theo cách của bộ lập lịch tất định X4 trong `rux-test.md`) để bắt lỗi chia sẻ mà chứng minh bỏ sót. Có chèn lỗi: mất thiết bị, hết bộ nhớ, để test nhánh `Err`. Container CI không có GPU nên mọi test chạy được bằng bộ giả lập; một bước tuỳ chọn chạy WGSL thật trên Vulkan phần mềm (lavapipe của Mesa, cần kiểm wgpu có chạy được trên đó không).

## 8. Các bước

| Bước | Việc | Gate | Phụ thuộc | Agent |
|---|---|---|---|---|
| G0 | Layout struct chung: một khai báo Rux sinh layout cho CPU và WGSL (luật căn lề của `storage` và `uniform`), kèm kiểm offset | offset khớp với `naga` hoặc wgpu báo ra cho cùng struct | N7 R (tên `arena`) | 1 |
| G1 | Capability `Gpu`, handle `linear struct`, `gpu_open`/`upload`/`run`/`download` trả `SysResult`; cài đặt đầu tiên là `Gpu.Sim` | kernel map và kernel tổng chạy trên bộ giả lập cho cùng kết quả với `kernel fn` CPU; nhánh `Err` có test | N5 Q9a (`try`), N7 V1 (`f32`) | 1 |
| G1b | Cú pháp `on gpu`, `on workgroup`, `gpu kernel fn`, luật "kernel chỉ chạm arena `on gpu`" và luật ghi của bản 1 (mục 4) | test đỏ: kernel ghi `xs[i+1]` bị từ chối; code CPU đọc arena `on gpu` bị từ chối | hàng đợi front end | 1 |
| G2 | Backend WGSL và host wgpu-native qua FFI | cùng kết quả với bộ giả lập trong sai số trên mọi test G1; WGSL sinh ra qua bộ kiểm của `naga` | G1, G1b; GPU thật trên máy chủ dự án (D-G5) | 1 |
| G2w | Host WebGPU trên web, demo trên trang N1 | cùng kết quả trong trình duyệt có WebGPU | G2, N1 W4 | 1 |
| G3 | Shader đồ hoạ cho UI (mục D của `learn-from-blood.md`) | | G2 | sau |
| G4 | `on workgroup`, `gpu_barrier`, luật chứng minh của bản 2 | test đỏ cho ghi chồng giữa hai rào và rào trong nhánh không đồng nhất | G2 | 1 |
| G5 | PTX hoặc SPIR-V trực tiếp (tuỳ chọn) | cùng kết quả với WGSL | G2; chỉ khi số đo cho thấy cần | 1 mỗi backend |

**Gate chung:** (1) cùng kết quả với kernel CPU trong sai số ULP khai báo; (2) benchmark so với cùng kernel chạy SIMD trên CPU (N7 V2), có cả thời gian chép CPU sang GPU, dưới khoá đo của N4; ghi rõ cỡ dữ liệu từ đó GPU thắng; (3) không thay đổi byte của chương trình không dùng GPU.

**Song song:** G0 và G1 song song (2 agent, file khác nhau: G0 trong `rux/gpu/abi`, G1 trong thư viện và runtime). G1b đi hàng đợi front end. G2 một agent (thư mục mới `rux/gpu/`, không đụng `x64`). G2w song song với G4.

## 9. Ma trận backend: mỗi loại phần cứng một backend, chung một lớp giữa

Chủ dự án muốn đủ các backend, mỗi cái tối ưu cho đích của nó. Để không mỗi backend tự hạ code lại từ đầu, compiler có **hai lớp giữa dùng chung**:

- **Lớp kernel (SIMT):** từ `gpu kernel fn` (ảnh `.rl` với `pol=gpu`) sang một dạng trung gian có: chỉ số lần chạy, các loại bộ nhớ (mục 3), rào, phép nhóm con (subgroup: xáo trộn, rút gọn trong nhóm 32 hoặc 64 lần chạy), và **phép khối ma trận** (nhân một khối nhỏ, ví dụ 16x16, trên đơn vị ma trận của phần cứng). Mọi kiểm tra và chứng minh (mục 4) làm ở lớp này, một lần. Các backend WGSL, SPIR-V, PTX, MSL chỉ còn việc in ra.
- **Lớp mảng:** phép trên cả arena (map, reduce, broadcast, matmul, convolution, gather) với cỡ biết lúc compile. TPU chỉ chạy được kiểu này (StableHLO). Các phép mảng cũng hạ được xuống lớp kernel, nên một chương trình viết bằng phép mảng chạy được trên mọi backend.

Thư mục đề xuất: `rux/gpu/ir/` (hai lớp giữa), `rux/gpu/wgsl/`, `rux/gpu/spirv/`, `rux/gpu/ptx/`, `rux/gpu/msl/`, `rux/gpu/hlo/`, `rux/gpu/amdgcn/`.

| Backend | Phần cứng | Mở thêm so với WGSL | Rux cần thêm | Test khi không có phần cứng | Thứ tự |
|---|---|---|---|---|---|
| **WGSL qua wgpu** (G2) | NVIDIA, AMD, Intel, Apple, điện thoại (Pixel: GPU Mali qua Vulkan), web | (gốc) | lane `f32` (N7) | bộ giả lập; Vulkan phần mềm (lavapipe) | 1 |
| **SPIR-V cho Vulkan, trực tiếp** | NVIDIA, AMD, Intel (Arc và iGPU), Android | `f64` và `i64` khi thiết bị có; subgroup đầy đủ; đơn vị ma trận qua `VK_KHR_cooperative_matrix`; `bf16` qua phần mở rộng mới (cần kiểm mức hỗ trợ) | phép khối ma trận ở lớp kernel; lane `bf16` | `spirv-val` kiểm module; lavapipe chạy được phần không cần ma trận | 2: một backend phủ ba hãng, và là đường cho Intel |
| **PTX (CUDA)** | NVIDIA | tensor core (lệnh `mma`), bộ nhớ shared điều khiển tay, xáo trộn trong warp, `bf16`, `fp8`; `f64` đầy đủ | như SPIR-V, thêm `fp8` | `ptxas` của CUDA toolkit kiểm PTX không cần GPU; chạy thật cần GPU NVIDIA | 3: tốc độ cao nhất trên NVIDIA |
| **MSL (Metal), trực tiếp** | Apple (M-series, iPhone) | đơn vị ma trận `simdgroup_matrix`, bộ nhớ hợp nhất (chép không tốn); `bf16` (Metal 3.1, cần kiểm); **không có `f64`** | phép khối ma trận | cần máy Mac (trình dịch Metal chỉ có trên macOS) | 4 |
| **StableHLO qua XLA (TPU)** | TPU của Google Cloud; cũng chạy được trên GPU và CPU qua XLA | mảng nhân ma trận lớn (systolic), `bf16`; mô hình khác hẳn: cả đồ thị phép mảng, cỡ cố định lúc compile | lớp mảng; lane `bf16`; cỡ arena biết lúc compile (arena của Rux đã có `max` cố định, cần thêm cỡ chính xác) | runtime PJRT có plugin CPU: cùng chương trình StableHLO chạy trên CPU cho kết quả so được; kernel viết tay cho TPU (Pallas) để sau | 5: chỉ khi Rux làm việc ML |
| **AMDGCN (ROCm), trực tiếp** | AMD dòng datacenter (Instinct, đơn vị MFMA), RDNA3 (WMMA) | đơn vị ma trận của AMD ở tốc độ đầy đủ | như PTX | không có cách chạy thật; chỉ kiểm bằng công cụ của ROCm | 6: AMD dùng SPIR-V trước; chỉ làm khi số đo cho thấy cần |
| **Intel** | Intel Arc, iGPU, dòng datacenter | đơn vị ma trận XMX | | | đi qua SPIR-V (Vulkan, hoặc SPIR-V của OpenCL/Level Zero), không làm backend riêng |

Chưa đưa vào: NPU của điện thoại và laptop (Apple Neural Engine, NPU của Qualcomm, Intel): không có giao diện lập trình mở ở mức kernel, chỉ qua Core ML hay thư viện của hãng.

**Ngôn ngữ cần thêm, dùng chung cho mọi backend:**
- Lane `f16`, `bf16`, `f32` (N7 V4 thêm `bf16`; `fp8` khi làm PTX), `f64` cho backend có nó (backend không có thì từ chối kernel dùng `f64`, lỗi compile).
- Phép khối ma trận: ví dụ `mma(tile_a, tile_b, acc)` trên arena `on workgroup` có cỡ khối cố định; Tier 0 và bộ giả lập có cài đặt tham chiếu để so.
- Phép nhóm con: `subgroup_sum`, `subgroup_shuffle`; cỡ nhóm là hằng của backend, kernel phải đúng với mọi cỡ được phép (32, 64), bộ giả lập chạy cả hai.
- Kernel khai báo nó cần gì (`needs f64`, `needs matrix`), backend không có thì là lỗi compile có thông báo rõ, không phải lỗi lúc chạy.

**Gate của mỗi backend:** cùng bộ test của G1 chạy trên backend đó cho cùng kết quả với bộ giả lập trong sai số; module sinh ra qua bộ kiểm của nền tảng (`naga`, `spirv-val`, `ptxas`, trình dịch Metal, trình kiểm StableHLO); benchmark trên phần cứng thật so với thư viện của hãng cho cùng phép (ví dụ GEMM so với cuBLAS, rocBLAS, MPS, oneMKL) dưới khoá đo.

**Phần cứng và tiền:** chạy thật cần GPU NVIDIA, AMD, máy Mac, hoặc TPU (chỉ có trên Google Cloud). Thuê máy trên cloud tốn tiền, nên mỗi lần thuê cần chủ dự án đồng ý; trước đó mọi backend được kiểm bằng công cụ kiểm module và bộ giả lập.

**Agent:** lớp giữa (`rux/gpu/ir/`) do một agent làm trước và giữ ổn định; sau đó mỗi backend một agent, song song, mỗi agent một thư mục; thay đổi ở lớp giữa đi qua agent giữ lớp đó (như hàng đợi front end). Gate chạy trên phần cứng thật thì lần lượt theo máy có.

**Bước:** G6 lớp giữa (tách từ G2 khi có backend thứ hai), G7 SPIR-V, G8 PTX, G9 MSL, G10 lớp mảng và StableHLO, G11 AMDGCN (tuỳ chọn).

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

Một kernel ghi `needs bf16` hay `needs fp8` (mục 9) mà backend không có thì là lỗi compile, không phải chạy chậm âm thầm.

### 10.4 Luật cho proof kernel

- **Đổi kiểu làm mất thông tin phải tường minh**, như quyết định D-P106 (`i64_sat`): `bf16(x)` làm tròn về số gần nhất, nếu hoà thì về số chẵn; `fp8e4m3_sat(x)` kẹp về ±448 vì kiểu này không có vô cực (không có dạng không `_sat`); `fp8e5m2(x)` cho vô cực khi tràn; `i8_sat`, `i4_sat` kẹp về khoảng. Không có phép đổi ngầm.
- **Số thực hẹp không trap:** tràn cho vô cực hoặc giá trị kẹp, như trên; NaN đi qua như `f32`.
- **Số nguyên hẹp:** cùng luật D-V2 của N7: phép thường phải chứng minh không tràn, hoặc dùng `wrapping_`/`sat_`.
- **Cộng dồn `i32` của `mma` với `i8`:** mỗi tích có trị tuyệt đối không quá 2^14 (−128 × −128), nên cộng K tích không tràn `i32` khi K dưới 131.072 (2^17); kernel chứng minh từ `@bound` của vòng lặp theo K. Đây là chỗ Rux chứng minh được điều mà thư viện C chỉ giả định.
- **Thứ tự cộng:** cộng dồn trên đơn vị ma trận không có thứ tự cố định, nên gate so trong sai số (mục 6), không so từng bit.

### 10.5 Giả lập trên CPU để test

Tier 0 và bộ giả lập có cài đặt tham chiếu bằng phần mềm, theo cách `rux/softf64.rux` đã làm cho `f64`: đổi kiểu đúng từng bit theo đặc tả (làm tròn, kẹp, NaN), và `mma` tham chiếu cộng dồn `f32` theo một thứ tự cố định. Mọi backend so với bản tham chiếu này trong sai số; phép đổi kiểu thì so từng bit.

### 10.6 Thứ tự

`bf16` trước (TPU cần, hầu hết phần cứng mới có), rồi `i8` với cộng dồn `i32`, rồi `fp8` (hai dạng), rồi `i4` để lưu, cuối cùng chế độ `tf32`. Mỗi kiểu đi theo cùng đường của N7: thiết kế ISA (profile `minor = 2`), Tier 0 và verifier và front end (hàng đợi front end), rồi mỗi backend một agent. Bước G12 trong roadmap, sau G6 (lớp giữa) và trước các backend G7 đến G11.

## 11. Phép ma trận trong ISA `.rl` (bổ sung 2026-12-28)

Chủ dự án hỏi có cần thêm phép ma trận vào ISA không. **Có, một bộ nhỏ, trong cùng profile ISA mới với các lane (`minor = 2`), không phải cả một thư viện BLAS.** Lý do: đơn vị ma trận của phần cứng (tensor core, `simdgroup_matrix`, cooperative matrix, MXU của TPU, AMX và SME trên CPU) chỉ dùng được khi chương trình nói rõ "nhân một khối", còn vòng lặp từng phần tử thì backend không đoán lại được. Convolution, softmax, attention, FFT vẫn là code thư viện viết bằng các phép này.

Hai tầng, khớp với hai lớp giữa của mục 9:

### 11.1 Tầng khối (trong `gpu kernel fn` và `kernel fn` trên CPU)

Khối (tile) là một giá trị SSA mới: một mảnh ma trận nhỏ cỡ cố định, nằm trong thanh ghi. Mã hoá trong `type_lane`: 4 bit cao là kiểu phần tử (`bf16`, `f16`, `fp8e4m3`, `fp8e5m2`, `i8`, `u8`, `f32`, `i32`, `f64`, của N7 và mục 10), 4 bit thấp là một mã độ rộng mới nghĩa là "khối". Cỡ khối và cách xếp (theo hàng hay theo cột) nằm trong một bản ghi proof mới (`rule=tile_shape`), trỏ tới bằng `proof_idx`, như `FuncSig` hôm nay.

Số opcode dưới đây là đề xuất (khoảng `0xA0` trở đi còn trống; ISA v1 dùng tới `0x92`).

| Opcode | Dạng | Làm gì | Nghĩa vụ chứng minh |
|---|---|---|---|
| `TileArg` (`0xA0`) | `TileArg a=$stride b=$extra` | toán hạng thứ ba và thứ tư cho node sau nó, như `CallArg` (khung lệnh chỉ có hai toán hạng) | |
| `TileZero` (`0xA1`) | `TileZero <acc tile> proof=<shape>` | khối cộng dồn bằng 0 | |
| `TileLoad` (`0xA2`) | `TileArg a=$stride` rồi `TileLoad <tile> proof=<shape> a=<arena slot> b=$offset` | nạp một khối từ arena (thường `on workgroup` hoặc `on gpu`), bước hàng là `stride` | `0 <= offset`, `stride >= số cột`, `offset + (số hàng - 1) * stride + số cột <= len(arena)`: cùng loại nghĩa vụ chỉ số đã có |
| `TileMma` (`0xA3`) | `TileArg a=$acc` rồi `TileMma <acc tile> proof=<shape> a=$A b=$B` | `acc + A x B`; kiểu của `A`, `B`, `acc` theo bảng 10.2; chế độ `tf32` là một bit trong `schedule_hint` | kiểu khớp bảng 10.2; với `i8` cộng dồn `i32`: số lần `TileMma` vào cùng khối nhân K không quá 2^17 (từ `@bound` của vòng lặp, mục 10.4) |
| `TileStore` (`0xA4`) | `TileArg a=$stride b=$tile` rồi `TileStore proof=<shape> a=<arena slot> b=$offset` | ghi khối ra arena | như `TileLoad`; trên GPU thêm luật ghi không chồng của mục 4 |
| `TileConvert` (`0xA5`) | `TileConvert <tile kiểu mới> a=$tile` | đổi kiểu cả khối (ví dụ `f32` sang `bf16` để lưu) | đổi làm mất thông tin phải dùng dạng tường minh (`_sat`), mục 10.4 |

Cỡ khối được phép (bản ghi `tile_shape`, verifier kiểm): `16x16x16` cho `bf16`/`f16`, `16x16x32` cho `fp8`/`i8`, `16x16x8` cho `f32` chế độ `tf32`, `8x8x4` cho `f64`. Backend có khối nhỏ hơn (ví dụ `simdgroup_matrix` 8x8 của Apple) tự chia; backend có khối lớn hơn tự ghép.

**Luật riêng trên GPU:** một phép khối do cả một nhóm con (warp, wave, simdgroup) cùng làm, nên nó chỉ được ở luồng điều khiển đồng nhất, cùng luật với `gpu_barrier()` (mục 4). Verifier từ chối phép khối trong nhánh phụ thuộc chỉ số lần chạy.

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

- Thiết kế ISA (bảng opcode, bản ghi `tile_shape` và `array_shape`, ngữ nghĩa) làm **cùng** V0 của N7: một lần sửa `rul_spec_v1.md` cho cả lane mới, kiểu mới (mục 10) và phép ma trận.
- Tier 0, verifier, front end (`tile_load`, `mma`, `tile_store` trong kernel; `matmul`, `reduce`, `transpose`, `broadcast` trên arena có `shape`): bước G13, hàng đợi front end và hàng đợi ISA, sau G12 (kiểu số).
- Hạ trên CPU (x64, aarch64): trong hàng đợi backend của mỗi CPU, sau N7 V2 và V3.
- Hạ trên GPU và TPU: trong mỗi backend G7 đến G11, mỗi backend một agent, như đã chia.

## 12. Quyết định cho chủ dự án

| Nr | Câu hỏi | Lựa chọn | Đề xuất |
|---|---|---|---|
| D-G1 | Ghi chỗ của bộ nhớ | (a) `on gpu` ở khai báo `arena`; (b) kiểu `Gpu<T>`; (c) runtime tự chuyển | (a) |
| D-G2 | Chép giữa CPU và GPU | tường minh (`gpu_upload`, `gpu_download`); ngầm | tường minh; GPU bộ nhớ chung thì lời gọi không chép gì |
| D-G3 | Phép tổng trên GPU | (a) cùng thứ tự cây với CPU, tất định; (b) cây theo workgroup, trong sai số | (b) mặc định, (a) khi người dùng đòi tất định (một cờ của kernel) |
| D-G4 | Host đầu tiên | wgpu-native trên Linux; WebGPU trên web | wgpu-native trên Linux (đo được, chạy trong gate); web ngay sau cho trang N1 |
| D-G5 | Máy có GPU nào để chạy gate thật | | cho biết GPU trên máy Linux (hãng, model); không có thì gate dùng bộ giả lập và Vulkan phần mềm |
| D-G6 | CUDA (PTX) | làm ngay; chỉ khi số đo cần | chỉ khi số đo cho thấy WGSL qua wgpu chậm rõ trên NVIDIA |
| D-G7 | Tên từ khoá | `on gpu`, `on workgroup`, `gpu kernel fn`; khác | như vậy; ngắn và đọc được |
| D-G8 | Thứ tự các backend sau WGSL | SPIR-V, PTX, MSL, StableHLO, AMDGCN; khác | như vậy: SPIR-V phủ ba hãng trước, PTX cho tốc độ NVIDIA, MSL khi có máy Mac, StableHLO khi Rux làm ML |
| D-G9 | Phần cứng để chạy thật | máy của chủ dự án; thuê cloud | máy có sẵn trước; thuê cloud (GPU NVIDIA, TPU) chỉ khi một backend đã qua kiểm module và bộ giả lập, mỗi lần thuê chủ dự án duyệt |
| D-G10 | Kiểu số của bộ tăng tốc | thêm `bf16`, `fp8e4m3`, `fp8e5m2`, `i4` (lưu), chế độ `tf32`, và `mma` nhiều độ chính xác; chỉ `bf16` | thêm cả bộ, theo thứ tự ở mục 10.6; đổi kiểu mất thông tin luôn tường minh |
| D-G11 | Phép ma trận trong ISA | (a) bộ nhỏ: tầng khối (`TileLoad`, `TileMma`, `TileStore`, ...) và tầng mảng (`ArrMatMul`, `ArrReduce`, `ArrTranspose`, `ArrBroadcast`) trong profile `minor = 2`; (b) cả thư viện BLAS trong ISA; (c) không thêm, để thư viện viết vòng lặp | (a): đủ để dùng đơn vị ma trận và TPU; phần còn lại là thư viện |
| D-G12 | Cỡ khối được phép | như mục 11.1; cho phép mọi cỡ | như 11.1: verifier và Tier 0 đơn giản, backend tự chia hoặc ghép |
