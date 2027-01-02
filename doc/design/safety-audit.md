# Rà soát: data race và dùng region sau khi giải phóng

Ngày 02/01/2027, nhánh `claude/mp-r2-audit`, trên `claude/master-plan-next` tại `b77c7f90`. x86-64 Linux. Mỗi luật được thử bằng một chương trình cố phá nó, build bằng `ruxc` (bản có chứng minh). Các chương trình nằm ở `rux/tests/rux/audit_*.rux`.

## Kết quả

Tìm được **hai lỗi** cùng loại: chương trình được nhận là đã chứng minh nhưng ghi ra ngoài region. Cả hai đã sửa ngày 02/01/2027 (D-N51, D-N52) trên `claude/master-plan-next`; `develop` còn lỗi cho tới khi được gộp. Ngoài ra chưa phá được luật nào trong các luật đã thử. Tràn số nguyên không thuộc đợt này, xem `overflow.md`.

## 1. Lỗi đã sửa: chỉ số được chứng minh trước khi vế phải chạy

```
arena a: i64 slot 0 min 0 max 8388608
arena b: i64 slot 1 min 0 max 1

fn swap() -> i64 effects(slot 0 owned->owned, slot 1 owned->owned) {
  drop(a)
  move(b, a)        # a giờ dùng bộ đệm 1 phần tử của b
  new(b, 1)
  return 7
}

entry fn main() -> i64 {
  new(a, 8388608)
  new(b, 1)
  if len(a) <= 8000000 { sys_exit(2) }
  a[8000000] = swap()
  return 0
}
```

Trước khi sửa, `ruxc` nhận và chương trình chết vì segmentation fault (exit 139). Có trên `claude/master-plan-next` (`b77c7f90`) và `develop` (`92d38f40`). Test: `audit_bug_rhs_shrink`.

**Vì sao.** Nghĩa vụ `0 <= i < len(a)` được kiểm ở chỗ tính chỉ số, trước vế phải. Trong `.rul`, `RegionStore` đứng sau `Call swap()` và không được kiểm lại. Mã x86-64 không còn kiểm biên lúc chạy (quyết định 29/12/2026), nên không còn lớp nào chặn.

| Dạng câu lệnh | Trước khi sửa |
|---|---|
| `a[i] = f()` | build, segfault |
| `a[i] += f()` | build, segfault |
| `a[i] = 1 + 2 * f()` | build, segfault |
| `r[i] = f()`, `r` là arena parameter trỏ vào `a` | build, segfault |
| `f` gọi tiếp hàm khác mới làm region ngắn lại | build, segfault |
| `f` chỉ `drop` rồi `new` nhỏ hơn (không `move`) | build, ghi quá `len(a)` nhưng còn trong bộ đệm cũ, không thấy gì |
| `let x = a[i] + f()` (đọc trước, gọi sau) | đúng: đọc xảy ra trước lời gọi |
| `sys_write(1, a, 0, n)` với `n` tính từ `f()` | bị từ chối, đúng |
| `if len(a) > i { f(); a[i] = 1 }` | bị từ chối, đúng |

**Đã sửa (D-N51).** Khi vế phải có lời gọi có thể đổi độ dài, phép ghi được chứng minh lại với độ dài mới, kể cả `+=`, arena parameter và field của arena record. Các dạng "segfault" và "ghi quá `len(a)`" ở trên giờ bị từ chối. Test: `audit_bug_rhs_shrink`, `audit_rhs_compound`, `audit_rhs_param`, `audit_rhs_record`, `audit_rhs_trait`; `audit_rhs_ok` và `audit_rhs_pure` là các dạng vẫn được nhận.

Giới hạn: nếu `f` chỉ `grow` thì phép ghi cũng bị từ chối. Viết `let v = f()`, kiểm lại độ dài, rồi ghi.

### Lỗi thứ hai: câu lệnh đứng ngay trước `sys_exit`

Bộ sinh bỏ qua việc "quên độ dài" khi lời gọi được theo ngay bởi `sys_exit(số)` (D-P127), vì không còn gì đọc độ dài đó. Nhưng trong `a[i] = f()` rồi `sys_exit(0)`, phép ghi vẫn nằm giữa lời gọi và `sys_exit`, nên chương trình được nhận và segfault. Đã sửa (D-N52): chỉ bỏ qua khi lời gọi tự nó là một câu lệnh. Test: `audit_rhs_exit`.

### Builtin nhận một khoảng của region

