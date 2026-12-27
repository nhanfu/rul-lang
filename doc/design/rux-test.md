# Thiết kế: test trong source cho Rux (kiểu Zig), và bỏ test golden file

Trạng thái: đề xuất, chưa có code. Viết ngày 2026-12-27 tại `develop` `91e6a0df`. Chủ dự án yêu cầu: có khối `test` trong source như Zig, rồi refactor và xoá hẳn cách test cũ (`rux/check_rux.sh` và các file đi kèm trong `rux/tests/rux`). Các quyết định còn mở ở mục 10, mỗi cái có đề xuất.

File đã đọc: `rux/check_rux.sh`, `doc/design/rux-guide.md`, `rux-modules.md`, `error-handling.md` và `crash-proof-plan.md` (bản trên nhánh `claude/error-recovery-plan`, `69ca2f09`), `rux/cli.rux` và `rux/cl/*` (phần lệnh), `rux/rux/lib/trace.rux`, `rux/tests/rux/zigref/gen.sh`, các script `check_*.sh` có đọc `rux/tests/rux`, và mẫu test của từng loại file đi kèm.

## 0. Tóm tắt

| Việc | Hôm nay | Đề xuất |
|---|---|---|
| test hành vi của một hàm | viết cả chương trình có `main`, trả 42 khi đúng, thêm file `.out` rỗng và `.code` | khối `test "tên" { expect_eq(f(3), 9) }` ngay trong module, chạy bằng `rul test` |
| assert sai | chương trình trả mã thoát khác, script so mã | `expect` ghi lỗi (dòng, hai giá trị) rồi kết thúc test đó như một giá trị trả về, không trap; các test khác vẫn chạy |
| test của compiler (lỗi compile, byte `.rul`, verifier, proof, link) | `.rux` cộng 1 đến 4 file đi kèm | một file `.rux` duy nhất, kỳ vọng ghi trong khối chú thích `# case` ở cuối file, theo cách `test/cases` của Zig |
| chạy | `rux/check_rux.sh` (shell) | lệnh `rul test` của driver `rul` (viết bằng Rux, `rux/cl/test.rux`) |
| build thường | | bỏ qua khối `test`: không sinh code, không nghĩa vụ chứng minh, byte đầu ra không đổi |
| file đi kèm (`.out .code .err .rul .rl ...`) | 1460 file cho 731 chương trình | không còn file nào; `check_rux.sh` bị xoá ở bước cuối |

## 1. Hiện trạng (đo ngày 2026-12-27)

`rux/tests/rux` có 731 chương trình `.rux`, 60 module trong `mods/`, và 90 chương trình Zig tham chiếu trong `zigref/` (`gen.sh` chạy chúng bằng Zig 0.14 để ghi `.out`). Mọi chương trình đều có ít nhất một file đi kèm. Đếm theo tổ hợp file đi kèm:

| Nhóm | Số chương trình | File đi kèm |
|---|---|---|
| phải bị `rux` từ chối | 323 | `.err` (21 cái có thêm `.nocheck`) |
| phải bị verifier hoặc backend từ chối | 52 | `.verr` (2 cái có `.hand`) |
| chạy, chỉ so mã thoát (`.out` rỗng) | 180 | `.out` `.code`, 163 cái gọi `sys_exit` |
| chạy, so stdout | 132 | `.out` không rỗng, 100 cái in bằng `lib.trace` và lấy `.out` từ Zig |
| chỉ so đầu ra của compiler hoặc golden khác | 44 | `.rul` `.rl`, `.hand`, `.gold`, `.conv`, `.module`, `.link` |

Đếm theo loại file: `.err` 323, `.out` 312, `.code` 264, `.proved` 167, `.rul` 139, `.rl` 135, `.verr` 52, `.nocheck` 21, `.hand` 12, `.gold` 11, `.module` 7, `.conv` 4, `.link` 3, `.absent` 3, `.runargs` 3, `.args` 2, `.in` 1, `.ast` 1. Không còn file `.skip` nào. 10 file `.out` không kết thúc bằng xuống dòng.

