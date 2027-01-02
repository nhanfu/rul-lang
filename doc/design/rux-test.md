# Thiết kế: test trong source cho Rux (kiểu Zig), và bỏ test golden file

Trạng thái: chủ dự án đồng ý cả 16 đề xuất của mục 13 ngày 2026-12-27. S1 đến S7 đã làm (mục 14 đến 18): cách test cũ đã bị xoá; X1, X2, X3 (phần file) và X4 đã làm ngày 2027-01-02. Phần dưới là thiết kế như đã duyệt. Viết ngày 2026-12-27 tại `develop` `91e6a0df`. Chủ dự án yêu cầu: có khối `test` trong source như Zig, rồi refactor và xoá hẳn cách test cũ (`rux/check_rux.sh` và các file đi kèm trong `rux/tests/rux`). Các quyết định còn mở ở mục 13, mỗi cái có đề xuất.

Bổ sung cùng ngày, theo yêu cầu của chủ dự án: ba ý lấy từ ngôn ngữ Blood, viết lại theo những gì Rux đã có: test theo tính chất có tự thu nhỏ (mục 8), effect khai báo theo hàm và thay được khi test (mục 9), chạy song song tất định khi test (mục 10).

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
| input ngẫu nhiên | không có | `test "..." (g: Gen)` chạy nhiều lần, tự thu nhỏ input khi sai, in token `--replay` (mục 8) |
| test I/O và lỗi từ bên ngoài | chạy trên đĩa thật, không tạo được `ENOSPC` hay `EINTR` | `cap(...)` theo hàm, và `Io.sim` với hệ file trong bộ nhớ và lỗi tiêm vào (mục 9) |
| test có worker | thứ tự thread thật, mỗi lần một khác | `@sched(N)`: chạy N lịch tất định, chạy lại đúng lịch làm sai (mục 10) |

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

Ngoài `check_rux.sh`, các file sau đọc thẳng vào `rux/tests/rux`: `check_arena.sh`, `check_depth.sh`, `check_proof.sh` (`gen_desc_mutant.rux`), `check_ruxc_src.sh`, `check_rux_coverage.sh` (bảng của `rux-coverage.md` trỏ tới `tests/rux/NAME.rul`), `tools/editors/tests/test_diagnostics.py`. Hướng dẫn `rux-guide.md` và D-N16 của `rux-modules.md` cũng nhắc tới cách test này.

Các thư mục test khác (`tests/proof`, `tests/attack`, `tests/asm`, `tests/x64`, `tests/conv`, ...) và `rux/golden` có script riêng. Thiết kế này nhắm `rux/tests/rux` trước; mở rộng sang chỗ khác là quyết định T8.

Hai điều thấy khi đọc test:

- Đa số test chạy đã có dạng "test kiểu Zig viết tay": một hàm `run()` kiểm tra từng bước, trả `1`, `2`, `3` ở bước sai và `42` khi đúng, rồi `main` gọi `sys_exit(run())`. Khi sai, người đọc chỉ thấy "exit code 3" và phải đếm `return` để biết bước nào.
- Mỗi chương trình chạy trong một process mới, nên mọi region bắt đầu bằng 0. Thiết kế giữ tính chất này (mục 5.3), vì nhiều test dựa vào nó.

## 2. Mục tiêu và giới hạn

