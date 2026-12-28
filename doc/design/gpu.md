# Kế hoạch: tính toán trên GPU cho Rux

Trạng thái: PLANNED (2026-12-28). Mục N8 của `doc/design/master-plan.md`; master plan chỉ trỏ tới tài liệu này. Chưa làm gì. Viết trên `develop` tại `2b9af35`, dùng tên `arena` của N7 (`arena-arrow-lanes.md`).

Nguồn: `learn-from-blood.md` mục G (G0 đến G3), thẻ ISA (`doc/rul_isa_card_v1.md`: gợi ý lịch `pol=gpu` (`GpuDispatch`) và bit `CAP_GPU_DISPATCH` đã để dành, chưa backend nào dùng).

Câu hỏi của chủ dự án (2026-12-28): có cần thêm từ khoá ở lệnh cấp phát bộ nhớ để biết cấp phát ở GPU hay CPU không?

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
- **Sau này, chỉ khi cần tốc độ cao nhất:** PTX (CUDA) cho NVIDIA, hoặc SPIR-V trực tiếp cho Vulkan. Mỗi cái một backend riêng, cùng ngữ nghĩa với WGSL.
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

## 9. Quyết định cho chủ dự án

| Nr | Câu hỏi | Lựa chọn | Đề xuất |
|---|---|---|---|
| D-G1 | Ghi chỗ của bộ nhớ | (a) `on gpu` ở khai báo `arena`; (b) kiểu `Gpu<T>`; (c) runtime tự chuyển | (a) |
| D-G2 | Chép giữa CPU và GPU | tường minh (`gpu_upload`, `gpu_download`); ngầm | tường minh; GPU bộ nhớ chung thì lời gọi không chép gì |
| D-G3 | Phép tổng trên GPU | (a) cùng thứ tự cây với CPU, tất định; (b) cây theo workgroup, trong sai số | (b) mặc định, (a) khi người dùng đòi tất định (một cờ của kernel) |
| D-G4 | Host đầu tiên | wgpu-native trên Linux; WebGPU trên web | wgpu-native trên Linux (đo được, chạy trong gate); web ngay sau cho trang N1 |
| D-G5 | Máy có GPU nào để chạy gate thật | | cho biết GPU trên máy Linux (hãng, model); không có thì gate dùng bộ giả lập và Vulkan phần mềm |
| D-G6 | CUDA (PTX) | làm ngay; chỉ khi số đo cần | chỉ khi số đo cho thấy WGSL qua wgpu chậm rõ trên NVIDIA |
| D-G7 | Tên từ khoá | `on gpu`, `on workgroup`, `gpu kernel fn`; khác | như vậy; ngắn và đọc được |