Đối số đứng sau làm region ngắn lại (`swap()` ở vị trí offset, length hoặc index): `sys_read`, `sys_write`, `res_read`, `sys_argv`, `find_byte`, `load_le64`, `a[swap()]`, buffer `ro` của `extern` đều bị từ chối. Khoảng được chứng minh sau mọi đối số. Test: `audit_range_shrink`.

## 2. Dùng region sau khi giải phóng

| Thử | Kết quả | Test |
|---|---|---|
| `drop` trong một nhánh `if`, dùng sau `if` | từ chối | `audit_drop_branch` |
| `drop` trong vòng lặp, lượt sau dùng lại | từ chối | `audit_drop_loop` |
| `drop` hai lần | từ chối | `audit_double_drop` |
| `break` giữa `drop` và `new` | từ chối | `audit_drop_break` |
| `drop(a)` theo tên trong khi arena parameter `r` trỏ vào `a` | từ chối | `audit_drop_alias` |
| Hàm được gọi làm region ngắn lại, người gọi dùng độ dài cũ (một lớp, hai lớp, qua `io_async`) | từ chối | `audit_len_callee`, `audit_len_two_calls`, `audit_len_task` |
| `recv` vào region sau khi đã kiểm độ dài | từ chối | `audit_len_recv` |
| `a[0] = f()` với `f` `drop` hoặc `send` `a` | từ chối | `audit_moved_rhs` |
| Coroutine kiểm độ dài, treo, `main` thu region, coroutine chạy tiếp và ghi | từ chối | `audit_coro_len` |
| `free(a)` rồi ghi theo độ dài cũ, trực tiếp hoặc trong hàm | từ chối | (bản nháp) |

## 3. `lease`

| Thử | Kết quả | Test |
|---|---|---|
| Ghi region đang `lease` qua arena parameter | từ chối | `audit_lease_param` |
| Ghi qua hàm được gọi | từ chối | `audit_lease_callee` |
| `drop`, `grow` trong `lease` | từ chối | `audit_lease_drop` |
| Hàm được gọi `drop` region đang `lease` | từ chối | `audit_lease_callee_drop` |

Một giới hạn, không phải lỗi an toàn: đọc region đang `lease` qua arena parameter trong khối `lease` cũng bị từ chối. Sửa D-N50 (nhánh `claude/mp-r2`) chỉ lấy trạng thái từ mệnh đề `effects`, không từ khối `lease`.

## 4. Data race

Trong các đường đã thử, hai task không bao giờ dùng chung bộ nhớ của một region, nên không viết được data race trên region.

| Thử | Kết quả | Test |
|---|---|---|
| Task (`io_blocking` và `io_threaded`) ghi region cùng tên với người gọi | task thấy region rỗng của riêng nó; region của người gọi không đổi | `audit_task_private` |
| Hai thread cùng tăng một ô một triệu lần (`spawn`, `io_async`, `io_group`) | mỗi thread có bản riêng, ô của `main` vẫn là 0 | (bản nháp) |
| `send` region rồi ghi tiếp vào region ở người gửi | người nhận thấy giá trị lúc gửi | `audit_send_copies` |
| Đưa coroutine handle sang thread | từ chối (`io_coroutine` chỉ chạy trên `Io.evented`) | `audit_coro_thread` |

Điều này khớp với `rux-io.md` mục 23: mỗi thread có bộ đệm region riêng, kênh chép byte dưới khóa.

Một điều dễ gây nhầm, không phải lỗi an toàn: task đọc `len(a)` được 0 dù người gọi đã `new(a, n)`, và chương trình không được báo gì.

## 5. Buffer của người gọi (`--shared`)

Thử bằng tay, không có trong bộ test vì cần chương trình chủ:

- `drop` hoặc `move` một arena `buf_mut`: `vfy` từ chối export.
- `grow` arena `buf_mut` quá độ dài buffer của người gọi (buffer 10 byte, `grow` thêm 1000): lời gọi trả mã 74, không ghi ra ngoài buffer.

## 6. Chưa thử

- `extern` và con trỏ đưa ra ngoài bằng FFI, ngoài trường hợp ở mục 1. Con trỏ được tính lúc đối số được tính; chưa thử trường hợp đối số sau đổi bộ đệm của region mà độ dài vẫn chứng minh được.
- `rux.vio`, hủy task (`io_cancel`), `select`, hàng đợi khi đóng.
- Arena của record, struct `opaque`, tham số `own`, pool (dùng lại handle là lỗi logic, không phải lỗi region).
- Cột và pipeline trên region đã đổi độ dài.
- `aarch64`, Windows, macOS.

Không thấy lỗi ở các mục 2 đến 5 không có nghĩa là không có lỗi. Đây là các thử viết tay, không phải chứng minh.