Ngoài `check_rux.sh`, các file sau đọc thẳng vào `rux/tests/rux`: `check_arena.sh`, `check_depth.sh`, `check_proof.sh` (`gen_desc_mutant.rux`), `check_rulc_src.sh`, `check_rux_coverage.sh` (bảng của `rux-coverage.md` trỏ tới `tests/rux/NAME.rul`), `tools/editors/tests/test_diagnostics.py`. Hướng dẫn `rux-guide.md` và D-N16 của `rux-modules.md` cũng nhắc tới cách test này.

Các thư mục test khác (`tests/proof`, `tests/attack`, `tests/asm`, `tests/x64`, `tests/conv`, ...) và `rux/golden` có script riêng. Thiết kế này nhắm `rux/tests/rux` trước; mở rộng sang chỗ khác là quyết định T8.

Hai điều thấy khi đọc test:

- Đa số test chạy đã có dạng "test kiểu Zig viết tay": một hàm `run()` kiểm tra từng bước, trả `1`, `2`, `3` ở bước sai và `42` khi đúng, rồi `main` gọi `sys_exit(run())`. Khi sai, người đọc chỉ thấy "exit code 3" và phải đếm `return` để biết bước nào.
- Mỗi chương trình chạy trong một process mới, nên mọi region bắt đầu bằng 0. Thiết kế giữ tính chất này (mục 5.3), vì nhiều test dựa vào nó.

## 2. Mục tiêu và giới hạn