1. Người viết thư viện test một hàm bằng vài dòng, ngay cạnh hàm đó, không cần `main` và không cần file kết quả.
2. Assert sai không làm sập gì: test đó báo lỗi với dòng và giá trị, các test còn lại vẫn chạy. Đúng với tinh thần của `error-handling.md` (R7'): lỗi là giá trị, không có try/catch.
3. Build thường không đổi một byte nào khi thêm khối `test`.
4. Không mất độ phủ: mọi kiểm tra mà `check_rux.sh` làm hôm nay đều có chỗ ở dạng mới, và có cổng (mục 11) chứng minh điều đó trước khi xoá.
5. Không còn file đi kèm. Kỳ vọng nằm trong chính file test.

Không làm: không thêm try/catch, `?` hay ngoại lệ; không đổi certificate, kernel, `check.py` hay Lean; không đổi cách chương trình thật bắt lỗi.

## 3. Khối `test`

### 3.1 Cú pháp

```
use zig.deque { Deque }

arena xs: Deque<i64>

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
| `@cases(N)`, `@replay("...")` | với test có `(g: Gen)`: số lần chạy, và một băng luôn chạy trước (mục 8) |
| `@sched(N)` | chạy N lần dưới bộ lập lịch tất định (mục 10) |
| `cap(...)` | giới hạn quyền của test và mọi thứ nó gọi, ví dụ `cap(NONE)` (mục 9.1) |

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

- `SysResult` (R1 đến R7'): test phải `switch` như mọi code. Một `expect` đứng trước `switch` của một `SysResult` chưa dùng là lỗi R3 (rời khối trước khi dùng). Đó là đúng: assert không được làm rơi một lỗi. `expect_ok(r)` và `expect_err(r, E)` tiêu thụ `r` như một `switch` (mục 9.3).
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

1. Region bắt đầu bằng 0 cho mỗi test, giống hệt mỗi chương trình test hôm nay. Khi chuyển, gộp nhiều chương trình cũ thành nhiều test trong một file không đổi nghĩa của chúng. Đây là điều kiện để cổng độ phủ (mục 11) so được một với một.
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
| `.warn` | phần `warnings` | các dòng `warning:` của một lần chạy `rux` thành công; phần rỗng là không có cảnh báo (file đi kèm này đến từ learn-from-blood B, thêm vào khi gộp nhánh) |
| `.conv` | `conv: PATH` | vẫn đọc `rux/golden/conv` |
| `.skip` | `skip` | hôm nay không còn file nào |
| (mới) | `checks` | chạy bản `x64 --checks`: cho case kỳ vọng một trap mà bản build không kiểm tra không có (`x64_and_trap`, `x64_flow_table_trap`) |

Case được chạy khi có phần `stdout` hoặc khoá `exit`. Chỉ có `exit` thì so mã thoát, không so đầu ra. (Trước 02/01/2027 case chỉ có `exit` không được chạy.)

Ánh xạ là một với một, nên bước chuyển các case (S4) là việc máy làm và kiểm được bằng máy: tách khối `# case` ra lại thành các file đi kèm phải cho đúng byte của file cũ.

Một file có thể vừa là case vừa có khối `test` (ví dụ một chương trình có `rul` vàng và có test hành vi). `rul test` làm cả hai.

### 6.3 `--bless`

`rul test --bless FILE...` ghi lại các phần `rul`, `ast`, `stderr`, `stdout`, `warnings` và `rl-sha256` của case từ compiler hiện tại, giữ nguyên code. Giống `check_rux.sh --bless` hôm nay (chỉ ghi `.rul`, `.rl`, `.ast`) nhưng cho mọi phần văn bản. Người sửa phải đọc diff như hôm nay. `exit:` và các giá trị trong `expect` không bao giờ được bless.

`zigref/gen.sh` đổi theo: ghi phần `stdout` của case thay vì file `.out`.

## 7. Cái gì đi đâu

| Nhóm hôm nay (mục 1) | Dạng mới | Ghi chú |
|---|---|---|
| 323 bị `rux` từ chối | case `refuse` | |
| 52 bị verifier từ chối | case `verify-refuse` | |
| 180 chỉ so mã thoát | khối `test` (bước S5); 140 cái vẫn là case, xem mục 16 | dạng `sys_exit(run())` thành `test "NAME" { expect_eq(run(), 42) }`; rồi từng `return 3` trong `run` có thể tách thành `expect` riêng để báo đúng bước sai |
| 132 so stdout | case với phần `stdout` | 100 cái là đối chiếu với Zig qua `lib.trace`; chuyển chúng thành `expect` là quyết định T7 |
| 44 chỉ so đầu ra compiler | case với `rul`, `rl-sha256`, `hand`, `gold`, `conv`, `module`, `link` | |
| 167 `.proved` | `@proved` trên khối `test`, hoặc khoá `proved` của case | |
| 60 module trong `mods/` | giữ nguyên | chúng là nguồn, không phải kết quả |

Test của thư viện (`std_*`, `arena_*`, `mod_*` chạy) có thể chuyển vào chính module được test (`stdlib/zig/deque.rux`) ở bước S5, hoặc ở lại thành file test riêng. Quyết định T3.

## 8. Test theo tính chất: input sinh ra, tự thu nhỏ, chạy lại đúng lỗi

Ý lấy từ ngôn ngữ Blood (`test "..." (seed: u64, mut random: std.Tape)`) và từ cách Hypothesis làm. Một test có thể nhận một bộ sinh input, chạy nhiều lần với input khác nhau, và khi sai thì tự thu nhỏ input rồi cho một token để chạy lại đúng lần sai đó.

**Đã làm (X1, D-P125, 2027-01-02).** `(g: Gen)`, `gen_int(g, lo, hi)`, `@cases(N)`, băng `t1.H.H` qua stdin, thu nhỏ trong `rul test`, và `--cases`, `--seed`, `--replay`. Khác với bản thiết kế dưới đây: `gen_int` chỉ gọi được trong thân `test` (hàm phụ nhận `Gen` chưa làm); `g` là một số mà chỉ `gen_int` nhận; `@replay` trên test chưa có; seed mặc định là 1, nên hai lần chạy cho cùng báo cáo; khoảng rộng hơn 1000000 chỉ được thử một triệu giá trị đầu.

### 8.1 Cú pháp

```
# xs: arena ArrayList<i64> của file test
test "sort gives an ascending list with the same elements" @cases(500) (g: Gen) {
  let n = gen_int(g, 0, 64)
  var i = 0
  while i < n @bound(64) {
    list::append(xs, gen_int(g, -1000, 1000))
    i += 1
  }
  sort::asc(xs)
  expect(sort::is_asc(xs) == 1)
  expect_eq(xs.len, n)
}
```

- `(g: Gen)` sau tên (và thuộc tính) làm test thành test theo tính chất. `Gen` là kiểu có sẵn, chỉ có trong thân `test`; nó không được lưu vào region, không đi qua channel, không là kết quả hàm, như `Io` (S9 của `rux-io.md`). Một hàm phụ trợ có thể nhận `g: Gen` làm tham số để sinh một cấu trúc lớn hơn.
- `gen_int(g, lo, hi)` trả một số trong `[lo, hi]`. Nó có `requires lo <= hi` và `ensures lo <= result && result <= hi`, nên kết quả dùng được ngay làm chỉ số hay đối số của một `requires`, và test theo tính chất vẫn có thể là `@proved`. Các dạng khác (`gen_bool`, `gen_pick(g, n)`, `gen_f64`) xây trên `gen_int`, viết bằng Rux trong thư viện test.
- `@cases(N)`: số lần chạy, mặc định 100. `rul test --cases N` đổi cho mọi test.

### 8.2 Băng lựa chọn (choice tape)

`Gen` không phải bộ sinh số ngẫu nhiên. Nó đọc một **băng**: một dãy số nguyên mà mỗi lời gọi `gen_int` lấy một phần tử, rồi đưa về `[lo, hi]` (phần tử `t` cho `lo + t mod (hi - lo + 1)`, băng hết thì cho `lo`). Mọi tính ngẫu nhiên nằm ở driver: `rul test` sinh băng từ một seed và đưa băng cho chương trình chạy test qua stdin. Chương trình chạy test không có trạng thái ngẫu nhiên nào, nên cùng một băng luôn cho cùng một lần chạy.

Lý do chọn băng thay vì seed như Blood: thu nhỏ trên băng không cần biết kiểu của input. Băng ngắn hơn và số nhỏ hơn thì input nhỏ hơn, với mọi bộ sinh, kể cả bộ sinh tự viết.

### 8.3 Thu nhỏ khi sai

Khi một lần chạy sai, driver giữ băng đó và thử các băng nhỏ hơn, mỗi lần thử là một process mới (mục 5.3): bỏ một đoạn của băng, giảm một phần tử về 0, chia đôi một phần tử, sắp xếp lại một đoạn. Một băng nhỏ hơn được giữ khi test vẫn sai **cùng một cách** (cùng dòng `expect`, hoặc cùng mã thoát). Dừng khi không bước nào giúp, hoặc sau 1000 lần thử. Thứ tự "nhỏ hơn": ngắn hơn trước, rồi so từng phần tử.

### 8.4 Báo cáo và chạy lại

```
  FAIL  sort gives an ascending list with the same elements: stdlib/zig/sort.rux:40: expect_eq got 3, want 4
        after 37 cases, shrunk in 112 runs to: gen_int 0..64 = 2, gen_int -1000..1000 = 0, -1
        replay: rul test stdlib/zig/sort.rux --filter "sort gives" --replay t1.02.00.03e8
```

Token `--replay` là băng đã thu nhỏ, viết bằng hex. Driver in các giá trị mà `gen_int` đã trả cho lần chạy đó (chương trình chạy test ghi chúng ra stderr cùng dòng báo cáo), để người đọc thấy input mà không cần chạy lại. `--seed S` cho cả lần chạy dùng seed S; seed mặc định được in ở đầu báo cáo, nên một lần chạy CI cũng lặp lại được.

Muốn giữ một lỗi đã tìm được làm test hồi quy: chép giá trị vào một khối `test` thường, hoặc ghi `@replay("t1.02.00.03e8")` trên test đó để lần nào cũng chạy băng này trước các lần ngẫu nhiên.

### 8.5 Thay đổi so với mục 4 và 5

- Giao thức (5.4) có thêm dòng `\x1Frux-test gen LO HI VALUE` cho mỗi lần `gen_int`, trước dòng `pass` hay `fail`.
- Chương trình chạy test đọc băng từ stdin. Test không có `Gen` vẫn chạy với stdin rỗng như hôm nay.
- Thu nhỏ hoàn toàn ở driver. Compiler chỉ thêm kiểu `Gen` và `gen_int`.

## 9. Effect khai báo theo hàm, và thay thế khi test

Ý lấy từ Blood: một hàm khai báo nó cần gì (`needs { std.sys.Fs }`), và test thay phần cài đặt (`provide { std.sys.MemFs } { ... }`) để test I/O không đụng ổ đĩa thật. Rux đã có hai mảnh của việc này, nên thiết kế dùng lại chúng thay vì thêm một hệ thứ hai:

- `cap` ở mức chương trình (`cap STDIO|FS_READ`, `cap auto`), được verifier kiểm. Từ D-R3 (`rux-refactor.md`), một hàm không tới được thì không cần quyền, nên compiler đã biết quyền mà từng hàm dùng; nó chỉ chưa cho viết ra.
- `Io` là một giá trị truyền tường minh (D1 của `rux-io.md`: "Nothing is ambient"), với nhiều cài đặt chọn bằng tag (`Io.blocking`, `Io.threaded`, `Io.evented`), và `Io.blocking` đã được gọi là "the test implementation".

Không lấy cơ chế handler của Blood (`provide` bắt effect theo phạm vi động). Nó cần hoặc trạng thái ẩn, đi ngược D1, hoặc continuation, thứ Rux không có. Thay vào đó là hai phần dưới.

### 9.1 `cap(...)` trên hàm: khai báo quyền theo hàm

```
fn load(io: Io, n: i64) -> SysResult cap(FS_READ) { ... }
fn checksum(x: i64) -> i64 cap(NONE) { ... }
test "checksum of zero" cap(NONE) { expect_eq(checksum(0), 7) }
```

- Mệnh đề `cap(...)` (sau kết quả, cạnh `effects(...)` vốn nói về region) là **giới hạn trên** của quyền mà hàm và mọi hàm nó gọi được dùng. Compiler kiểm: các builtin trong thân, và quyền (khai báo hoặc suy ra) của mọi hàm được gọi, phải nằm trong giới hạn đó. Sai là lỗi compile của `rux`, chỉ ra lời gọi vượt quyền.
- Không bắt buộc. Hàm không ghi `cap(...)` được suy ra như hôm nay. Dòng `cap` của chương trình vẫn là giới hạn ngoài cùng mà verifier kiểm. Verifier, ISA và certificate không đổi: đây là một kiểm tra của `rux`, như R7.
- Lợi cho test: `test ... cap(NONE)` bảo đảm test không đọc đĩa, không mở mạng, không xem đồng hồ, kể cả qua hàm thư viện ba tầng sâu. Một module ghi `cap(...)` cho mọi hàm công khai thì người dùng đọc chữ ký là biết nó làm gì, như `needs` của Blood.
- Tên: dùng lại từ `cap` và đúng các tên quyền đã có (`STDIO`, `FS_READ`, `FS_WRITE`, `NET`, `CLOCK`, `FFI`, `DIVERGE`, ...), để một khái niệm có một tên (T13).

**Đã làm (D-P123, 2027-01-02).** Cú pháp: `cap(NONE)`, `cap(FS_READ|STDIO)` (dấu `,` cũng được) trong phần đầu của `fn`, và sau tên của `test`. Một mặt phẳng duy nhất: kiểm trong `rx/pkg.rux` (`pk_fncaps`), dùng lại bảng quyền và cạnh gọi mà kiểm tra package đã có. Đường gọi được theo: lời gọi thường, hàm trả record, coroutine, bảng hàm, `spawn`, `io_async`, `io_concurrent`, `group_async`, `impl` của trait. Một hàm không ai gọi vẫn được kiểm. Vòng đệ quy và vòng lặp không có chặn cần `DIVERGE`; lời gọi GPU cần `GPU_DISPATCH`. Những gì chính `expect` cần (ghi báo cáo lỗi) không tính vào giới hạn của test. Lỗi chỉ vào lời gọi đầu tiên của chuỗi và in cả chuỗi: `STDIO is needed by top -> mid -> raw`.

### 9.2 `Io.sim`: cài đặt giả của I/O, chọn bằng giá trị

Thay vì `provide`, test truyền một `Io` khác:

```
fn save(io: Io, n: i64) -> SysResult cap(FS_WRITE) {
  let r = io_open(io, path, 0, n, O_WRONLY | O_CREAT, 384)
  ...
}

test "save creates the file when it is missing" {
  let io = io_sim()
  expect_ok(save(io, 8))
  expect_eq(sim_file_len(io, path, 0, 8), 12)
}

test "save retries after EINTR" {
  let io = io_sim()
  sim_fail(io, OP_WRITE, 1, EINTR)
  expect_ok(save(io, 8))
}
```

- Thao tác file và mạng được đưa vào tầng `Io`: `io_open`, `io_read`, `io_write`, `io_close`, `io_stat`, rồi socket, cùng tên và đối số với `res_*` của `error-handling.md` (Q2 đến Q4), cộng `io` ở đầu, và trả `SysResult`. Với `Io.blocking`, `Io.threaded`, `Io.evented` chúng gọi đúng lời gọi hệ thống như `res_*`.
- `io_sim()` cho một `Io` với tag mới. Với tag này, các thao tác trên đọc và ghi một hệ file trong bộ nhớ (region của chương trình chạy test), mạng là các hàng đợi được test viết trước, đồng hồ là ảo (`io_sleep` chỉ tăng đồng hồ). Không có lời gọi hệ thống nào.
- **Lỗi tiêm vào**: `sim_fail(io, OP, LẦN, E)` làm lần gọi thứ `LẦN` của thao tác `OP` trả `Err(E)`; `sim_short(io, OP_WRITE, LẦN, K)` làm một lần ghi chỉ ghi `K` byte. Đây là cách test các nhánh phục hồi của R7' (tạo file khi thiếu, thử lại khi `EINTR`, chờ khi `EAGAIN`), đúng tiêu chí của P3b trong `crash-proof-plan.md`, mà không cần làm hỏng máy thật. Kết hợp với `Gen` (mục 8): `sim_fail(io, OP_WRITE, gen_int(g, 1, 5), EINTR)` thử mọi vị trí lỗi, và thu nhỏ cho ra vị trí nhỏ nhất làm hỏng.
- `io_sim`, `sim_fail`, `sim_short` và các hàm đọc trạng thái sim chỉ có trong build `--test`. Build thường không có nhánh sim trong các thao tác `io_*`, nên không lớn thêm và không đổi byte.
- Code gọi thẳng `sys_*` hoặc `res_*` không thay được bằng sim. Nó vẫn test được trên đĩa thật: `rul test` chạy mỗi test trong một thư mục tạm mới làm thư mục hiện tại, xoá sau đó. Viết hàm nhận `io: Io` là cách được khuyên cho code muốn test I/O mà không đụng đĩa.

### 9.3 Cái thay đổi trong ngôn ngữ

| Thay đổi | Ở đâu | Ghi chú |
|---|---|---|
| mệnh đề `cap(...)` trên `fn` và `test` | parser, kiểm tra quyền của `rux` | quyền suy ra đã có từ D-R3, chỉ thêm phép so với giới hạn |
| `io_open`, `io_read`, `io_write`, ... trên `Io` | thư viện và builtin, theo nhịp Q2 đến Q4 của `error-handling.md` | trả `SysResult`, cùng nghĩa vụ chỉ số và quyền như `sys_*` |
| tag `Io.sim`, `io_sim()`, `sim_*` | chỉ trong `--test` | trạng thái sim nằm trong region của chương trình chạy test |
| `expect_ok(r)`, `expect_err(r, E)` | thân `test` | tiêu thụ `r` như một `switch` (R2), nên giữ được R1 đến R7' |

**Đã làm (X3, 2027-01-02), khác thiết kế ở trên:** một module thư viện `stdlib/rux/vio.rux` (`use rux.vio`) thay cho builtin `io_*` và tag `Io.sim`. Hàm cần test nhận `fs: i64` và gọi `vio::open`, `read`, `write`, `close`, `size`, `write_all`; `vio::disk()` là đĩa thật, `vio::mem()` là hệ file trong bộ nhớ, `vio::fail(OP, LẦN, E)` và `vio::short(OP, LẦN, K)` tiêm lỗi. Không đổi ISA, verifier hay `rux` cho phần I/O, và module được proof kernel chấp nhận (`tests/rux/vio_proved.rux`). Cái giá: build thường của chương trình dùng `vio` vẫn có nhánh bộ nhớ (1 MiB vùng zero), và cần quyền `FS_READ`/`FS_WRITE` cả khi chỉ dùng bộ nhớ. Chỉ có file: chưa có socket và đồng hồ ảo. `expect_ok(r)` và `expect_err(r, E)` có trong thân `test`. Test: `tests/rux/vio_files.rux` chạy cùng một hàm trên đĩa và trong bộ nhớ.

## 10. Chạy song song tất định khi test

**Đã làm (X4, 2027-01-02), gate `rux/check_sched.sh`.** Khác với bản thiết kế dưới đây:

- Cách dùng: `@sched` hoặc `@sched(N)` trên test (mặc định 50 lịch), `rul test --sched N` đổi số lịch, `--replay t1.H.H..` chạy lại một lịch. Lịch đầu tiên là băng rỗng (chỉ chuyển task khi task đang chạy phải chờ), nên lỗi không phụ thuộc thứ tự lộ ra ngay.
- `rul test` dựng thêm một chương trình bằng `x64 --sched`. Bộ lập lịch là blob thứ hai (`K_RTSCHED`, phần cuối của `rux/rt/sys.S`), chỉ chương trình đó có; chương trình build không có `--sched` giống từng byte với trước.
- Băng là đối số thứ hai của process, không đi qua stdin. Vì vậy `@sched` chưa dùng chung được với `(g: Gen)` (lỗi compile).
- Chọn task: danh sách task chạy được xếp theo số slot, bắt đầu từ task đang chạy (khi nó được đi tiếp) hoặc task sau nó (khi nó chờ hay `try_*` không được gì). Số 0 nghĩa là không chuyển task; `try_*` thất bại luôn nhường, nên vòng polling không bỏ đói ai.
- Điểm đồng bộ: trước mỗi thao tác channel, sau `spawn`, trước `join`, khi task kết thúc. Mọi task đều chờ thì thoát 75.
- Băng dài tối đa 64 lựa chọn; sau đó là số 0.
- Chưa làm: đồng hồ ảo (`sys_clock` vẫn là đồng hồ thật, Rux chưa có `io_sleep`); syscall chặn trong kernel (`sys_read`, `sys_epoll_wait`, `sys_accept`, ...) giữ quyền chạy, test như vậy báo quá thời gian kèm gợi ý. Muốn có phải chuyển lời gọi của `rux/x6/gen.rux` qua bộ lập lịch.

Ý lấy từ `Tasks.Deterministic` của Blood. Hôm nay `Io.blocking` tất định nhưng không chạy được `io_concurrent` (trả `ConcurrencyUnavailable`), còn `Io.threaded` chạy thật trên thread của OS nên thứ tự mỗi lần mỗi khác. Q3 của `rux-io.md` đã được trả lời bằng test (mục 18 của nó): thứ tự của từng bên gửi được giữ, còn thứ tự **giữa** các bên gửi thì không hứa. Một chương trình dựa vào thứ tự giữa các bên gửi là sai, nhưng hôm nay không test nào bắt được, vì thread thật hầu như luôn chạy theo cùng một kiểu (200 trên 200 lần trong test của Q3).

### 10.1 Bộ lập lịch tất định

`@sched(N)` trên một test: chạy test đó N lần (mặc định 50) dưới bộ lập lịch tất định của runtime.

- Test viết bằng `io_threaded()` như code thật, không cần đổi.
- Trong chế độ này, các task vẫn là thread của OS nhưng **chỉ một task chạy tại một thời điểm**: runtime giữ một quyền chạy duy nhất, và chỉ trao nó ở các điểm đồng bộ đã có (`send`, `recv`, `io_async`, `io_await`, join, `io_sleep`, kết thúc task). Ở mỗi điểm như vậy, task chạy tiếp được chọn trong số các task sẵn sàng bằng một số lấy từ **cùng băng** của mục 8.
- Vì task trong Rux không chia sẻ bộ nhớ ghi được với nhau (region đi qua channel bằng cách chuyển quyền sở hữu, `rux-io.md` S1, S2), mọi khác biệt giữa hai lần chạy chỉ đến từ thứ tự trao quyền chạy. Cùng băng thì cùng thứ tự, nên cùng kết quả.
- Nhờ dùng chung băng, thu nhỏ (8.3) cũng thu nhỏ thứ tự chạy: giá trị 0 nghĩa là "chạy tiếp task có số nhỏ nhất", nên lỗi được thu về lịch có ít lần chuyển task nhất. Token `--replay` chạy lại đúng lịch đó.
- Một test dựa vào thứ tự giữa các bên gửi sẽ sai ở một số băng, và báo cáo cho đúng lịch làm sai. Đó là cách test cho Q3: điều không được hứa thì bộ lập lịch cố tình đổi.
- Ngoại lệ: một `worker fn` gọi hàm C `worker_safe` (S5) hay đọc thế giới bên ngoài bằng `sys_*` thì phần đó không tất định. Test `@sched` nên dùng `Io.sim` (9.2) hoặc `cap(NONE)` để chắc chắn.
- Đồng hồ: dưới `@sched`, `sys_clock` và `io_sleep` dùng đồng hồ ảo, tăng khi mọi task đều chờ, để timeout trong test không phụ thuộc tốc độ máy.

### 10.2 Cái thay đổi

- Runtime (`rux/rt/sys.S`, phần channel và task): khoá `rt_lock` hôm nay đã bao mọi thao tác channel khi chương trình có task. Chế độ tất định thêm một từ "task đang giữ quyền chạy" và một hàm chọn task kế tiếp đọc băng. Chế độ được bật bởi `main` của chương trình chạy test trước khi gọi test, nên chương trình thật không bao giờ vào chế độ này. Cần đọc kỹ phần task của `sys.S` trước khi cam kết cách làm; đây là chỗ rủi ro nhất của cả thiết kế (mục 12).
- Không đổi ngôn ngữ. Chỉ thêm thuộc tính `@sched(N)` của test.
- `Io.evented` và `Io.coroutine` (`rux-io-v2.md`) đã chạy trên một thread và tất định theo thứ tự sự kiện (D12-9). Với `Io.sim` (9.2), sự kiện là của sim, nên chúng cũng chạy lại được. Ghép hai thứ này là việc sau.

## 11. Kế hoạch chuyển

Mỗi bước một hoặc vài commit, trên một nhánh, revert được riêng. Mỗi bước: test đỏ trước và ghi lại lỗi của nó, rồi thay đổi, rồi cổng. Trong suốt S1 đến S6, `check_rux.sh` vẫn chạy và vẫn phải qua: hệ cũ là thước đo cho hệ mới cho tới khi bị xoá.

| Bước | Việc | Test đỏ trước | Cổng |
|---|---|---|---|
| S0 | Lập danh mục: script một lần ghi `rux/tests/MIGRATION.tsv` (tên cũ, các file đi kèm, đích mới) | | đúng 731 dòng, mỗi dòng có đúng một đích |
| S1 | Parser: khối `test`, build thường bỏ nó; `rux --test`, `--list`, `--only`; `test` trong module (nới D-N10); từ khoá trong `tools/editors` | `test_block_ignored` hôm nay bị từ chối (`unknown`), phải build ra cùng byte như không có khối test | mọi chương trình và module của cây, dịch có và không có một khối `test` giả, cho `.rul` giống từng byte; bootstrap stage 2 bằng stage 3; `check_rux.sh` qua |
| S2 | `expect`, `expect_eq`, `@proved`, `@exit`, `@skip`; `rul test` cho khối `test` (`cl/test.rux`) | các test tự kiểm của `rul test`: một `expect` sai phải cho `FAIL` với đúng dòng và giá trị và mã thoát 1; test trap 72, test `sys_exit(5)`, test có `@exit(5)`, test quá giờ, `--filter`, một test `@proved` có chỉ số không chứng minh được phải bị từ chối | các test tự kiểm qua; `check_rux.sh` qua |
| S3 | Case: đọc khối `# case`, mọi khoá của mục 6.2, `--bless` | với mỗi khoá, một case chuyển từ test cũ, và một bản sửa một byte kỳ vọng phải sai | mỗi tổ hợp file đi kèm của mục 1 có ít nhất một case qua; bảng "sửa một byte thì sai" được ghi vào tài liệu này |
| S4 | Chuyển máy mọi test có file đi kèm thành case, cùng tên, cùng thư mục | | (a) tách khối `# case` ra lại cho đúng byte các file đi kèm cũ, cho cả 731; (b) `rul test` và `check_rux.sh` cùng qua trên cùng compiler; (c) cổng đột biến bên dưới |
| S5 | 180 test chỉ so mã thoát thành khối `test` (và theo T3, chuyển vào module hoặc file test theo chủ đề) | | như S4 (b) và (c); số `expect` được chạy không ít hơn số mã thoát được so |
| S6 | Đổi mọi chỗ khác dùng `tests/rux`: `check_rux_coverage.sh` và `rux-coverage.md` (trỏ tới case có phần `rul`), `check_ruxc_src.sh`, `check_arena.sh`, `check_depth.sh`, `check_proof.sh`, `test_diagnostics.py`, `rux/README.md`, `rux-guide.md`, D-N16 của `rux-modules.md`. 14 tài liệu design nhắc `check_rux.sh` (`git grep`); tài liệu hướng dẫn được sửa, ghi chép lịch sử như `rux-progress.md` giữ nguyên | | toàn bộ danh sách "Full check" của `rux-guide.md` qua, với `rul test` thay `check_rux.sh` |
| S7 | Xoá: `check_rux.sh`, mọi file đi kèm, script chuyển của S0 và S4, `MIGRATION.tsv` | | `find rux/tests/rux -type f` không còn đuôi nào của mục 6.2 trừ `.hand.rul`; không script hay tài liệu hướng dẫn nào còn gọi `check_rux.sh`; Full check qua; số test và case `rul test` chạy không ít hơn 731 |

### 11.1 Cổng đột biến

Cổng (b) chỉ chứng minh hệ mới không báo sai trên compiler đúng. Để chứng minh hệ mới bắt được lỗi như hệ cũ, dùng một bộ đột biến của compiler: khoảng 20 sửa nhỏ, chọn tay, mỗi cái chạm một phần mà test cũ có phủ: đổi một chuỗi thông báo lỗi, bỏ một kiểm tra từ chối (ví dụ R5 thiếu nhánh), đổi một node khi lowering, sai lệch một đơn vị trong kiểm tra chỉ số, bỏ một nghĩa vụ chứng minh, đổi cách link. Với mỗi đột biến: bootstrap, chạy cả `check_rux.sh` và `rul test`, so tập tên test sai. Cổng: tập sai của hệ mới chứa tập sai của hệ cũ, với mọi đột biến. Bộ đột biến được giữ dưới dạng các patch trong thư mục tạm của bước, và kết quả ghi vào tài liệu này; nó bị xoá cùng S7.

### 11.2 Các phần mở rộng (mục 8 đến 10)

Chúng độc lập với việc chuyển test cũ: bắt đầu được sau S2, và không bước nào của S3 đến S7 chờ chúng.

| Bước | Việc | Test đỏ trước | Cổng |
|---|---|---|---|
| X1 | `Gen`, `gen_int`, băng qua stdin, `@cases`, thu nhỏ và `--replay` ở driver | test tự kiểm: một tính chất sai khi `n >= 3` phải được thu về đúng `n = 3`; token `--replay` phải cho lại đúng lỗi; một test `@proved` dùng `gen_int` làm chỉ số phải được kernel chấp nhận | các test tự kiểm qua; cùng seed cho cùng báo cáo hai lần liền |
| X2 | `cap(...)` trên `fn` và `test` | một hàm `cap(NONE)` gọi một hàm thư viện có `sys_write` hai tầng dưới phải bị từ chối, chỉ ra lời gọi đó | mọi chương trình của cây cho cùng byte (mệnh đề chỉ kiểm, không sinh gì) |
| X3 | `io_open`, `io_read`, `io_write`, ... và `Io.sim`, `sim_fail`, `sim_short`, `expect_ok`, `expect_err` | `save retries after EINTR` và `save creates the file when it is missing` của mục 9.2; một lần ghi ngắn phải được `io::write_all_*` ghi tiếp | cùng kết quả dưới `Io.blocking` trên đĩa thật và dưới `Io.sim` cho mọi test I/O không tiêm lỗi. Đi sau Q2 của `error-handling.md` |
| X4 | bộ lập lịch tất định, `@sched` | một test dựa vào thứ tự giữa hai bên gửi phải sai ở ít nhất một lịch trong 50, và token phải cho lại đúng lịch đó; `chan_order_threaded` (chỉ dựa vào thứ tự của từng bên gửi) phải qua mọi lịch | cùng băng cho cùng thứ tự 100 lần liền; chương trình không chạy test cho cùng byte |

### 11.3 Thứ tự với các việc đang chạy

Nhánh master-plan đang sửa `develop` (chứng minh không crash, R7'), và R7' đổi kết quả của 6 test `err_res_*` (`error-handling.md`, bảng ở 2.3.1). Đề xuất: làm S1 đến S3 ngay (chúng chỉ thêm, không đụng test cũ), và chạy S4 khi Q1 của `error-handling.md` đã vào `develop`. Script chuyển của S4 chạy lại được bất cứ lúc nào, nên nếu có thêm test cũ trong lúc chờ thì chỉ cần chạy lại nó.

Seed: chừng nào code của chính compiler (`rux/rx/*.rux`, `rux/rux.rux`) chưa có khối `test`, seed `rux/seed-rux/rux` không cần đổi (bước 4 của "Editing a tool" trong `rux-guide.md`). Thêm test vào nguồn compiler là việc sau S7, cần seed mới.

## 12. Rủi ro

- `rul test` viết bằng Rux, chạy qua `system()` và `fork`/`execv` của thư viện C (`cap FFI`), như mọi lệnh khác của `rul`. Trên Windows driver chưa chạy; nhánh `windows-bootstrap` đang làm phần đó. Cho tới khi xong, `rul test` chỉ chạy trên Linux, như `check_rux.sh` hôm nay.
- Gộp nhiều chương trình cũ thành một file nhiều test (S5) có thể đụng giới hạn 64 region, 16384 item, hoặc trùng tên ở cấp cao nhất. Script chuyển giữ mỗi file cũ thành một file mới trước, gộp là bước làm tay sau đó, có thể không làm.
- Một case lớn: phần `rul` dài nhất là 403 dòng, trung vị 62. Đọc được, nhưng file test dài ra. Nếu khó chịu, T6 cho phương án chỉ giữ hash.
- `@proved` cần kernel chấp nhận chương trình chạy test đã sinh ra, kể cả `main` của nó. Nếu `main` không chứng minh được thì mọi test `@proved` hỏng. Test đỏ của S2 bắt trường hợp này sớm.

- Bộ lập lịch tất định (mục 10) chạm vào phần task và channel của `rux/rt/sys.S`, viết bằng assembly và dùng futex. Thiết kế ở đây dựa trên việc đọc phần đầu của đoạn đó, chưa đọc hết. Nếu việc giữ một quyền chạy duy nhất không làm được sạch trong runtime hiện có, phương án dự phòng là chạy các test `@sched` dưới `Io.evented` với task là `Io.coroutine` (đã chạy trên một thread), với cái giá là chỉ test được code viết theo dạng coroutine.
- `Io.sim` chỉ đáng tin khi nó giống hệ thật ở những điểm mà test dựa vào. Cổng của X3 so hai bên trên mọi test I/O; một chỗ khác nhau là lỗi của sim, phải sửa trước khi dùng tiếp.

## 13. Quyết định (đã duyệt)

Chủ dự án chọn theo đề xuất ở cả 16 mục, ngày 2026-12-27.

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
| T11 | Bộ sinh input: băng lựa chọn (thu nhỏ chung cho mọi kiểu), hay seed và bộ sinh theo kiểu như Blood | băng | thu nhỏ không cần biết kiểu; cùng băng điều khiển được cả thứ tự task (mục 10) |
| T12 | Thay effect khi test: handler theo phạm vi (`provide` của Blood), hay truyền giá trị `Io` khác | truyền `Io` | D1 của `rux-io.md`: không có gì ngầm; handler cần trạng thái ẩn hoặc continuation |
| T13 | Tên mệnh đề quyền theo hàm: `cap(...)` hay `needs(...)` | `cap(...)` | cùng từ và cùng tên quyền với dòng `cap` của chương trình; `effects(...)` đã dùng cho region nên không dùng lại được |
| T14 | `cap(...)` có bắt buộc cho hàm công khai của module thư viện không | không, ở bước đầu | thêm dần cho `stdlib`; có thể bắt buộc sau khi thư viện đã ghi đủ |
| T15 | Code gọi thẳng `sys_*`/`res_*` có nên bị khuyên chuyển sang `io_*` không | có, cho code mới cần test I/O | chỉ `io_*` thay được bằng `Io.sim`; `sys_*` vẫn giữ (E4 của `error-handling.md`) |
| T16 | `@sched` mặc định bao nhiêu lịch | 50, `--sched N` đổi được | đủ để bắt lỗi thứ tự đơn giản mà không làm chậm CI; thu nhỏ cho lịch ngắn nhất |

## 14. Đã làm: S1 đến S3 (2026-12-27)

Trên nhánh `claude/rux-test-impl`, từ `develop` `91e6a0df`. Test cũ không đổi: `check_rux.sh` vẫn qua 731 trên 731.

**S1, compiler.** `rux/rx/tst.rux` là một lượt trên token của mỗi file, ngay sau `base::lex`, gọi ở bốn chỗ đọc file (chương trình, module, part, package). Build thường bỏ khối `test` ở cấp cao nhất. Với `--test`, file gốc được viết lại như mục 5.1: mỗi test thành `fn __rux_test_K`, `expect(C)` thành `if !(C) { return __rux_rt::fail(DÒNG, 0, 0) }`, `expect_eq(A, B)` thành `if __rux_rt::ne(DÒNG, A, B) == 1 { return 1 }`, `entry fn` cũ đổi tên, dòng `cap` có thêm `STDIO`, và thêm `use lib.ruxtest as __rux_rt` cùng một `entry fn main` chạy test số `sys_argv(0)`. Token mới lấy dòng của token mà nó thay, nên mọi thông báo vẫn đúng dòng. `--test-list` in danh sách test; `--test-proved` chỉ giữ test `@proved`. Phần chạy lúc thi hành là `rux/rux/lib/ruxtest.rux`, không có `data` nên được proof kernel chấp nhận. Lỗi mới: `return` trong test, hai test cùng tên, thuộc tính lạ, `expect` không có ngoặc, khối test không đóng.

Cổng S1: `rux/check_test_drop.sh` dịch 460 chương trình và module của cây hai lần, có và không có thêm một khối `test`, và hai đầu ra giống từng byte. Đỏ trước: seed từ chối `test` (`expected a declaration`). Bootstrap stage 2 bằng stage 3.

**S2, `rul test`.** `rux/cl/rtest.rux`. Một chương trình cho mỗi file, một process cho mỗi test trong một thư mục mới, giới hạn 20 giây; báo `ok`, `FAIL` với dòng và hai giá trị, trap, mã thoát, `@exit`, `@skip`; test `@proved` được kernel kiểm rồi chạy lại trong bản build không có kiểm tra chỉ số. `rux/check_rul_test.sh` so toàn bộ báo cáo trên các file mẫu cố tình sai trong `rux/tests/ruxtest/fixtures`.

**S3, case.** `rux/cl/rcase.rux`. Khối `# case` được ghi ra các file trong thư mục tạm, rồi các kiểm tra của `check_rux.sh` chạy đúng thứ tự cũ, mỗi kiểm tra là một lệnh shell dựng từ một mẫu trong `data` (`K_C_T_*`). `--bless` ghi lại `rul`, `ast`, `stderr`, `stdout` và `rl-sha256`. `rux/tests/convert_cases.py` chuyển file đi kèm thành khối `# case`; `--check` kiểm khứ hồi cho cả 731 test (tách khối ra lại cho đúng byte các file cũ). Cổng S3, `rux/check_case_kinds.sh`, trên một bản sao: một test của mỗi tổ hợp trong 29 tổ hợp file đi kèm được chuyển và qua; mỗi dòng kỳ vọng của khối, sửa một byte, làm case hỏng; `--bless` không đổi một case đang đúng và trả lại một dòng bị sửa.

Khác với thiết kế, hoặc chưa làm:

- Cách tìm file: một file trong thư mục được lấy khi có một dòng bắt đầu bằng `test "` hoặc một dòng `# case`; compiler chấp nhận `test` ở mọi cột, nhưng `rul test` chỉ thấy test viết ở đầu dòng. Thư mục `fixtures` và `zigref` bị bỏ qua khi tìm; file được nêu tên thì luôn chạy.
- `-j` chưa có: test chạy lần lượt. Bộ case của 29 tổ hợp chạy trong khoảng 1,5 phút cùng các lần sửa byte.
- `--keep` in thư mục tạm và giữ nó.
- Lặp lại hành vi cũ: `exit` mà không có phần `stdout` thì không được kiểm, như `check_rux.sh` chỉ đọc `NAME.code` khi có `NAME.out`; phần `absent` không thể kiểm bằng cách sửa một byte.
- Điều học được khi viết Rux: `&&` và `||` tính cả hai vế, nên chỉ số phải được che bằng `if` lồng nhau; một hàm nhận nhiều nhất 4 tham số không phải region; `sys_argv(0)` là đối số đầu tiên của người dùng; giá trị trả về của `entry fn main` được ghi ra stdout thành 8 byte, nên chương trình chạy test kết thúc bằng `sys_exit(0)`.

## 15. Đã làm: S4 (2026-12-28)

Cả 731 test của `rux/tests/rux` đã thành case: mỗi file có khối `# case` ở cuối, 1460 file đi kèm đã bị xoá, 12 nguồn Rul viết tay được giữ thành `NAME.hand.rul`. `rul test rux/tests/rux` qua 731 trên 731, trong khoảng 45 giây, chạy lần lượt.

Cổng, chạy trước khi xoá:

- (a) khứ hồi: `convert_cases.py --check` tách khối ra lại cho đúng byte mọi file đi kèm, cả 731 test.
- (b) trên một bản sao đã chuyển, `rul test` qua cả 731, cùng compiler với `check_rux.sh` cũ (731 qua).
- (c) đột biến: chín bản compiler bị sửa một chỗ, mỗi bản được chạy với cả hai hệ. Hệ mới hỏng đúng những test mà hệ cũ hỏng, không thiếu test nào:

| Chỗ sửa | `check_rux.sh` hỏng | `rul test` hỏng |
|---|---|---|
| `Add` lowering thành `Sub` (`low2`, `size`) | 279 | 279 |
| `Add ` lowering thành `Sub ` (`low`, `gen2`) | 25 | 25 |
| thông báo chuyển `f32` | 1 | 1 |
| thông báo hai kiểu cho một tham số kiểu | 9 | 9 |
| thông báo của proof "the value may not fit" | 15 | 15 |
| thông báo của `rulc` về chứng minh chỉ số | 8 | 8 |
| thông báo "unknown function", số hex đọc theo cơ số 15, thông báo `@depth` của verifier | 0 | 0 |

Ba đột biến cuối không bị test nào bắt, ở cả hai hệ: đó là chỗ thiếu của bộ test cũ, không phải của việc chuyển.

Đổi theo: `check_rux.sh` giờ chạy `rul test` trên các case và chỉ in chỗ hỏng, để các script và tài liệu đang gọi nó vẫn dùng được tới S7. `rux/tests/case_part.sh FILE SECTION` in một phần của khối, cho `check_arena.sh` (thông báo mong đợi) và `check_rux_coverage.sh` (đoạn Rul của test). `check_test_drop.sh` đọc khoá `args` trong khối. `check_case_kinds.sh` chọn mỗi tổ hợp khoá và phần một test (32 tổ hợp), tất cả qua. Hướng dẫn `rux-guide.md` nói cách test mới.

Còn lại theo mục 11: S5 (các test chỉ so mã thoát thành khối `test`), S6 (các tài liệu còn nhắc file đi kèm), S7 (xoá `check_rux.sh`, `convert_cases.py`, `check_case_kinds.sh`), và X1 đến X4.

## 16. Đã làm: S5 (2026-12-28)

180 test chỉ so mã thoát (khoá `exit` và phần `stdout` rỗng). 40 cái có thêm một khối `test`, 140 cái vẫn là case với khoá `exit`.

Khác với thiết kế ở mục 7: `entry fn main` của các file này được giữ, không bị thay bằng khối `test`. Lý do:

- 90 trong số đó là chương trình trong `tools/crosskernel/agreement.txt`: `rux --oblig` chạy trên chúng và hai kernel phải cùng nhận. Không có `entry fn` thì `rux` từ chối file ("the program has no `entry fn`"), nên bộ đối chiếu proof sẽ mất 90 chương trình.
- `check_arena.sh` (`own_flow`), `check_proof.sh` (`gen_desc_mutant`) và `check_depth.sh` (`depth_over`) dùng chúng như chương trình.
- 75 cái có phần `rul`, tức là ghim đầu ra của cả chương trình, kể cả `main`.

Nên script `rux/tests/convert_exit.py` (xoá ở S7) làm thế này:

- `main` là `sys_exit(E) return K` và mã không phải trap (63, 70 đến 78): thêm `test "NAME" { expect_eq(E, MÃ) }` (có `@proved` khi case có `proved`). Case mất `exit`, `proved` và `stdout`, và bị bỏ khi không còn gì. 35 file chỉ có mã thoát và 5 file có phần `rul`.
- Còn lại giữ nguyên là case:
  - 33 cái có mã thoát là trap hay vi phạm hợp đồng: `@exit(70)` không nói gì hơn `exit: 70`.
  - 103 cái có `main` nhiều câu (phần lớn là test `io_*`, `coro_*`, `chan_*`): một test chỉ lặp lại thân `main`.
  - 2 cái có phần `absent`.
  - 2 cái đọc tham số (`gen_tconv`): trong một test, `sys_argv(0)` là số thứ tự của test.

Thiết kế cho phép tách từng `return 3` trong `run()` thành `expect` riêng. Đó là việc tay, chưa làm.

Bốn lỗi bị lộ khi chuyển, đều đã sửa. Mỗi lỗi có test đỏ trên compiler trước S5 và xanh sau:

| Lỗi | Sửa | Test |
|---|---|---|
| có sẵn trước S5: trong chương trình có module, offset của một trường (`P.name`) thành `m0_P_name`, tên mà `asm` không biết. Mọi file có `test` đều được build với một module (`lib.ruxtest`) | `base::mod_flat` giữ dấu chấm cho tên struct (`m0_P.name`), như khi không có module | `test_field_offset`, `rec_arr_offset` |
| một test không có chữ ký, nên gọi một hàm có `moves` thì bị báo thiếu `moves` | `own.rux` suy ra `moves` của test và của `main` cũ (`__rux_main0`) như của entry (`tst::test_fn`) | `test_runner_names`, 7 file `arena_*` và `moves_flow` |
| `main` do `--test` thêm vào dùng biến `r` và `k`, trùng với region `r` của file | các tên do `--test` tạo đều bắt đầu bằng `__rux_` | `std_panic_result`, `test_runner_names` |
| test đọc tham số thấy số thứ tự của test | không sửa: ghi vào mục này, file đó vẫn là case | `gen_tconv` |

Cổng:

- `rul test rux/tests/rux` qua 738 trên 738: 731 file trước đó, 2 file test mới, và 5 file vừa có case vừa có test được đếm hai lần.
- Bootstrap: stage 2 bằng stage 3.
- Các script sau đều qua: `check_test_drop` (461 file, không file nào đổi), `check_rul_test`, `check_case_kinds` (32 tổ hợp), `check_rux_coverage`, `check_depth`, `check_rulc_src`, `check_modules`, `check_lines`, `check_cli_rux` (115 giống, 15 không hỗ trợ như trước), `check_arena` (phần tắt luật: 39 trên 39). Phần Lean của `check_arena` hỏng như trước S5.
- Số mã thoát được so không giảm: 40 cái thành `expect_eq`, 140 cái vẫn so bằng `exit`.
- Đột biến: xem bảng dưới. Bộ test trước S5 là `rux/tests/rux` ở commit S4. Bộ test sau S5 là bộ hiện tại. Cả hai chạy với cùng một compiler bị sửa.

| Chỗ sửa | Bộ trước S5 hỏng | Bộ sau S5 hỏng |
|---|---|---|
| `Add` lowering thành `Sub` (`low2`, `size`) | 279 | 285 |
| `Add ` lowering thành `Sub ` (`low`, `gen2`) | 25 | 25 |
| `Mul` lowering thành `Add` (`low2`, `size`) | 167 | 198 |
| `CmpLt` thành `CmpLe` (`gen1`, `gen3`, `low2`) | 252 | 267 |
| thông báo của proof "the value may not fit" | 15 | 15 |
| `base::mod_flat` như trước S5 (`m0_P_name`) | 0 | 2 |
| `tst::test_fn` luôn trả 0 (`moves` của test không được suy ra) | 0 | 8 |

Với mọi đột biến, mọi file mà bộ trước S5 bắt thì bộ sau S5 cũng bắt. Bộ sau bắt thêm vì một file có `test` được build cùng `lib.ruxtest`, và runner đó cũng bị đột biến làm hỏng (ví dụ `Mul` thành `Add` làm `which()` đọc sai số thứ tự của test).

## 17. Đã làm: S6 (2026-12-28)

Không script nào còn đọc file đi kèm của `rux/tests/rux`: `check_arena.sh`, `check_rux_coverage.sh` và `check_test_drop.sh` đã đổi ở S4. `check_rulc_src.sh`, `check_depth.sh`, `check_proof.sh` và `test_diagnostics.py` chỉ dùng chính các file `.rux`, và chúng còn nguyên.

Tài liệu hướng dẫn đã sửa:

- `rux-guide.md`: Full check chạy `rul test rux/tests/rux`, `check_rul_test.sh` và `check_test_drop.sh` thay cho `check_rux.sh`.
- `rux/README.md`: seed mới chỉ được lấy sau một bootstrap mà `rul test rux/tests/rux` qua.
- `rux-modules.md`: D-N18 và D-E15 nói `rul test` thay cho `check_rux.sh`.
- `rux-coverage.md`: đoạn Rul của một test là phần `rul` của khối `# case`, hoặc `NAME.hand.rul`.
- `tooling-plan.md`: `--bless` như của `rul test`, và `rul test` trong nhóm kiểm tra ngôn ngữ.
- Chú thích của `rux/cl/rcase.rux` gọi script cũ là `check_rux.sh` cũ.

Để nguyên:

- Các ghi chép lịch sử, tức là số lần chạy cổng và bảng kết quả trong `rux-proof.md`, `rux-io.md`, `rux-io-v2.md`, `rux-refactor.md`, `master-plan.md` và các tài liệu khác.
- `error-handling.md` và `crash-proof-plan.md`: một nhánh khác đang sửa hai file này, nên đổi ở đây sẽ gây xung đột. Danh sách cổng của chúng nên đổi `check_rux` thành `rul test rux/tests/rux` khi hai nhánh gặp nhau.

Cổng, tức là Full check mới của `rux-guide.md`:

- Bootstrap: stage 2 bằng stage 3.
- `rul test rux/tests/rux`: 738 qua.
- `check_rul_test`, `check_test_drop` (461 file, 0 đổi), `check_rux_coverage`, `check_asm` (15 giống), `check_cli` và `check_cli_rux` (115 giống, 15 không hỗ trợ), `check_vfy`, `check_x64` (291 giống), `check_aarch64` (phần chạy chờ CI), `check_tier0`, `check_tier0_f64` (20 giống), `check_bench` (83 giống, 11 không hỗ trợ), `check_lines`: đều qua.
- Hai cái hỏng không do nhánh này: hai script đó và thư mục `rux/tools` giống hệt `develop` `91e6a0d`.
  - `tools/check_tools.sh`: mặc định gọi `inspect`, `graph`, `trace`, `autotune`, nhưng các công cụ đó không còn trong `rux/tools`. Đã sửa ngày 2026-12-28 (chore plan G1): mặc định là `decompile`.
  - `check_rux_comments.sh`: cần lịch sử git sâu hơn bản clone này.

## 18. Đã làm: S7 (2026-12-28)

Làm trên `develop` `88ccab5f`, đã có S1 đến S6 và các nhánh khác. Đã xoá:

- `rux/check_rux.sh`
- `rux/check_case_kinds.sh`: cổng "sửa một byte kỳ vọng thì case phải sai" của S3, kết quả ở mục 14
- `rux/tests/convert_cases.py`
- `rux/tests/convert_exit.py`

Không có `MIGRATION.tsv`: bước S0 được gộp vào script chuyển của S4.

`rux/tests/rux/zigref/gen.sh` không còn ghi file `.out` hay `.link`. Nó ghi kết quả của Zig vào phần `stdout` của khối `# case` (qua `rux/tests/case_set.sh`, mới), hay vào khoá `link-output` khi case có `link`. Như mục 6.3 đã định. Script này cần Zig 0.14 nên chưa chạy được ở đây. `case_set.sh` thì được thử: ghi lại đúng phần đã đọc bằng `case_part.sh` cho ra file y hệt.

Cổng:

- `find rux/tests/rux -type f` không còn file nào có đuôi của mục 6.2, trừ 12 file `.hand.rul`. Các file khác ngoài `.rux` là nguồn: `mods/old_ext.rxi` (test của D-N17), `zigref/*.zig` và `zigref/gen.sh`.
- Không script, CI hay tài liệu hướng dẫn nào còn gọi `check_rux.sh` hay các script đã xoá. Nhánh `claude/zig-oracle-port` cũng không gọi chúng. Nhưng `check_rux_zig.sh` của nhánh đó còn đọc `.args`, `.pre` và `.nocheck` bên cạnh test, trong khi các file này đã thành khoá `args` và `nocheck` của khối `# case` từ S4.
- Full check của `rux-guide.md`:
  - Bootstrap: stage 2 bằng stage 3.
  - `rul test rux/tests/rux` qua 758, không ít hơn 731.
  - Đều qua: `check_rul_test`, `check_test_drop` (474 file, 0 đổi), `check_rux_coverage`, `check_asm`, `check_cli`, `check_cli_rux`, `check_vfy`, `check_x64`, `check_aarch64` (phần chạy chờ CI), `check_tier0`, `check_tier0_f64`, `check_bench`, `check_rux_comments`, `check_lines`.
  - Chỉ `tools/check_tools.sh` hỏng, như trên `develop` (mục 17).

Còn lại theo mục 11: X1 đến X4 (test theo tính chất, `cap(...)` theo hàm và `Io.sim`, lịch chạy tất định), mỗi cái một bước riêng.
