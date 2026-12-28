# Kế hoạch: tính toán trên GPU cho Rux

Trạng thái: PLANNED (2026-12-28). Mục N8 của `doc/design/master-plan.md`; master plan chỉ trỏ tới tài liệu này. Chưa làm gì. Viết trên `develop` tại `2b9af35`, dùng tên `arena` của N7 (`arena-arrow-lanes.md`).

Nguồn: `learn-from-blood.md` mục G (G0 đến G3), thẻ ISA (`doc/rul_isa_card_v1.md`: gợi ý lịch `pol=gpu` (`GpuDispatch`) và bit `CAP_GPU_DISPATCH` đã để dành, chưa backend nào dùng).

Câu hỏi của chủ dự án (2026-12-28): có cần thêm từ khoá ở lệnh cấp phát bộ nhớ để biết cấp phát ở GPU hay CPU không?

Bổ sung cùng ngày, theo chủ dự án: có đủ các loại backend cho từng loại phần cứng tăng tốc, mỗi cái được tối ưu cho đích của nó, kể cả TPU của Google; đây là mặt trận chính để Rux toả sáng (`gpu-backends.md` mục 9).

## Các file của kế hoạch GPU

| File | Nội dung |
|---|---|
| `gpu.md` (file này) | chỉ mục, milestone, activity, trả lời ngắn (mục 0), quyết định (mục 12) |
| `gpu-memory.md` | hiện trạng, ba cách ghi chỗ bộ nhớ, các loại bộ nhớ của GPU (mục 1 đến 3) |
| `gpu-proof.md` | rào, chạy đồng thời và luật chứng minh; sai số so với CPU; bộ giả lập (mục 4, 6, 7) |
| `gpu-backends.md` | backend đầu tiên (WGSL), các bước G0 đến G5, ma trận backend SPIR-V, PTX, MSL, StableHLO, AMDGCN (mục 5, 8, 9) |
| `gpu-types.md` | kiểu số `bf16`, `fp8`, `i4`, chế độ `tf32`, phần cứng nào có gì (mục 10) |
| `gpu-matrix.md` | phép ma trận trong ISA `.rl`: tầng khối và tầng mảng (mục 11) |
| `rewrite-oss.md` mục 5 | kernel trình diễn: GEMM kiểu CUTLASS, FlashAttention, Marlin, ggml |

## Cách đọc màu

Cùng một bảng màu với `master-plan.md`:
- vàng: một agent, làm tuần tự (thường vì đi qua hàng đợi front end hay một thư mục chung);
- xanh lá: tách được cho nhiều agent làm song song (số agent ghi trong ô);
- xám: việc của chủ dự án (duyệt, thuê máy, đăng);
- đỏ: một agent, dừng mọi việc khác.

## Milestone

Không ghi ngày: mỗi mốc đến sau mốc trước. Trong mỗi mốc là các việc của nó, tô màu theo cách làm.

```mermaid
flowchart TB
  classDef one fill:#fde68a,stroke:#b45309,color:#111
  classDef multi fill:#bbf7d0,stroke:#15803d,color:#111
  classDef owner fill:#e5e7eb,stroke:#6b7280,color:#111
  classDef alone fill:#fecaca,stroke:#b91c1c,color:#111

  subgraph LEG["Chú thích"]
    direction LR
    l1["1 agent, tuần tự"]:::one
    l2["nhiều agent song song"]:::multi
    l3["chủ dự án"]:::owner
    l4["1 agent, dừng việc khác"]:::alone
  end

  subgraph GM0["G-M0 Điều kiện"]
    direction LR
    a0["đổi tên arena (N7)"]:::alone
    b0["lane f32 (N7 V1), try (N5)"]:::one
  end
  subgraph GM1["G-M1 Chạy trên bộ giả lập"]
    direction LR
    a1["G0 layout chung, G1 capability Gpu và bộ giả lập<br/>2 agent"]:::multi
    b1["G1b cú pháp on gpu"]:::one
  end
  subgraph GM2["G-M2 GPU thật đầu tiên"]
    direction LR
    a2["G2 WGSL, host wgpu-native"]:::one
    b2["G2w WebGPU trên web"]:::one
    c2["máy có GPU để chạy gate"]:::owner
  end
  subgraph GM3["G-M3 Bộ nhớ workgroup và rào"]
    direction LR
    a3["G4 luật rào và ghi không chồng"]:::one
  end
  subgraph GM4["G-M4 Lớp giữa dùng chung"]
    direction LR
    a4["G6 tầng kernel và tầng mảng"]:::one
  end
  subgraph GM5["G-M5 Kiểu số và phép ma trận"]
    direction LR
    a5["G12 bf16, fp8, i4, tf32"]:::one
    b5["G13 opcode ma trận"]:::one
  end
  subgraph GM6["G-M6 Đủ các backend"]
    direction LR
    a6["G7 to G11 SPIR-V, PTX, MSL, StableHLO, AMDGCN<br/>1 agent mỗi backend"]:::multi
    b6["thuê GPU, TPU trên cloud"]:::owner
  end
  subgraph GM7["G-M7 Kernel trình diễn"]
    direction LR
    a7["GEMM, FlashAttention, Marlin, ggml<br/>1 agent mỗi kernel"]:::multi
  end
  LEG ~~~ GM0
  GM0 --> GM1 --> GM2 --> GM3 --> GM4 --> GM5 --> GM6 --> GM7
  style LEG fill:#ffffff,stroke:#94a3b8,color:#111
  style GM0 fill:#ffffff,stroke:#94a3b8,color:#111
  style GM1 fill:#ffffff,stroke:#94a3b8,color:#111
  style GM2 fill:#ffffff,stroke:#94a3b8,color:#111
  style GM3 fill:#ffffff,stroke:#94a3b8,color:#111
  style GM4 fill:#ffffff,stroke:#94a3b8,color:#111
  style GM5 fill:#ffffff,stroke:#94a3b8,color:#111
  style GM6 fill:#ffffff,stroke:#94a3b8,color:#111
  style GM7 fill:#ffffff,stroke:#94a3b8,color:#111
```

