# GPU trong Rux: phần đã làm

Trạng thái: BUILT trên nhánh `claude/gpu-wgsl` (2026-12-28), chưa merge. Kế hoạch đầy đủ: `gpu.md`.

Làm được: cú pháp `gpu kernel`, luật kernel (bản 1, chỉ "map"), phép tổng `gpu_sum`, bộ nhớ workgroup và `gpu_barrier()` (G4), bộ giả lập trên CPU, sinh WGSL, và host wgpu-native qua một thư viện C cầu nối (`--gpu=wgpu`). Đã chạy trên Linux x64 với Vulkan phần mềm (lavapipe), chưa chạy trên GPU thật.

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
| `gpu_sum(g, out, xs)` | `SysResult`, `Ok` là số phần tử đã cộng; tổng của array `on gpu` `xs` ghi vào `out[0]` (array CPU); `-9` sai handle |
| `gpu_close(g)` | `i64` |

## Phép tổng

`gpu_sum` cộng theo một cây cố định: mỗi khối 64 phần tử cộng lần lượt từ 0, rồi các tổng đó lại cộng theo khối 64, đến khi còn một số. Trên adapter mỗi tầng là một lần dispatch (shader viết sẵn trong `rux_gpu.c`, không cần `on workgroup` hay `gpu_barrier`); bộ giả lập cộng đúng thứ tự đó bằng `f32`. Array rỗng cho 0. Tích vô hướng: một kernel nhân từng phần tử rồi `gpu_sum`.

Về D-G3: đây là cây (cách b trong `gpu.md`), thứ tự ghi cố định. WGSL cho phép driver sắp xếp lại phép cộng, nên chỉ trên lavapipe là đã đo thấy khớp từng bit với bộ giả lập; GPU khác có thể lệch vài ULP. Kết quả không trùng `ReduceSum` `f64` của CPU. Chưa làm: min, max.

Build: `rux/build/rulc --wgsl=prog.wgsl prog.rux prog`. `prog` chạy trên bộ giả lập; `prog.wgsl` chỉ được ghi khi chương trình đã chứng minh xong. Chạy trên GPU: xem "Host".

## Luật của kernel

Kiểm lúc compile (`rux/rx/wgsl.rux`), theo danh sách cho phép: cái gì không có ở đây thì bị từ chối.

- Câu lệnh: `let`, `var`, `if`/`else`, `while`, `break`, `return`, gán. Không gọi hàm (chỉ `gpu_id`, `gpu_local_id`, `len`, `f32`, `f64` bên trong `f32`, và `gpu_barrier()` theo luật ở dưới).
- Chỉ chạm array `on gpu`. Code CPU không đọc ghi được array `on gpu` (chỉ `len`, `grow`, và chép; `new` và `free` bị từ chối vì không xoá được buffer trên adapter).
- Chỉ số trong khoảng được chứng minh như mọi code Rux. Vì vậy phải so với `len(..)`, `i < n` là chưa đủ.
- Không đua: array mà kernel ghi thì mọi lần đọc ghi phải ở `gpu_id()`, hoặc `K * gpu_id() + C` với `0 <= C < K`, một `K` cho mỗi array.
- `i64` phải chứng minh được nằm trong 32 bit (WGSL không có `i64`).
- Vòng lặp: `var j = 0` rồi ngay `while j < N @bound(B)`, một `j += S` trực tiếp trong thân; số vòng tính được lúc compile không quá `B`.
- Tối đa 3 tham số (`i64`, `f32`) và 8 array `on gpu` mỗi kernel.

## Host

```
sh rux/gpu/host/build.sh WGPU_DIR                       # ra rux/build/gpu/librux_gpu.so
rux/build/rulc --gpu=wgpu prog.rux prog
LD_LIBRARY_PATH=rux/build/gpu RUX_GPU_INFO=1 ./prog     # RUX_GPU_INFO: in tên adapter
```

`WGPU_DIR` là bản phát hành wgpu-native đã giải nén, hoặc thư mục `resources` của gói Python `wgpu`. Chỉ nhận chương trình đã chứng minh xong.

FFI của Rux chỉ truyền `i64`, `f64` và buffer đơn giản, nên cầu nối (`rux/gpu/host/rux_gpu.c`) chỉ nhận và trả số. Compiler nhúng WGSL vào chương trình; `gpu_open` gửi nó sang từng byte, `gpu_upload` và `gpu_download` chép từng phần tử, `gpu_run` gửi tham số và độ dài rồi chạy một lần dispatch và đợi nó xong. Dòng `// region` và `// kernel` trong WGSL cho cầu nối biết buffer và entry point.

Khác với bộ giả lập:

