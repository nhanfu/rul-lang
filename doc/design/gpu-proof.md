# GPU: chạy đồng thời, chứng minh, sai số, bộ giả lập

Một phần của kế hoạch GPU (N8), tách từ `gpu.md` ngày 2026-12-28, không đổi nội dung. Số mục giữ như trước khi tách: 0 và 12 ở `gpu.md`; 1 đến 3 ở `gpu-memory.md`; 4, 6, 7 ở `gpu-proof.md`; 5, 8, 9 ở `gpu-backends.md`; 10 ở `gpu-types.md`; 11 ở `gpu-matrix.md`. Chỉ mục và sơ đồ: `gpu.md`.

## 4. Rào và chạy đồng thời: chứng minh thế nào

Trên GPU hàng nghìn lần chạy cùng ghi một arena `storage`. Đây là chia sẻ bộ nhớ, điều D4 (`rux-io.md`) cấm giữa các task. Đề xuất giữ tinh thần của D4 bằng chứng minh: **không có hai lần chạy cùng ghi, hoặc một ghi một đọc, cùng một phần tử giữa hai rào**.

- **Bản 1 (G2): chỉ kernel kiểu "map".** Lần chạy `i` chỉ ghi phần tử `i` (hoặc `k*i + c` với `0 <= c < k`) của mỗi arena nó ghi; đọc thì tự do trên arena `readonly` hoặc arena nó không ghi. Bộ sinh nghĩa vụ kiểm chỉ số ghi có đúng dạng đó; cùng cơ chế đã chứng minh chỉ số trong khoảng hôm nay. Tổng, min, max: hàm thư viện viết sẵn (rút gọn theo cây, mục 6), không để người dùng tự viết với nguyên tử.
- **Bản 2 (G4): `on workgroup` và `gpu_barrier()`.** Luật: (1) `gpu_barrier()` chỉ được ở luồng điều khiển đồng nhất (mọi lần chạy trong nhóm cùng tới đó; WGSL cũng tự kiểm điều này); (2) giữa hai rào, các chỉ số ghi của các lần chạy khác nhau trong nhóm không trùng nhau, và không lần chạy nào đọc ô mà lần chạy khác ghi trong cùng đoạn. Kiểm bằng dạng chỉ số tuyến tính theo `local_id` như bản 1; dạng phức tạp hơn bị từ chối.
- **Không có nguyên tử (atomic)** trong bản 1 và 2: cùng quyết định như D-L6 của N6 (chỉ thiết kế khi một việc thật cần).
- **Kết thúc:** mọi vòng lặp có `@bound`, nên kernel chắc chắn dừng. Hệ điều hành có thể giết kernel chạy quá lâu (watchdog của driver); `cost` của kernel (đã có cho vòng lặp cố định) cho ước lượng số bước để chia việc thành nhiều lần chạy.
- **Ngoài mảng:** WGSL tự kẹp chỉ số ngoài mảng (không crash nhưng ra kết quả sai); Rux đã chứng minh chỉ số trong khoảng nên điều đó không xảy ra.
- **Lỗi từ bên ngoài:** mất thiết bị (driver reset), hết bộ nhớ GPU, không có adapter: `gpu_open`, `gpu_upload`, `gpu_run`, `gpu_download` trả `SysResult` (lớp B của `crash-proof-plan.md`), dùng `try` của N5.

## 6. Kết quả số và so sánh với CPU

- WGSL không bảo đảm đúng IEEE từng bit cho mọi phép (một số phép có sai số cho phép theo ULP, số rất nhỏ có thể bị đưa về 0). Nên gate so kết quả GPU với kernel CPU **trong một sai số khai báo** (ULP), không so từng bit.
- `ReduceSum` của Rux trên CPU có thứ tự cộng cố định (cây 8 lane, giống nhau trên mọi tier). Trên GPU: (a) cài đúng thứ tự cây đó (tất định, chậm hơn), hoặc (b) cây theo workgroup, kết quả khác trong sai số. Câu hỏi D-G3.

## 7. Bộ giả lập trên CPU (test trước khi có GPU)

`Gpu.Sim`: chạy `gpu kernel fn` trên CPU bằng Tier 0, mỗi lần chạy một lượt, theo một thứ tự chọn được. Chạy nhiều thứ tự (theo cách của bộ lập lịch tất định X4 trong `rux-test.md`) để bắt lỗi chia sẻ mà chứng minh bỏ sót. Có chèn lỗi: mất thiết bị, hết bộ nhớ, để test nhánh `Err`. Container CI không có GPU nên mọi test chạy được bằng bộ giả lập; một bước tuỳ chọn chạy WGSL thật trên Vulkan phần mềm (lavapipe của Mesa, cần kiểm wgpu có chạy được trên đó không).