1. Người viết thư viện test một hàm bằng vài dòng, ngay cạnh hàm đó, không cần `main` và không cần file kết quả.
2. Assert sai không làm sập gì: test đó báo lỗi với dòng và giá trị, các test còn lại vẫn chạy. Đúng với tinh thần của `error-handling.md` (R7'): lỗi là giá trị, không có try/catch.
3. Build thường không đổi một byte nào khi thêm khối `test`.
4. Không mất độ phủ: mọi kiểm tra mà `check_rux.sh` làm hôm nay đều có chỗ ở dạng mới, và có cổng (mục 8) chứng minh điều đó trước khi xoá.
5. Không còn file đi kèm. Kỳ vọng nằm trong chính file test.

Không làm: không thêm try/catch, `?` hay ngoại lệ; không đổi certificate, kernel, `check.py` hay Lean; không đổi cách chương trình thật bắt lỗi.

## 3. Khối `test`

### 3.1 Cú pháp

```
use zig.deque { Deque }

region xs: Deque<i64>

test "pop on an empty deque gives 0" {
  expect_eq(deque::pop_back(xs), 0)
  expect_eq(xs.len, 0)
}

test "push then pop gives the value back" @proved {
  deque::push_back(xs, 7)
  expect_eq(deque::pop_back(xs), 1)
  expect_eq(i64(xs.item[0]), 7)
}
```

- `test "TÊN" [@thuộc_tính ...] { THÂN }` ở cấp cao nhất của file, bất cứ đâu. `test` chỉ là từ khoá khi đứng đầu một khai báo cấp cao nhất và theo sau là một chuỗi. `let test = ...` trong `rux/rx/ob8.rux` vẫn hợp lệ.
- Tên là chuỗi, bắt buộc, không trùng trong một file (trùng là lỗi compile). Tên dùng để lọc (mục 5.2) và để báo lỗi.
- Thân là một khối lệnh như thân hàm, với các quy tắc thường: vòng lặp cần `@bound` hoặc `cap DIVERGE`, chỉ số phải chứng minh được, `requires` của hàm được gọi phải chứng minh được tại chỗ gọi (`crash-proof-plan.md` 4.1). Thân không có `return`: một test kết thúc ở dòng cuối của nó (đề xuất, xem T4).
- Thân thấy mọi thứ mà một hàm của file đó thấy, kể cả region riêng của module (D-N7). Đây là lý do chính để test nằm trong module, như Zig.

Thuộc tính:

| Thuộc tính | Ý nghĩa |
|---|---|
| `@proved` | test này phải được proof kernel chấp nhận, và phải đúng cả khi build không có kiểm tra chỉ số lúc chạy (thay `.proved`) |
| `@exit(N)` | test phải kết thúc process bằng mã `N`: `sys_exit(N)` trong code được test, hoặc trap `N` (70 đến 78). Dùng cho test của đường dừng chương trình và của các trap lớp A còn lại |
| `@skip` | không chạy, báo là bỏ qua. Dùng tạm khi một test chờ một việc khác |

### 3.2 Chỗ được viết

- Trong một module (`stdlib/zig/deque.rux`, `rux/rux/lib/text.rux`, ...). D-N10 được nới: module được chứa `test`.
- Trong một chương trình (có `entry fn main`). Khi chạy test, `main` không được gọi.
- Trong một file test riêng: file không có `entry fn main`, không được `use` bởi ai, chỉ có `use`, khai báo và `test`. Dạng này dùng cho test của ngôn ngữ (ví dụ các test `switch`, `loops`) và cho test cần `cap`, `data` hay region riêng. Một file như vậy được phép có mọi khai báo mà một chương trình được phép có, trừ `entry`.

`rux` không có `--test` thì một file test riêng bị từ chối như hôm nay ("no entry"). Không cần đuôi file mới (D-N16 giữ nguyên).

### 3.3 Build thường bỏ khối `test`

Khi không có `--test`, parser đọc khối `test` để tìm lỗi cú pháp rồi bỏ cả khối: không đặt tên, không kiểm tra kiểu, không sinh nghĩa vụ chứng minh, không sinh node. Hàm hay region chỉ được test dùng thì bị bỏ theo D-R1 như mọi hàm không tới được.

Lý do không kiểm tra kiểu khối test trong build thường: build thường phải cho ra đúng byte như khi không có test, và một lỗi trong test không được chặn việc build chương trình. Test được kiểm tra đầy đủ khi `rul test` chạy, như Zig. Cái giá: một test hỏng kiểu chỉ lộ ra khi chạy `rul test`; CI chạy `rul test` nên chấp nhận được.

Cổng của việc này (bước S1): mọi chương trình trong cây được dịch hai lần, một lần nguyên bản và một lần có thêm một khối `test` giả, và hai `.rul` phải giống từng byte.

## 4. Assert: `expect` và `expect_eq`

### 4.1 Các dạng

| Dạng | Khi sai, báo |
|---|---|
| `expect(COND)` | `FILE:DÒNG: expect failed` |
| `expect_eq(GOT, WANT)` | `FILE:DÒNG: expect_eq got 4, want 5` (hai giá trị `i64`) |

Đối số là biểu thức `i64` (`expect_eq`) hoặc điều kiện (`expect`). Hai dạng này chỉ được viết trực tiếp trong thân `test`. Hàm phụ trợ muốn kiểm tra nhiều bước thì trả một số, và test gọi `expect_eq(helper(), 0)` (xem T5). `expect_f64`, so sánh chuỗi và so sánh region để sau, khi có test cần.

### 4.2 Không crash: assert sai là một giá trị

Mỗi test được dịch thành một hàm riêng `fn __test_K() -> i64`, và mỗi assert thành một `if` thường:

```
expect_eq(a, b)
# thành
if a != b {
  __t_fail(DÒNG, a, b)
  return 1
}
```

`__t_fail` chỉ ghi dòng và hai giá trị vào một region nhỏ của chương trình chạy test. Hàm test trả `1`, `main` của chương trình chạy test đọc kết quả đó, in một dòng báo cáo, và kết thúc bình thường. Không có trap, không có `sys_exit` trong assert, không có cơ chế mới trong ISA, certificate hay kernel. Đây đúng là cách R7' muốn: lỗi đi lên như một giá trị và nơi gọi quyết định.

Test đầu tiên sai thì dừng test đó (giống `try expect(...)` của Zig), không chạy tiếp các dòng sau trong cùng test, vì các dòng sau thường dựa vào dòng trước.

### 4.3 Với proof

Vì `expect(c)` là `if !c { ...; return 1 }`, sau dòng đó bộ sinh nghĩa vụ biết `c` đúng, như sau một guard thường. Hệ quả có ích: `expect(k < 8)` rồi `tab[k]` được chứng minh, và `expect(b > 0)` rồi `ratio(a, b)` thoả `requires b > 0`. Không có sự kiện nào mới cho kernel: đó là một `if` thường.

Một `@proved` test phải được kernel chấp nhận như một chương trình `.proved` hôm nay: `rul test` dựng thêm một chương trình chỉ chứa các test `@proved` (và những gì chúng gọi tới), chạy `rux --oblig` rồi kernel, rồi build với `--proved` và chạy lại các test đó. Test không có `@proved` không ảnh hưởng tới phần được chứng minh.

### 4.4 Với `SysResult`, contract, `cap`

- `SysResult` (R1 đến R7'): test phải `switch` như mọi code. Một `expect` đứng trước `switch` của một `SysResult` chưa dùng là lỗi R3 (rời khối trước khi dùng). Đó là đúng: assert không được làm rơi một lỗi. `expect_ok(r)` và `expect_err(r, E)` có thể thêm sau, khi Q2 của `error-handling.md` có `res_read`, `res_write`.
- `requires` không chứng minh được tại chỗ gọi trong test là lỗi compile, như ở chương trình thật. Test "lời gọi này phải bị từ chối" là một case lỗi compile (mục 6), không phải khối `test`.
- `ensures` sai lúc chạy (chỉ có khi build `--dev` hoặc không chứng minh được) kết thúc process bằng 63; `rul test` báo `contract failed (exit 63)` cho test đó, các test khác vẫn chạy (mục 5.3).
- `cap`: một module không được có `cap` (D-N10). Chương trình chạy test do `rux --test` tạo ra lấy `cap auto` (quyền tối thiểu mà các test tới được) cộng `STDIO` cho phần báo cáo. Trong một chương trình hay file test riêng, dòng `cap` của file được dùng, cộng `STDIO`.

## 5. Lệnh `rul test`

### 5.1 Compiler: `rux --test`

- `rux --test NAME < FILE`: dịch FILE như một chương trình, thêm các hàm `__test_K` (một cho mỗi khối `test` của FILE, theo thứ tự trong file), và một `entry fn main` mới thay cho `main` cũ. `main` mới đọc số thứ tự của test từ `sys_argv`, gọi đúng một hàm test, ghi dòng báo cáo vào stderr và trả 0. Chỉ các test của chính FILE được thêm, không phải test của các module mà FILE `use` (giống `zig test file.zig` không có `refAllDecls`).
- `rux --test --list NAME < FILE`: in mỗi test một dòng `K DÒNG @thuộc_tính TÊN`. Driver đọc danh sách này, nên chương trình chạy test không cần chứa tên dạng `data` (một chương trình có `data` thì ra ngoài proof, D-E14).
- `rux --test --only=K,L,...`: chỉ thêm các test được chọn (dùng cho bản `@proved`).
- `main` được sinh ra phải chứng minh được (vòng lặp có `@bound`, chỉ số có guard), để bản `@proved` không bị kéo ra khỏi proof bởi chính phần chạy test.

### 5.2 Driver: `rul test`

```
rul test [PATH ...] [--filter TEXT] [--proved-only] [-j N] [--bless] [--keep]
```

- `PATH` là file hoặc thư mục; mặc định là thư mục hiện tại. Trong thư mục, `rul test` lấy mọi file `.rux` có ít nhất một khối `test` hoặc một khối `# case` (mục 6), đệ quy, trừ thư mục `zigref`. Trong một package có `rux.toml`, mặc định là các thư mục nguồn của package.
- `--filter TEXT`: chỉ chạy test có TÊN (hoặc case có tên file) chứa TEXT. Giống `--test-filter` của Zig.
- `-j N`: số process chạy cùng lúc, mặc định 8 như `JOBS` của `check_rux.sh`. Driver dùng `fork` và `execv` như `rul-bench exec-aot` (`cl/bench.rux`) đã làm.
- `--bless`: ghi lại các phần kỳ vọng dạng văn bản của case từ compiler hiện tại (mục 6.3). Không bao giờ sửa giá trị trong `expect`.
- `--keep`: giữ thư mục tạm để xem chương trình chạy test.
- Mã thoát: 0 khi mọi test qua, 1 khi có test sai, 2 khi đối số sai hoặc một file test không dịch được.

### 5.3 Mỗi test một process

Với mỗi file: dịch một lần (`rux --test`, `asm`, `vfy`, `x64`), rồi chạy chương trình đó một lần cho mỗi test, với số thứ tự làm đối số, có giới hạn thời gian (20 giây như hôm nay, có thể đổi bằng `@timeout(S)` nếu cần sau này).

Lý do một process cho mỗi test, không phải một process cho cả file:

1. Region bắt đầu bằng 0 cho mỗi test, giống hệt mỗi chương trình test hôm nay. Khi chuyển, gộp nhiều chương trình cũ thành nhiều test trong một file không đổi nghĩa của chúng. Đây là điều kiện để cổng độ phủ (mục 8) so được một với một.
2. Một trap lớp A còn sót (ví dụ 72 khi chia cho 0, chưa bị chặn lúc compile, `crash-proof-plan.md` mục 1), một `sys_exit` hay một `ensures` sai chỉ dừng test đó. Bộ test không bao giờ sập vì một test.
3. Mỗi test có stdout và stderr riêng để in ra khi nó sai.

Cái giá: một lần `fork`/`execv` cho mỗi test, khoảng 1 ms. Với vài nghìn test là vài giây, nhỏ so với thời gian dịch.

### 5.4 Giao thức báo cáo

`main` của chương trình chạy test ghi đúng một dòng cuối cùng ra stderr, bắt đầu bằng byte `0x1F` để không nhầm với stderr của code được test:

```
\x1Frux-test pass
\x1Frux-test fail DÒNG GOT WANT
```

Driver xếp kết quả như sau:

| Process kết thúc | Có dòng báo cáo | Kết quả |
|---|---|---|
| mã 0 | `pass` | qua (hoặc sai nếu test có `@exit(N)`) |
| mã 0 | `fail ...` | sai, báo dòng và giá trị |
| mã N, không có dòng | | qua nếu test có `@exit(N)`; nếu không: `exited with N` (N là 63: `contract failed`; 70 đến 78: `trap N`) |
| quá thời gian | | sai, `timed out` |

### 5.5 Báo cáo

```
stdlib/zig/deque.rux
  ok    pop on an empty deque gives 0
  FAIL  wraps around: stdlib/zig/deque.rux:212: expect_eq got 4, want 5
        stdout of the test:
        ...
rux/tests/cases/err_f32_toint.rux
  ok    case
1203 passed, 1 failed, 2 skipped
```

Test qua chỉ hiện một dòng (có thể tắt bằng `--quiet` sau này). Test sai in thêm stdout và stderr của nó.

## 6. Case: test của chính compiler, không còn file đi kèm

Có những thứ một khối `test` không diễn tả được, vì chúng nói về compiler chứ không về chương trình: chương trình phải bị từ chối với đúng thông báo, `.rul` phải giống từng byte, verifier phải từ chối, kernel phải chấp nhận, hai file phải link được, chương trình đọc stdin và argv. Zig giải quyết bằng `test/cases`: mỗi case là một file nguồn, kỳ vọng nằm trong khối chú thích ở cuối file. Rux làm y như vậy.

### 6.1 Dạng

Một file `.rux` là một case khi dòng chú thích `# case` xuất hiện sau toàn bộ code, và từ đó tới hết file chỉ có dòng chú thích. Sau dòng `# case` là các khoá một dòng, rồi các phần nhiều dòng `# --- TÊN`; mỗi dòng của một phần bắt đầu bằng `# ` (hoặc chỉ `#` cho dòng trống), và hai ký tự đó bị bỏ khi so sánh.

```
cap STDIO

entry fn main() -> i64 {
  return i64(f32(1.5))
}

# case
# refuse
# --- stderr
# err_f32_toint.rux:4:10: f32 converts only to f64, use f64() first: `i64`
```

```
entry fn main() -> i64 {
  ...
  return 7
}

# case
# exit: 7
# rl-sha256: 3f0c...e1
# --- rul
# cap NONE
# export func main 0
# ...
```

Vì khối `# case` nằm sau code, nó không đổi số dòng của code, nên thông báo lỗi trong kỳ vọng vẫn đúng dòng.

### 6.2 Khoá và phần, một với một với file đi kèm

| Hôm nay | Trong khối `# case` | Ghi chú |
|---|---|---|
| `.err` | `refuse` và phần `stderr` | |
| `.nocheck` | `nocheck` | đi cùng `refuse` |
| `.verr` | `verify-refuse` và phần `stderr` | |
| `.out` | phần `stdout` | khoá `noeol` khi không có xuống dòng cuối (10 file) |
| `.code` | `exit: N` | |
| `.in` | phần `stdin` | |
| `.rul` | phần `rul` | |
| `.rl` | `rl-sha256: HEX` | giữ đúng kiểm tra byte của `.rl` mà không cần file nhị phân (xem T6) |
| `.hand` | `hand: NAME.hand.rul` | file Rul viết tay là nguồn, không phải kết quả: nó được giữ, đổi tên thành `NAME.hand.rul` |
| `.proved` | `proved` | |
| `.absent` | phần `absent` | mỗi dòng một chuỗi không được có trong `.rul` |
| `.args` | `args: ...` | |
| `.runargs` | `run-dir: ...` và `run-args: ...` | |
| `.module` | `module` | |
| `.link` | `link: OTHER` và `link-output: TEXT` | |
| `.ast` | phần `ast` | |
| `.gold` | `gold: PATH` | vẫn đọc `rux/golden/x64`, thư mục đó không thuộc phạm vi này |
| `.conv` | `conv: PATH` | vẫn đọc `rux/golden/conv` |
| `.skip` | `skip` | hôm nay không còn file nào |

Ánh xạ là một với một, nên bước chuyển các case (S4) là việc máy làm và kiểm được bằng máy: tách khối `# case` ra lại thành các file đi kèm phải cho đúng byte của file cũ.

Một file có thể vừa là case vừa có khối `test` (ví dụ một chương trình có `rul` vàng và có test hành vi). `rul test` làm cả hai.

### 6.3 `--bless`

`rul test --bless FILE...` ghi lại các phần `rul`, `ast`, `stderr`, `stdout` và `rl-sha256` của case từ compiler hiện tại, giữ nguyên code. Giống `check_rux.sh --bless` hôm nay (chỉ ghi `.rul`, `.rl`, `.ast`) nhưng cho mọi phần văn bản. Người sửa phải đọc diff như hôm nay. `exit:` và các giá trị trong `expect` không bao giờ được bless.

`zigref/gen.sh` đổi theo: ghi phần `stdout` của case thay vì file `.out`.

## 7. Cái gì đi đâu

| Nhóm hôm nay (mục 1) | Dạng mới | Ghi chú |
|---|---|---|
| 323 bị `rux` từ chối | case `refuse` | |
| 52 bị verifier từ chối | case `verify-refuse` | |
| 180 chỉ so mã thoát | khối `test` (bước S5) | dạng `sys_exit(run())` thành `test "NAME" { expect_eq(run(), 42) }`; rồi từng `return 3` trong `run` có thể tách thành `expect` riêng để báo đúng bước sai |
| 132 so stdout | case với phần `stdout` | 100 cái là đối chiếu với Zig qua `lib.trace`; chuyển chúng thành `expect` là quyết định T7 |
| 44 chỉ so đầu ra compiler | case với `rul`, `rl-sha256`, `hand`, `gold`, `conv`, `module`, `link` | |
| 167 `.proved` | `@proved` trên khối `test`, hoặc khoá `proved` của case | |
| 60 module trong `mods/` | giữ nguyên | chúng là nguồn, không phải kết quả |

Test của thư viện (`std_*`, `arena_*`, `mod_*` chạy) có thể chuyển vào chính module được test (`stdlib/zig/deque.rux`) ở bước S5, hoặc ở lại thành file test riêng. Quyết định T3.

## 8. Kế hoạch chuyển

Mỗi bước một hoặc vài commit, trên một nhánh, revert được riêng. Mỗi bước: test đỏ trước và ghi lại lỗi của nó, rồi thay đổi, rồi cổng. Trong suốt S1 đến S6, `check_rux.sh` vẫn chạy và vẫn phải qua: hệ cũ là thước đo cho hệ mới cho tới khi bị xoá.

| Bước | Việc | Test đỏ trước | Cổng |
|---|---|---|---|
| S0 | Lập danh mục: script một lần ghi `rux/tests/MIGRATION.tsv` (tên cũ, các file đi kèm, đích mới) | | đúng 731 dòng, mỗi dòng có đúng một đích |
| S1 | Parser: khối `test`, build thường bỏ nó; `rux --test`, `--list`, `--only`; `test` trong module (nới D-N10); từ khoá trong `tools/editors` | `test_block_ignored` hôm nay bị từ chối (`unknown`), phải build ra cùng byte như không có khối test | mọi chương trình và module của cây, dịch có và không có một khối `test` giả, cho `.rul` giống từng byte; bootstrap stage 2 bằng stage 3; `check_rux.sh` qua |
| S2 | `expect`, `expect_eq`, `@proved`, `@exit`, `@skip`; `rul test` cho khối `test` (`cl/test.rux`) | các test tự kiểm của `rul test`: một `expect` sai phải cho `FAIL` với đúng dòng và giá trị và mã thoát 1; test trap 72, test `sys_exit(5)`, test có `@exit(5)`, test quá giờ, `--filter`, một test `@proved` có chỉ số không chứng minh được phải bị từ chối | các test tự kiểm qua; `check_rux.sh` qua |
| S3 | Case: đọc khối `# case`, mọi khoá của mục 6.2, `--bless` | với mỗi khoá, một case chuyển từ test cũ, và một bản sửa một byte kỳ vọng phải sai | mỗi tổ hợp file đi kèm của mục 1 có ít nhất một case qua; bảng "sửa một byte thì sai" được ghi vào tài liệu này |
| S4 | Chuyển máy mọi test có file đi kèm thành case, cùng tên, cùng thư mục | | (a) tách khối `# case` ra lại cho đúng byte các file đi kèm cũ, cho cả 731; (b) `rul test` và `check_rux.sh` cùng qua trên cùng compiler; (c) cổng đột biến bên dưới |
| S5 | 180 test chỉ so mã thoát thành khối `test` (và theo T3, chuyển vào module hoặc file test theo chủ đề) | | như S4 (b) và (c); số `expect` được chạy không ít hơn số mã thoát được so |
| S6 | Đổi mọi chỗ khác dùng `tests/rux`: `check_rux_coverage.sh` và `rux-coverage.md` (trỏ tới case có phần `rul`), `check_rulc_src.sh`, `check_arena.sh`, `check_depth.sh`, `check_proof.sh`, `test_diagnostics.py`, `rux/README.md`, `rux-guide.md`, D-N16 của `rux-modules.md`. 14 tài liệu design nhắc `check_rux.sh` (`git grep`); tài liệu hướng dẫn được sửa, ghi chép lịch sử như `rux-progress.md` giữ nguyên | | toàn bộ danh sách "Full check" của `rux-guide.md` qua, với `rul test` thay `check_rux.sh` |
| S7 | Xoá: `check_rux.sh`, mọi file đi kèm, script chuyển của S0 và S4, `MIGRATION.tsv` | | `find rux/tests/rux -type f` không còn đuôi nào của mục 6.2 trừ `.hand.rul`; không script hay tài liệu hướng dẫn nào còn gọi `check_rux.sh`; Full check qua; số test và case `rul test` chạy không ít hơn 731 |

### 8.1 Cổng đột biến

Cổng (b) chỉ chứng minh hệ mới không báo sai trên compiler đúng. Để chứng minh hệ mới bắt được lỗi như hệ cũ, dùng một bộ đột biến của compiler: khoảng 20 sửa nhỏ, chọn tay, mỗi cái chạm một phần mà test cũ có phủ: đổi một chuỗi thông báo lỗi, bỏ một kiểm tra từ chối (ví dụ R5 thiếu nhánh), đổi một node khi lowering, sai lệch một đơn vị trong kiểm tra chỉ số, bỏ một nghĩa vụ chứng minh, đổi cách link. Với mỗi đột biến: bootstrap, chạy cả `check_rux.sh` và `rul test`, so tập tên test sai. Cổng: tập sai của hệ mới chứa tập sai của hệ cũ, với mọi đột biến. Bộ đột biến được giữ dưới dạng các patch trong thư mục tạm của bước, và kết quả ghi vào tài liệu này; nó bị xoá cùng S7.

### 8.2 Thứ tự với các việc đang chạy

Nhánh master-plan đang sửa `develop` (chứng minh không crash, R7'), và R7' đổi kết quả của 6 test `err_res_*` (`error-handling.md`, bảng ở 2.3.1). Đề xuất: làm S1 đến S3 ngay (chúng chỉ thêm, không đụng test cũ), và chạy S4 khi Q1 của `error-handling.md` đã vào `develop`. Script chuyển của S4 chạy lại được bất cứ lúc nào, nên nếu có thêm test cũ trong lúc chờ thì chỉ cần chạy lại nó.

Seed: chừng nào code của chính compiler (`rux/rx/*.rux`, `rux/rux.rux`) chưa có khối `test`, seed `rux/seed-rux/rux` không cần đổi (bước 4 của "Editing a tool" trong `rux-guide.md`). Thêm test vào nguồn compiler là việc sau S7, cần seed mới.

## 9. Rủi ro

- `rul test` viết bằng Rux, chạy qua `system()` và `fork`/`execv` của thư viện C (`cap FFI`), như mọi lệnh khác của `rul`. Trên Windows driver chưa chạy; nhánh `windows-bootstrap` đang làm phần đó. Cho tới khi xong, `rul test` chỉ chạy trên Linux, như `check_rux.sh` hôm nay.
- Gộp nhiều chương trình cũ thành một file nhiều test (S5) có thể đụng giới hạn 64 region, 16384 item, hoặc trùng tên ở cấp cao nhất. Script chuyển giữ mỗi file cũ thành một file mới trước, gộp là bước làm tay sau đó, có thể không làm.
- Một case lớn: phần `rul` dài nhất là 403 dòng, trung vị 62. Đọc được, nhưng file test dài ra. Nếu khó chịu, T6 cho phương án chỉ giữ hash.
- `@proved` cần kernel chấp nhận chương trình chạy test đã sinh ra, kể cả `main` của nó. Nếu `main` không chứng minh được thì mọi test `@proved` hỏng. Test đỏ của S2 bắt trường hợp này sớm.

## 10. Quyết định mở

| # | Câu hỏi | Đề xuất | Lý do |
|---|---|---|---|
| T1 | Tên lệnh: `rul test` hay `rux test` | `rul test` | `rux` là bộ lọc stdin sang stdout và không chạy chương trình; `rul` là driver đã có `build`, `run`, `link`. `rux --test` vẫn là phần compiler. Nếu bạn muốn gõ `rux test` thì có thể thêm một tên gọi khác trỏ tới cùng lệnh |
| T2 | Một process cho mỗi test, hay một process cho cả file | mỗi test một process | region về 0 cho mỗi test như hôm nay (cổng so được một với một), và một trap chỉ dừng một test (mục 5.3) |
| T3 | Test thư viện nằm đâu: trong module được test, hay file test riêng | trong module, như Zig | thấy region riêng (D-N7), nằm cạnh code; build thường bỏ nên không tốn gì. File test riêng cho test của ngôn ngữ và test cần `cap` |
| T4 | Cho `return` trong thân `test` không | không | test kết thúc ở dòng cuối; `return` sớm dễ làm một test "qua" mà không chạy hết assert |
| T5 | `expect` trong hàm phụ trợ (không phải thân `test`) | không, ở bước đầu | `expect` thành `return 1` của chính hàm test; trong hàm phụ trợ nó sẽ thành `return` của hàm đó và nghĩa khác đi. Hàm phụ trợ trả một số, test `expect_eq` số đó. Có thể mở sau bằng một kiểu kết quả riêng |
| T6 | `.rl`: giữ dạng hash `rl-sha256`, hay bỏ hẳn vì `.rl` suy ra từ `.rul` qua `asm` | giữ hash | không mất kiểm tra nào: hôm nay một thay đổi của `asm` làm đổi `.rl` cũng bị bắt ở đây. Một dòng mỗi case, `--bless` tự ghi |
| T7 | 100 test đối chiếu với Zig qua `lib.trace`: giữ phần `stdout`, hay đổi thành `expect` | giữ phần `stdout` ở S4, quyết định lại sau | `gen.sh` sinh lại được từ Zig; đổi thành `expect` phải viết tay từng giá trị và mất mối nối với chương trình Zig |
| T8 | Mở rộng dạng case sang `tests/proof`, `tests/attack`, `tests/asm`, `tests/x64` và `rux/golden` | sau S7, từng thư mục một, mỗi cái một quyết định | chúng có script và đuôi file riêng (`.rerr`, `.oblig`, `.expect`, `cases.txt`), và `rux/golden` có `FROZEN.md`. Phạm vi lần này là `tests/rux` |
| T9 | Khai báo chỉ dành cho test (region, hàm), kiểu `if (builtin.is_test)` của Zig | chưa làm | hàm chỉ test dùng đã bị D-R1 bỏ; cần kiểm tra region không dùng có bị bỏ không trước khi quyết |
| T10 | Khối `test` trong build thường: chỉ parse, hay kiểm tra kiểu luôn | chỉ parse | byte của build thường không đổi, và test hỏng không chặn build; CI chạy `rul test` (mục 3.3) |