## Activity

Các làn dưới một điểm tách chạy cùng lúc; điểm gộp chờ tất cả. Màu như ở trên.

```mermaid
flowchart TD
  classDef fork fill:#111,stroke:#111,color:#fff
  classDef one fill:#fde68a,stroke:#b45309,color:#111
  classDef multi fill:#bbf7d0,stroke:#15803d,color:#111
  classDef alone fill:#fecaca,stroke:#b91c1c,color:#111
  PRE["Điều kiện: N7 đổi tên arena, lane f32, try"]:::alone --> F1
  F1(["tách"]):::fork
  F1 --> G0["G0 layout struct chung"]:::multi
  F1 --> G1["G1 capability Gpu, bộ giả lập trên CPU"]:::multi
  G0 --> J1
  G1 --> J1
  J1(["gộp"]):::fork --> G1b["G1b cú pháp on gpu, gpu kernel fn"]:::one --> G2["G2 backend WGSL, host wgpu-native"]:::one --> F2
  F2(["tách"]):::fork
  F2 --> G2w["G2w host WebGPU, demo trên trang N1"]:::multi
  F2 --> G4["G4 bộ nhớ workgroup, rào, luật chứng minh"]:::multi
  F2 --> G6["G6 lớp giữa dùng chung"]:::multi
  G2w --> J2
  G4 --> J2
  G6 --> J2
  J2(["gộp"]):::fork --> G12["G12 kiểu số bf16, fp8, i4, tf32"]:::one --> G13["G13 phép ma trận trong ISA"]:::one --> F3
  F3(["tách: 1 agent mỗi backend"]):::fork
  F3 --> G7["G7 SPIR-V"]:::multi
  F3 --> G8["G8 PTX"]:::multi
  F3 --> G9["G9 MSL"]:::multi
  F3 --> G10["G10 StableHLO cho TPU"]:::multi
  F3 --> G11["G11 AMDGCN, tuỳ chọn"]:::multi
  G7 --> J3
  G8 --> J3
  G9 --> J3
  G10 --> J3
  G11 --> J3
  J3(["gộp"]):::fork --> SH["Kernel trình diễn: GEMM, FlashAttention, Marlin, ggml<br/>1 agent mỗi kernel"]:::multi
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

Lý do chọn cách này (so với hai cách khác ở `gpu-memory.md` mục 2):
- Compiler biết kernel GPU chỉ được chạm arena `on gpu`, và code CPU không được đọc thẳng arena `on gpu`: lỗi để lẫn bộ nhớ thành lỗi compile, không phải crash.
- Mọi lần chép giữa CPU và GPU là một lời gọi nhìn thấy được, có giá, có thể lỗi (`SysResult`, N5). Không có chuyển dữ liệu ngầm như bộ nhớ hợp nhất của CUDA: chi phí ẩn và khó chứng minh.
- GPU tích hợp hoặc bộ nhớ chung (Apple, iGPU): `gpu_upload` có thể không chép gì; code không đổi.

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
| D-G10 | Kiểu số của bộ tăng tốc | thêm `bf16`, `fp8e4m3`, `fp8e5m2`, `i4` (lưu), chế độ `tf32`, và `mma` nhiều độ chính xác; chỉ `bf16` | thêm cả bộ, theo thứ tự ở `gpu-types.md` mục 10.6; đổi kiểu mất thông tin luôn tường minh |
| D-G11 | Phép ma trận trong ISA | (a) bộ nhỏ: tầng khối (`TileLoad`, `TileMma`, `TileStore`, ...) và tầng mảng (`ArrMatMul`, `ArrReduce`, `ArrTranspose`, `ArrBroadcast`) trong profile `minor = 2`; (b) cả thư viện BLAS trong ISA; (c) không thêm, để thư viện viết vòng lặp | (a): đủ để dùng đơn vị ma trận và TPU; phần còn lại là thư viện |
| D-G12 | Cỡ khối được phép | như `gpu-matrix.md` mục 11.1; cho phép mọi cỡ | như 11.1: verifier và Tier 0 đơn giản, backend tự chia hoặc ghép |
