# GPU: backend đầu tiên, các bước, ma trận backend

Một phần của kế hoạch GPU (N8), tách từ `gpu.md` ngày 2026-12-28, không đổi nội dung. Số mục giữ như trước khi tách: 0 và 12 ở `gpu.md`; 1 đến 3 ở `gpu-memory.md`; 4, 6, 7 ở `gpu-proof.md`; 5, 8, 9 ở `gpu-backends.md`; 10 ở `gpu-types.md`; 11 ở `gpu-matrix.md`. Chỉ mục và sơ đồ: `gpu.md`.

## 5. Backend

- **Đầu ra đầu tiên và duy nhất lúc đầu: WGSL**, sinh từ `gpu kernel fn` (lowering: mỗi kernel một entry point `@compute`; arena `on gpu` thành binding `storage`; tham số thành `uniform`). Thư mục mới `rux/gpu/` (`wgsl.rux`).
- **Host trên máy: wgpu-native** qua FFI (API C của `webgpu.h`). wgpu tự dịch WGSL sang Vulkan (Linux, Windows, Android), Metal (macOS, iOS), D3D12 (Windows), nên một đầu ra chạy trên GPU của NVIDIA, AMD, Intel và Apple. Không cần backend riêng cho từng hãng.
- **Host trên web: WebGPU** của trình duyệt, dùng chung với host JS của N1 (W4); một demo GPU trên trang N1.
- **Các backend khác** (SPIR-V, PTX, MSL, StableHLO cho TPU, AMDGCN): mục 9, mỗi cái một backend riêng trên một lớp giữa dùng chung, cùng ngữ nghĩa với WGSL.
- **Kiểu:** `f32`, `i32`, `u32`, `bool` của WGSL; `f16` khi thiết bị hỗ trợ. Không có `f64` và `i64` trong WGSL lõi: kernel `on gpu` dùng `i64` cho chỉ số trong Rux được hạ xuống `u32`/`i32` khi kernel chứng minh được giá trị dưới 2^31; không chứng minh được thì từ chối.

## 8. Các bước

| Bước | Việc | Gate | Phụ thuộc | Agent |
|---|---|---|---|---|
| G0 | Layout struct chung: một khai báo Rux sinh layout cho CPU và WGSL (luật căn lề của `storage` và `uniform`), kèm kiểm offset | offset khớp với `naga` hoặc wgpu báo ra cho cùng struct | N7 R (tên `arena`) | 1 |
| G1 | Capability `Gpu`, handle `linear struct`, `gpu_open`/`upload`/`run`/`download` trả `SysResult`; cài đặt đầu tiên là `Gpu.Sim` | kernel map và kernel tổng chạy trên bộ giả lập cho cùng kết quả với `kernel fn` CPU; nhánh `Err` có test | N5 Q9a (`try`), N7 V1 (`f32`) | 1 |
| G1b | Cú pháp `on gpu`, `on workgroup`, `gpu kernel fn`, luật "kernel chỉ chạm arena `on gpu`" và luật ghi của bản 1 (`gpu-proof.md` mục 4) | test đỏ: kernel ghi `xs[i+1]` bị từ chối; code CPU đọc arena `on gpu` bị từ chối | hàng đợi front end | 1 |
| G2 | Backend WGSL và host wgpu-native qua FFI | cùng kết quả với bộ giả lập trong sai số trên mọi test G1; WGSL sinh ra qua bộ kiểm của `naga` | G1, G1b; GPU thật trên máy chủ dự án (D-G5) | 1 |
| G2w | Host WebGPU trên web, demo trên trang N1 | cùng kết quả trong trình duyệt có WebGPU | G2, N1 W4 | 1 |
| G3 | Shader đồ hoạ cho UI (mục D của `learn-from-blood.md`) | | G2 | sau |
| G4 | `on workgroup`, `gpu_barrier`, luật chứng minh của bản 2 | test đỏ cho ghi chồng giữa hai rào và rào trong nhánh không đồng nhất | G2 | 1 |
| G5 | PTX hoặc SPIR-V trực tiếp (tuỳ chọn) | cùng kết quả với WGSL | G2; chỉ khi số đo cho thấy cần | 1 mỗi backend |

**Gate chung:** (1) cùng kết quả với kernel CPU trong sai số ULP khai báo; (2) benchmark so với cùng kernel chạy SIMD trên CPU (N7 V2), có cả thời gian chép CPU sang GPU, dưới khoá đo của N4; ghi rõ cỡ dữ liệu từ đó GPU thắng; (3) không thay đổi byte của chương trình không dùng GPU.

**Song song:** G0 và G1 song song (2 agent, file khác nhau: G0 trong `rux/gpu/abi`, G1 trong thư viện và runtime). G1b đi hàng đợi front end. G2 một agent (thư mục mới `rux/gpu/`, không đụng `x64`). G2w song song với G4.

## 9. Ma trận backend: mỗi loại phần cứng một backend, chung một lớp giữa

Chủ dự án muốn đủ các backend, mỗi cái tối ưu cho đích của nó. Để không mỗi backend tự hạ code lại từ đầu, compiler có **hai lớp giữa dùng chung**:

- **Lớp kernel (SIMT):** từ `gpu kernel fn` (ảnh `.rl` với `pol=gpu`) sang một dạng trung gian có: chỉ số lần chạy, các loại bộ nhớ (`gpu-memory.md` mục 3), rào, phép nhóm con (subgroup: xáo trộn, rút gọn trong nhóm 32 hoặc 64 lần chạy), và **phép khối ma trận** (nhân một khối nhỏ, ví dụ 16x16, trên đơn vị ma trận của phần cứng). Mọi kiểm tra và chứng minh (`gpu-proof.md` mục 4) làm ở lớp này, một lần. Các backend WGSL, SPIR-V, PTX, MSL chỉ còn việc in ra.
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