- `gpu_open` trả `-19` khi không có adapter, `-24` khi đang mở một thiết bị (dữ liệu của array `on gpu` thuộc về chương trình, nên mỗi lúc một thiết bị). Bộ giả lập luôn trả handle 1.
- Sau `gpu_close`, lời gọi dùng handle đó trả `-9`. Bộ giả lập vẫn nhận.
- Lỗi từ thiết bị trả `-5`, thông báo của wgpu in ra stderr.

Chép từng phần tử qua FFI đơn giản nhưng chậm với mảng lớn; chưa đo trên GPU thật.

## Bộ nhớ workgroup và `gpu_barrier()`

```
gpu kernel fn blur(w: f32) {
  region t: f32 on workgroup max 256          # một bản cho mỗi nhóm 256 lần chạy, bắt đầu bằng 0
  let i = gpu_local_id()                      # 0..255
  if gpu_id() < len(xs) { t[i] = xs[gpu_id()] }
  gpu_barrier()                               # cả nhóm tới đây rồi mới đi tiếp
  let i = gpu_local_id()                      # let, var kết thúc ở rào
  var s = t[i]
  if 0 < i { s += t[i - 1] * w }
  if i + 1 < len(t) { s += t[i + 1] * w }
  if gpu_id() < len(out) { out[gpu_id()] = s }
}
```

Kernel dùng `gpu_barrier()`, `gpu_local_id()` hoặc array `on workgroup` chạy theo nhóm đủ 256: `gpu_run` trả `-22` nếu `count` không chia hết cho 256. Luật, kiểm lúc compile (theo `gpu-proof.md` mục 4, bản 2):

- Array `on workgroup` khai báo ở mức ngoài cùng của thân kernel, `max N` hoặc `len N`, tổng mỗi kernel tối đa 4096 phần tử (16 KiB).
- `gpu_barrier()` chỉ ở mức ngoài cùng, hoặc trong vòng lặp `var j = 0` / `while j < N` (0 và N là số viết sẵn) ở mức đó. Không ở trong `if`. Kernel loại này không có `return`, và `break` không rời được vòng lặp có rào.
- Giữa hai rào, array workgroup nào được ghi thì mọi lần đọc ghi nó phải ở `gpu_local_id()` hoặc `K * gpu_local_id() + C` với `0 <= C < K` (C viết sẵn, một K). Cuối thân vòng lặp nối với đầu vòng sau và với đoạn sau vòng lặp.
- `let`, `var` không sống qua rào; giá trị cần giữ để trong array workgroup.
- Array `on gpu` vẫn theo luật bản 1 trên cả lần dispatch. Vì vậy chưa ghi được "một ô cho mỗi nhóm" (ví dụ tổng theo nhóm).

WGSL: `var<workgroup>` và `workgroupBarrier()`, mỗi đoạn giữa hai rào là một khối `{}`. Bộ giả lập chạy lần lượt từng nhóm; mỗi đoạn là một vòng lặp qua 256 lần chạy.

Đã đo trên lavapipe: `tests/gpu/workgroup.rux` (sắp xếp từng khối 256 bằng rào trong vòng lặp, stencil, tile bước 2) cho 3072 giá trị khớp giữa bộ giả lập, WGSL và host. naga của wgpu nhận WGSL; chưa thử với trình kiểm của trình duyệt (Tint), vốn kiểm luồng đồng nhất chặt hơn.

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

`sh rux/check_gpu.sh` (sau `rux/bootstrap.sh`): các kernel phải bị từ chối, các chương trình chạy trên bộ giả lập, và WGSL của chúng chạy trên một adapter rồi so với bộ giả lập (`rux/gpu/wgsl_check.py`, cần gói Python `wgpu`), và chính các chương trình đó build với `--gpu=wgpu` cho cùng mã thoát và kết quả như bộ giả lập (`--need-host` bắt buộc phần này). Không có GPU thì dùng lavapipe (`mesa-vulkan-drivers`). Đã đo ngày 2026-12-28 trên lavapipe: WGSL của 3 chương trình, 2412 giá trị, khớp cả; 8 chương trình chạy qua host cho kết quả như bộ giả lập. `tests/gpu/sum.rux` cộng 0 đến 1.000.000 phần tử quanh các mốc khối. Chưa chạy trên GPU thật, nơi phép `f32` có thể lệch vài ULP, và NaN, vô cực, số rất nhỏ có thể khác.

## Việc còn lại

1. Host: thử trên GPU thật, Windows, macOS và aarch64 (chưa thử); chép cả khối thay vì từng phần tử.
2. G0: layout `struct` chung cho CPU và WGSL. Hiện chỉ có khối tham số gồm các số 4 byte.
3. Rút gọn min, max; phép ghi một ô cho mỗi nhóm; `C` là biến đếm trong chỉ số workgroup.
4. Sau khi N7 và N5 vào `develop`: đổi sang `arena`, lane `f32` thật, `try`.
5. G6 trở đi: lớp giữa và các backend SPIR-V, PTX, MSL, StableHLO, AMDGCN.
