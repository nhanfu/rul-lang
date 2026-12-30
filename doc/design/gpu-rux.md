# GPU trong Rux: phần đã làm

Trạng thái: BUILT trên nhánh `claude/gpu-wgsl` (2026-12-28), chưa merge. Kế hoạch đầy đủ: `gpu.md`.

Làm được: cú pháp `gpu kernel`, luật kernel (bản 1, chỉ "map"), phép tổng `gpu_sum`, bộ nhớ workgroup và `gpu_barrier()` (G4), struct chung cho CPU và GPU (`gpu struct`, G0), bộ giả lập trên CPU, sinh WGSL, host wgpu-native qua một thư viện C cầu nối (`--gpu=wgpu`), và sinh SPIR-V chạy thẳng trên Vulkan (`--gpu=vulkan`). Đã chạy trên Linux x64 với Vulkan phần mềm (lavapipe), chưa chạy trên GPU thật.

## Cách viết

```
arena xs: f32 on gpu slot 0 min 0 max 1048576
arena ys: f32 on gpu readonly slot 1 min 0 max 1048576
arena host: f32 slot 2 min 0 max 1048576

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
| `gpu_min(g, out, xs)`, `gpu_max(g, out, xs)` | như `gpu_sum`, ghi giá trị nhỏ nhất, lớn nhất vào `out[0]`; `-22` khi `xs` rỗng |
| `gpu_close(g)` | `i64` |

Chương trình dùng GPU khai báo quyền `GPU_DISPATCH` (`cap GPU_DISPATCH | STDIO`) hoặc `cap auto`, cả khi chạy trên bộ giả lập; `cap auto` tự thêm bit này.

## Phép tổng

`gpu_sum` cộng theo một cây cố định: mỗi khối 64 phần tử cộng lần lượt từ 0, rồi các tổng đó lại cộng theo khối 64, đến khi còn một số. Trên adapter mỗi tầng là một lần dispatch (shader viết sẵn trong `rux_gpu.c`, không cần `on workgroup` hay `gpu_barrier`); bộ giả lập cộng đúng thứ tự đó bằng `f32`. Array rỗng cho 0. Tích vô hướng: một kernel nhân từng phần tử rồi `gpu_sum`.

Về D-G3: đây là cây (cách b trong `gpu.md`), thứ tự ghi cố định. WGSL cho phép driver sắp xếp lại phép cộng, nên chỉ trên lavapipe là đã đo thấy khớp từng bit với bộ giả lập; GPU khác có thể lệch, và trên đường WGSL driver có thể gộp phép nhân và cộng thành FMA (không có `NoContraction`); xem "Chạy trên GPU thật". Kết quả không trùng `ReduceSum` `f64` của CPU.

`gpu_min` và `gpu_max` dùng cùng cây, giữ giá trị gặp trước khi hai giá trị bằng nhau. Với số hữu hạn kết quả giống nhau từng bit trên mọi máy; với NaN thì WGSL không bảo đảm gì, nên kết quả không xác định.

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

## SPIR-V (`--gpu=vulkan`)

```
sh rux/gpu/host/build_vk.sh                                  # ra rux/build/gpu-vk/librux_gpu.so (cần libvulkan-dev)
rux/build/rulc --gpu=vulkan prog.rux prog
LD_LIBRARY_PATH=rux/build/gpu-vk RUX_GPU_INFO=1 ./prog
rux/build/rulc --spirv=prog.spv prog.rux prog                # chỉ ghi module, để xem hay chạy spirv-val
```

`rux/rx/spirv.rux` viết module SPIR-V 1.3 (Vulkan 1.1, chỉ capability `Shader`). Nó không kiểm lại gì: `rux/rx/wgsl.rux` kiểm kernel rồi gọi nó ở từng câu lệnh, nên một lần đi qua thân kernel viết cả WGSL và SPIR-V. Entry point (`k_TÊN`), binding (set 0: array theo slot; set 1: tham số theo số kernel) và layout của block giống WGSL, kể cả `gpu struct` (offset lấy từ `rux/rx/gstruct.rux`). Hằng `f32` là bit, `rux/rx/spvf.rux` đổi từ chữ thập phân, làm tròn một lần như WGSL đọc `0.1f`.

Cầu nối là `rux/gpu/host/rux_gpu_vk.c`, cùng các hàm với `rux_gpu.c` và thêm `rux_gpu_spv`. Module đi thẳng tới driver, không qua wgpu: bản wgpu-native đang dùng (29) không mở đường nạp SPIR-V nguyên bản qua API C (`PASSTHROUGH_SHADERS`), nên đường Vulkan trực tiếp cần host riêng. Phép tổng, min, max của host này là `reduce.spvasm` (`reduce_spv.sh` sinh `reduce_spv.h`), cùng thứ tự cộng với bản WGSL.

Khác với WGSL:

- Phép `+ - *` của `f32` mang `NoContraction`: `a * b + c` không bị gộp thành FMA, làm tròn như CPU.
- Không có lớp kiểm biên của naga. Chỉ số đã được chứng minh trước; host vẫn bật `robustBufferAccess`. Vì vậy `--gpu=vulkan` và `--spirv`, như `--gpu=wgpu`, chỉ nhận chương trình đã chứng minh xong.
- Cần thiết bị Vulkan 1.1 cho phép 256 lần chạy trong một workgroup (GPU để bàn đều có; chuẩn chỉ bảo đảm 128). Không có thì `gpu_open` trả `-19`.

Chưa làm: `f64`, `i64`, phép nhóm con, khối ma trận và `bf16` (cột "Mở thêm so với WGSL" của `gpu-backends.md`). Chúng cần thêm cú pháp trong Rux trước. Lớp giữa (G6) cũng chưa tách: SPIR-V dùng chung bộ kiểm của WGSL.

## Bộ nhớ workgroup và `gpu_barrier()`

```
gpu kernel fn blur(w: f32) {
  arena t: f32 on workgroup max 256          # một bản cho mỗi nhóm 256 lần chạy, bắt đầu bằng 0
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

## Struct

```
gpu struct Vec2 { x: f32, y: f32 }
gpu struct Particle { pos: Vec2, vel: [f32; 2], kind: i32 }
gpu struct Config { dt: f32, gravity: [f32; 2] }

arena ps: Particle on gpu slot 0 len 1000
arena cfg: Config on gpu uniform slot 1 len 1
arena host: Particle slot 2 len 1000

# trong kernel và code CPU
ps[i].pos.x += ps[i].vel[0] * cfg[0].dt
ps[i].kind = ps[i].kind % 7 + 1

# chép
gpu_upload(g, ps, host)
gpu_download(g, host, ps)
```

`struct` của Rux chưa có field `f32`, nên đây là một khai báo riêng, `gpu struct`. Field: `f32`, `i32`, `[f32; N]`, `[i32; N]` (N từ 1 đến 64), hoặc một `gpu struct` khai báo trước; tối đa 256 từ 4 byte, 16 struct, 128 field. Array struct có `len N` và `slot` 0 đến 63, `on gpu`, `on gpu readonly`, `on gpu uniform` (chỉ đọc, tối đa 65536 byte) hoặc trên CPU. Chỉ dùng được dạng `NAME[i].field`, `len(NAME)`, và trong `gpu_upload`/`gpu_download` giữa hai array cùng struct (không `gpu_sum`, không `grow`, không truyền cả array vào hàm).

Layout tính bằng từ 4 byte (`rux/rx/gstruct.rux`):

- `storage`: field nối liền nhau.
- `uniform`: field đầu, array và struct lồng bắt đầu ở bội của 16 byte; mỗi phần tử array chiếm 16 byte (`vec4` trong WGSL); cỡ struct làm tròn lên 16 byte.

Hai layout khác nhau được, nên `gpu_upload` và `gpu_download` chép từng giá trị theo field. CPU giữ array struct thành các từ: `f32` trong một arena, `i32` trong một arena `i64` (tốn thêm một slot). Ghi một `i64` không vừa 32 bit vào field `i32` trên CPU được phép, nhưng `gpu_upload` trả `-34` và không chép gì; `-12` khi đích ngắn hơn nguồn.

Kiểm chứng: chỉ số phần tử chứng minh trên vị trí từ, nên `ps[len]` bị từ chối; chỉ số field array viết bằng số được gộp vào vị trí, chỉ số là biến phải chứng minh `< N`. Field `i32` trong kernel phải chứng minh vừa 32 bit, và không nhận `+=` (viết `x = x + 1`). Bộ chứng minh chỉ giữ được vài chục kết quả lời gọi trong một hàm, nên một hàm có rất nhiều chỉ số field array bằng biến có thể bị từ chối dù đúng.

`rux/gpu/layout_check.py` kiểm mọi offset với trình biên dịch shader của wgpu (naga): `--wgsl` ghi `// size` và `// leaf` cho từng struct, script đọc và ghi qua chính struct đó rồi so vị trí từ. Đã đo: `tests/gpu/struct.rux` và `layout.rux` khớp giữa bộ giả lập, host (lavapipe) và một bản tính bằng Python. Chưa thử Tint và GPU thật.

## Bộ giả lập: thứ tự chạy và lỗi thiết bị

- `rulc --gpu-order=reverse|interleave prog.rux prog`: bộ giả lập chạy các lần chạy (và các nhóm) theo thứ tự ngược hoặc xen kẽ (bước 7919, trong nhóm bước 97). Kernel đã chứng minh phải cho cùng kết quả; `check_gpu.sh` chạy mọi chương trình test ở cả ba thứ tự và so từng byte. Đây là lưới bắt lỗi chia sẻ mà chứng minh bỏ sót (`gpu-proof.md` mục 7).
- `--gpu-fail=noadapter`: `gpu_open` trả `-19`. `--gpu-fail=lost@N`: thao tác GPU thứ N (đếm `upload`, `download`, `run`, `sum`, `min`, `max`) và mọi thao tác sau trả `-5`. `--gpu-fail=oom@N`: riêng thao tác thứ N trả `-12`. Thao tác lỗi không ghi gì. Dùng để test nhánh `Err`; không dùng được với `--gpu=wgpu`.

## Kiểu số hẹp

`stdlib/gpu/narrow.rux` (`use gpu.narrow`) là bản tham chiếu phần mềm của `gpu-types.md` mục 10: `narrow::bf16`, `f16`, `fp8e4m3_sat`, `fp8e5m2` đổi một `f64` (truyền `f32` bằng `f64(x)`, không mất gì) thành bit, làm tròn một lần về gần nhất, hoà về chẵn; `*_value` đổi ngược, chính xác; `i8_sat`, `u8_sat`, `i4_sat`, `u4_sat` làm tròn về 0 như `i64_sat` rồi kẹp, NaN thành 0; `i4_pack`, `i4_lo`, `i4_hi` để lưu hai số 4 bit trong một byte. Chỉ dùng trong code CPU: kernel không gọi hàm, và WGSL không có các kiểu này. Chưa có: kiểu `bf16` trong ngôn ngữ (chờ lane của N7), `tf32`, `mma`.

`tests/gpu/narrow.rux` đổi mọi mã hữu hạn của bốn định dạng, điểm giữa hai giá trị kề nhau và ngay trên, ngay dưới điểm giữa; `rux/gpu/narrow_check.py` tính lại theo cách khác (giá trị gần nhất trong danh sách đã sắp) và so: 290.560 phép đổi khớp.

## Chạy trên GPU thật

`rux/gpu/real_gpu.py` chạy các phép kiểm GPU trên máy có GPU và ghi `real-gpu-report.txt` (tên adapter, driver, hệ điều hành, commit, từng phép đạt hay lỗi). Script không cài gì. Nó từ chối adapter phần mềm, trừ khi có `--allow-software`.

Cần gói Python `wgpu` trong một môi trường ảo:

```
python3 -m venv ~/rux-gpu && ~/rux-gpu/bin/pip install wgpu
```

Linux x86-64 mà Vulkan thấy GPU (cần thêm `bash`, `cc`):

```
~/rux-gpu/bin/python rux/gpu/real_gpu.py
```

Script build lại toolchain, chạy `rux/check_gpu.sh --need-wgsl --need-host --need-vulkan` và in adapter mà cầu nối C dùng. `--need-vulkan` làm kết quả FAIL nếu thiếu `spirv-val` (gói `spirv-tools`) hoặc thiếu header Vulkan, nên PASS luôn nghĩa là SPIR-V cũng đã được kiểm. `--bench` đo cả hai host.

Kết quả đã đo: ngày 2026-12-30 trên Intel Iris Xe (Mesa, Vulkan), gate chạy hết các phần wgpu và Vulkan với `fail=0`. Đường WGSL không có `NoContraction`: driver có thể gộp `a*b + c` thành FMA và cho kết quả khác simulator; trong vòng lặp hỗn loạn sai lệch 1 ULP có thể lớn thành hàng nghìn ULP. Vì vậy `tests/gpu/loop_escape.rux` dùng `z*0.5 + c` (không hỗn loạn), và chưa có test nào bảo vệ việc contraction trên đường WGSL.

Đo tốc độ (gate chung 2 của `gpu-backends.md`):

```
~/rux-gpu/bin/python rux/gpu/real_gpu.py --bench
```

`rux/gpu/bench.rux` làm cùng một việc bằng vòng lặp CPU và bằng kernel: `y = 2x + y`, 64 phép cho mỗi phần tử, và tổng, với 1.000 đến 1.000.000 phần tử, đo riêng upload, chạy, download (tốt nhất trong 3 lần), rồi nói từ cỡ nào GPU thắng. Vòng lặp CPU là mã x64 của Rux (một luồng, không SIMD, chưa cấp thanh ghi), nên so với C thì phía CPU chậm hơn nhiều. Trên lavapipe (GPU giả bằng CPU) không nói lên gì về GPU thật.

Windows hoặc macOS: compiler Rux chỉ ra chương trình Linux x86-64, nên tạo gói trên Linux hoặc WSL rồi chạy gói trên máy có GPU:

```
# trong WSL
python3 rux/gpu/real_gpu.py --bundle /mnt/c/Temp/rux-gpu-bundle

# trong Windows
py -m venv %USERPROFILE%\rux-gpu
%USERPROFILE%\rux-gpu\Scripts\pip install wgpu
cd C:\Temp\rux-gpu-bundle
%USERPROFILE%\rux-gpu\Scripts\python real_gpu.py --check .
```

`--check` chỉ kiểm WGSL so với kết quả bộ giả lập và offset của `gpu struct`; không kiểm cầu nối C và `gpu_sum`.

## Khác với kế hoạch, và lý do

| Kế hoạch | Hiện tại | Lý do |
|---|---|---|
| lane `f32` thật (N7 V1) | phần tử `arena` kiểu `f32` nằm trong ô `f64` 8 byte, làm tròn trước mỗi lần ghi | V1 chưa làm; giá trị giống hệt `f32`, chỉ tốn bộ nhớ hơn; không cho `input`/`output` và `col`/`store_col` |
| một khai báo `struct` của Rux (G0) | khai báo riêng `gpu struct` | `struct` của Rux chưa có field `f32`; đổi ngầm `f64` sang `f32` thì mất số |
| `try` (N5 Q9a) | `switch` trên `SysResult` | `try` chưa làm |
| handle `linear struct` | handle `i64` | `SysResult` chỉ mang `i64` |
| `1048576` lần chạy tối đa tuỳ ý | tối đa 16.776.960 | 65535 workgroup của 256 |

Quyết định D-G1, D-G2, D-G7 lấy theo đề xuất trong `gpu.md`: `on gpu` ở khai báo, chép tường minh, tên từ khoá như cũ.

Zig oracle (`rux/oracle/zig`) nhận `arena` kiểu `f32` nhưng chưa biết cú pháp GPU.

## Test

`sh rux/check_gpu.sh` (sau `rux/bootstrap.sh`): các kernel phải bị từ chối, các chương trình chạy trên bộ giả lập, và WGSL của chúng chạy trên một adapter rồi so với bộ giả lập (`rux/gpu/wgsl_check.py`, cần gói Python `wgpu`), ở ba thứ tự chạy, offset của `gpu struct` so với naga (`rux/gpu/layout_check.py`), và chính các chương trình đó build với `--gpu=wgpu` cho cùng mã thoát và kết quả như bộ giả lập (`--need-host` bắt buộc phần này), và phần SPIR-V: module qua `spirv-val`, chương trình build với `--gpu=vulkan` cho cùng kết quả (`--need-vulkan` bắt buộc phần này). Ngày 2026-12-28 trên lavapipe: 11 module qua `spirv-val`, 14 chương trình chạy trên `--gpu=vulkan` như bộ giả lập; chạy thêm với lớp kiểm `VK_LAYER_KHRONOS_validation` (có kiểm đồng bộ) không báo lỗi nào. Không có GPU thì dùng lavapipe (`mesa-vulkan-drivers`). Đã đo ngày 2026-12-28 trên lavapipe: WGSL của 3 chương trình, 2412 giá trị, khớp cả; 8 chương trình chạy qua host cho kết quả như bộ giả lập. `tests/gpu/sum.rux` cộng 0 đến 1.000.000 phần tử quanh các mốc khối. Đã chạy trên GPU thật (Intel Iris Xe, xem "Chạy trên GPU thật"); NaN, vô cực và số rất nhỏ chưa được kiểm trên GPU thật. Trên đường WGSL, kết quả `f32` không bảo đảm khớp từng bit với simulator (xem mục đó).

## Việc còn lại

1. Host: đã chạy `rux/gpu/real_gpu.py` trên Intel Iris Xe; còn lại host C trên Windows, macOS và aarch64 (chưa có); chép cả khối thay vì từng phần tử. Cần một test bảo vệ việc contraction trên đường WGSL, và cách chặn FMA trong WGSL nếu có.
2. Struct: field `u32`, `vec`/`mat`, array struct lồng trong struct; gộp `gpu struct` vào `struct` khi Rux có field `f32`.
3. Phép ghi một ô cho mỗi nhóm; `C` là biến đếm trong chỉ số workgroup.
4. Sau khi N7 và N5 vào `develop`: đổi sang `arena`, lane `f32` thật, `try`.
5. G6 trở đi: lớp giữa, rồi các backend PTX, MSL, StableHLO, AMDGCN; phần riêng của SPIR-V (`f64`, `i64`, nhóm con, ma trận, `bf16`).
