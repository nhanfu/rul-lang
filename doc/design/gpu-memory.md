# GPU: bộ nhớ, ghi chỗ và các loại bộ nhớ

Một phần của kế hoạch GPU (N8), tách từ `gpu.md` ngày 2026-12-28, không đổi nội dung. Số mục giữ như trước khi tách: 0 và 12 ở `gpu.md`; 1 đến 3 ở `gpu-memory.md`; 4, 6, 7 ở `gpu-proof.md`; 5, 8, 9 ở `gpu-backends.md`; 10 ở `gpu-types.md`; 11 ở `gpu-matrix.md`. Chỉ mục và sơ đồ: `gpu.md`.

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
| `workgroup` | chia sẻ trong một nhóm lần chạy, nhanh, nhỏ (thường vài chục KiB) | `arena tile: f32 on workgroup max 256`, chỉ khai báo được trong `gpu kernel fn` | cần rào (barrier), `gpu-proof.md` mục 4 |
| `private` / `function` | riêng của mỗi lần chạy | biến `let`/`var` trong kernel | như hôm nay |
