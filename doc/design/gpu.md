# Kế hoạch: tính toán trên GPU cho Rux

Trạng thái: IN PROGRESS (2026-12-28). Mục N8 của `doc/design/master-plan.md`; master plan chỉ trỏ tới tài liệu này. Phần đầu (cú pháp, bộ giả lập, sinh WGSL, host wgpu-native qua cầu nối C, `gpu_sum`, bộ nhớ workgroup và `gpu_barrier`, struct chung `gpu struct`, SPIR-V chạy trực tiếp trên Vulkan) đã làm trên nhánh `claude/gpu-wgsl`: xem `gpu-rux.md`. Viết trên `develop` tại `2b9af35`, dùng tên `arena` của N7 (`arena-arrow-lanes.md`).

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

![Chú thích](../assets/plan/legend-vi.svg)

- vàng: một agent, làm tuần tự (thường vì đi qua hàng đợi front end hay một thư mục chung);
- xanh lá: tách được cho nhiều agent làm song song (số agent ghi trong ô);
- xám: việc của chủ dự án (duyệt, thuê máy, đăng);
- đỏ: một agent, dừng mọi việc khác.

Hai biểu đồ dưới là file SVG trong `doc/assets/plan/`, vẽ bằng `tools/docs/plan_svg.py`; sửa dữ liệu ở đó rồi chạy `python3 -I tools/docs/plan_svg.py`.

## Milestone

Không ghi ngày: mỗi mốc đến sau mốc trước. Trong mỗi mốc là các việc của nó.

![Milestone G-M0 đến G-M7](../assets/plan/gpu-milestones.svg)

## Activity

Các làn dưới một thanh đen (tách) chạy cùng lúc; thanh đen kế tiếp (gộp) chờ tất cả. Màu như ở trên.

![Activity GPU](../assets/plan/gpu-activity.svg)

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
