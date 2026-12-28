# GPU trong Rux: phần đã làm

Trạng thái: BUILT trên nhánh `claude/gpu-wgsl` (2026-12-28), chưa merge. Kế hoạch đầy đủ: `gpu.md`.

Làm được: cú pháp `gpu kernel`, luật kernel (bản 1, chỉ "map"), bộ giả lập trên CPU, sinh WGSL. Chưa làm: host wgpu-native qua FFI, nên chương trình Rux chưa tự chạy được trên GPU.

## Cách viết

```
region xs: f32 on gpu slot 0 min 0 max 1048576
region ys: f32 on gpu readonly slot 1 min 0 max 1048576
region host: f32 slot 2 min 0 max 1048576

gpu kernel fn scale(n: i64) {
  let i = gpu_id()
  if i < n && i < len(xs) && i < len(ys) {
    xs[i] = ys[i] * f32(2.0) + f32(1.0)
  }
}
```

Trong code CPU:

| Lời gọi | Trả về |
|---|---|
| `gpu_open()` | `SysResult`, `Ok` là handle |
| `gpu_upload(g, ys, host)`, `gpu_download(g, host, xs)` | `SysResult`, `Ok` là số phần tử đã chép; `-9` sai handle, `-12` nguồn dài hơn `max` của đích |
| `gpu_run(g, scale, count, args..)` | `SysResult`, `Ok` là `count`; `-9` sai handle, `-22` `count` ngoài `0..16776960` hoặc tham số `i64` ngoài `i32` |
| `gpu_close(g)` | `i64` |

Build: `rux/build/rulc --wgsl=prog.wgsl prog.rux prog`. `prog` chạy trên bộ giả lập; `prog.wgsl` chỉ được ghi khi chương trình đã chứng minh xong.

## Luật của kernel

Kiểm lúc compile (`rux/rx/wgsl.rux`), theo danh sách cho phép: cái gì không có ở đây thì bị từ chối.

- Câu lệnh: `let`, `var`, `if`/`else`, `while`, `break`, `return`, gán. Không gọi hàm (chỉ `gpu_id`, `len`, `f32`, `f64` bên trong `f32`).
- Chỉ chạm array `on gpu`. Code CPU không đọc ghi được array `on gpu` (chỉ `len`, `grow`, `new`, `free`, và chép).
- Chỉ số trong khoảng được chứng minh như mọi code Rux. Vì vậy phải so với `len(..)`, `i < n` là chưa đủ.
- Không đua: array mà kernel ghi thì mọi lần đọc ghi phải ở `gpu_id()`, hoặc `K * gpu_id() + C` với `0 <= C < K`, một `K` cho mỗi array.
- `i64` phải chứng minh được nằm trong 32 bit (WGSL không có `i64`).
- Vòng lặp: `var j = 0` rồi ngay `while j < N @bound(B)`, một `j += S` trực tiếp trong thân; số vòng tính được lúc compile không quá `B`.
- Tối đa 3 tham số (`i64`, `f32`) và 8 array mỗi kernel.

## Khác với kế hoạch, và lý do

| Kế hoạch | Hiện tại | Lý do |
|---|---|---|
| `arena` | `region` | đổi tên N7 chưa merge vào `develop` |
| lane `f32` thật (N7 V1) | phần tử `region` kiểu `f32` nằm trong ô `f64` 8 byte, làm tròn trước mỗi lần ghi | V1 chưa làm; giá trị giống hệt `f32`, chỉ tốn bộ nhớ hơn; không cho `input`/`output` và `col`/`store_col` |
| `try` (N5 Q9a) | `switch` trên `SysResult` | `try` chưa làm |
| handle `linear struct` | handle `i64` | `SysResult` chỉ mang `i64` |
| `1048576` lần chạy tối đa tuỳ ý | tối đa 16.776.960 | 65535 workgroup của 256 |

Quyết định D-G1, D-G2, D-G7 lấy theo đề xuất trong `gpu.md`: `on gpu` ở khai báo, chép tường minh, tên từ khoá như cũ.

Zig oracle (`rux/oracle/zig`) nhận `region` kiểu `f32` nhưng chưa biết cú pháp GPU.

## Test

`sh rux/check_gpu.sh` (sau `rux/bootstrap.sh`): các kernel phải bị từ chối, các chương trình chạy trên bộ giả lập, và WGSL của chúng chạy trên một adapter rồi so với bộ giả lập (`rux/gpu/wgsl_check.py`, cần gói Python `wgpu`). Không có GPU thì dùng lavapipe (`mesa-vulkan-drivers`). Đã đo ngày 2026-12-28 trên lavapipe: 3 chương trình, 2412 giá trị, khớp cả. Chưa chạy trên GPU thật, nơi phép `f32` có thể lệch vài ULP, và NaN, vô cực, số rất nhỏ có thể khác.

## Việc còn lại

1. Host wgpu-native (G2): API `webgpu.h` cần struct chứa con trỏ và callback, FFI của Rux chưa dựng được. Cần một thư viện C nhỏ làm cầu nối, hoặc mở rộng FFI.
2. G0: layout `struct` chung cho CPU và WGSL. Hiện chỉ có khối tham số gồm các số 4 byte.
3. Rút gọn (tổng, min, max), `on workgroup` và `gpu_barrier` (G4), cờ tất định của D-G3.
4. Sau khi N7 và N5 vào `develop`: đổi sang `arena`, lane `f32` thật, `try`.
5. G6 trở đi: lớp giữa và các backend SPIR-V, PTX, MSL, StableHLO, AMDGCN.
