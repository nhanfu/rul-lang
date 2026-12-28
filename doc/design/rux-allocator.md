# Bộ cấp phát bộ nhớ và chuỗi dùng chung cho Rux: kế hoạch

Trạng thái: giai đoạn 1 ĐÃ LÀM (mục 13); giai đoạn 2 ĐÃ LÀM (mục 14); giai đoạn 3 chưa làm. Ngày 2026-12-28 chủ dự án quyết `ArrowIPC` sẽ thay `Arena<T>` (`arena-arrow-lanes.md` mục 4): ba mục của giai đoạn 3 hoãn, riêng việc sửa `store.rux` đã làm (`chore-plan.md`, B4). Bản đầu viết trên commit `3f736f07`; bản này sửa trên `1e49849e`, thêm việc dồn kho và lấy chứng minh an toàn bộ nhớ làm kết quả chính.
Các câu hỏi người dùng phải quyết định nằm ở mục 11.
Thứ tự ưu tiên của người dùng: (1) an toàn bộ nhớ, có chứng minh; (2) điều gì quyết định được khi biên dịch thì quyết định khi biên dịch.

Từ dùng trong tài liệu:

- **Vùng nhớ** (`region`): mảng khai báo tĩnh, là nơi duy nhất chứa dữ liệu của Rux.
- **Kho** (`Arena<T>`): một struct nằm trong vùng nhớ, chứa các byte để cấp phát. **Khối**: một đoạn byte của kho. **Bảng của kho**: các mảng nằm trong kho, ghi mỗi chuỗi ở khối nào và dài bao nhiêu. Mỗi chuỗi là một **hàng** của bảng.
- **Vị trí**: số thứ tự của byte đầu một khối. Dồn kho làm vị trí cũ sai.
- **Thẻ** (`Text<T>`): struct nhỏ chỉ chứa số hàng. **Ô giữ thẻ**: chỗ trong vùng nhớ chứa một thẻ, ví dụ `cache[3].name`.
- **Dồn kho** (`compact`): dời các khối đang dùng về đầu kho để chỗ trống thành một đoạn liền.
- **Nhân kiểm chứng**: chương trình `rux/proof/oblig.rux`, kiểm các chứng minh do trình biên dịch `rux/rux.rux` viết ra. Mỗi điều cần chứng minh gọi là một **nghĩa vụ**.
- **vfy**: chương trình `rux/vfy.rux`, kiểm mã trung gian sau khi biên dịch. **Lean**: công cụ chứng minh toán học. Kho mã `lean-proof` dùng nó để chứng minh các luật của nhân là đúng.
- **Bất biến**: điều luôn đúng trước và sau mỗi thao tác của kho. **Test đỏ**: test viết trước và phải thất bại trước khi sửa code.
- **Bản mồi**: bản dịch sẵn của trình biên dịch trong `rux/seed-rux`, dùng để dựng trình biên dịch từ mã nguồn.
- Mã `D-D..`: quyết định đã có trong `rux-data-types-plan.md`. Mã `D-M..`, `D-P..`: trong `rux-proof.md`.

## 1. Tóm tắt

- Kho có kích thước cố định, do chương trình khai báo và truyền vào từng lời gọi. Không có heap ẩn.
- Vị trí của khối chỉ nằm trong bảng của kho. Thẻ chỉ chứa số hàng, nên dồn kho sửa bảng mà không phải đi tìm thẻ.
- Thẻ chỉ được nằm trong vùng nhớ. Hàm chỉ mượn thẻ trong một lời gọi. Vì vậy trình biên dịch biết mọi nơi có thể có thẻ.
- `compact(pool)` là lời gọi do chương trình viết ra. Sau nó, mọi tên thẻ đang mượn đều hết dùng được; dùng lại là lỗi biên dịch.
- An toàn bộ nhớ được chứng minh ở ba lớp: nhân (mỗi truy cập trong giới hạn), trình biên dịch (không có thẻ cũ hay thẻ của kho khác), Lean (các khối rời nhau, dữ liệu còn nguyên).
- Giai đoạn 1 chỉ xong khi có chứng minh Lean cho kho khối cố định. Dồn kho làm ở giai đoạn 2, nhưng thiết kế được chốt trong tài liệu này.
- Còn phải tin: phần cài đặt các luật trong trình biên dịch, và việc mã thư viện khớp với mô hình Lean (mục 7.5).

## 2. Hiện trạng đã đo

Các chương trình thử được dịch bằng `rux/build/rulc` có sẵn trong cây này. Chúng nằm ở thư mục tạm, không đưa vào kho mã.

| Thử, đo ở bản đầu | Kết quả hôm nay |
|---|---|
| Đặt lại kho, cấp khối mới, rồi đọc bằng thẻ cũ | Dịch được, nhân báo `proved 133`, đọc ra dữ liệu của thẻ mới (22 thay vì 11) |
| Sửa trường của thẻ sau khi trả khối | Dịch được, `proved 210`, đọc ra dữ liệu của chuỗi khác |
| `store::give(xs.off, xs.size)` trên một `ArrayList` đang dùng | Dịch được, `proved 150`, hai danh sách dùng chung một khối. **Đã sửa (B4)**: lỗi biên dịch, vị trí chỉ nằm trong `opaque struct Block` |
| Thẻ của kho kiểu A đưa vào kho kiểu B | **Bị từ chối**: "the arguments give two different types for the type parameter" |
| Hai kho cùng kiểu A, dùng lẫn thẻ | Dịch được, `proved 86` |
| Hàm `worker` gọi hàm đọc một struct có tham số kiểu trong vùng nhớ | Dịch được, `proved 45`, chạy thì dừng với mã 71 |
| Chặn biên một trường, gọi một hàm, rồi dùng lại trường đó làm chỉ số | Bị từ chối (D-D68). Chép trường vào `let` trước khi gọi thì chứng minh được |
| `rulc --shared` với chỉ số không có chặn biên | Dịch được, không báo gì: `rulc` bỏ qua nhân khi có `--shared` |
| Kho 64 khối, mỗi khối 1024 byte, có danh sách khối trống | Nhân chấp nhận cả module (`proved 146`) và chương trình dùng nó (`proved 268`) |

| Thử, đo thêm cho bản này | Kết quả hôm nay |
|---|---|
| `compact` viết bằng Rux, bảng 1024 khối, kho 65536 byte | `proved 294`, chạy đúng trên một kho có khối trống ở đầu |
| Như trên, bỏ bước ghi lại khối nào thuộc hàng nào | **Vẫn `proved 285`**: nhân không thấy lỗi này |
| Như trên, bỏ phép kiểm "đích không nằm sau nguồn" | **Bị nhân từ chối** ở chỉ số đích và nguồn |
| Chép lên phía sau (dùng khi chuỗi lớn thêm) | `proved 96`, chạy đúng |
| Vòng lặp chép viết `data[d + i] = data[a + i]` | **Bị từ chối**. Có lẽ do bộ sinh chỉ thử tối đa 13 sự kiện mỗi lần (D-M14); chưa xác nhận nguyên nhân |
| Biến cục bộ kiểu `Text<Names>`; hàm trả về `Text<Names>` | **Đã bị từ chối** sẵn |
| `free` một vùng nhớ chứa thẻ | **Đã bị từ chối** sẵn |
| Biến cục bộ là struct có trường `Text<Names>` | Dịch được, `proved 59`: phải thêm luật (D-A19) |

Dòng thứ hai là lý do cần Lean: nhân chỉ biết chỉ số có nằm trong kho hay không, không biết bảng có trỏ đúng chuỗi hay không.

Giới hạn sẵn có mà kế hoạch phải theo:

- Một hàm có tham số kiểu nhận tối đa 3 tham số. Mỗi struct chỉ có một tham số kiểu.
- Độ dài mảng là số viết trực tiếp, tối đa 65536 phần tử. Tổng các vùng nhớ kiểu này tối đa 8 MB.
- Một chương trình có tối đa 4096 nghĩa vụ. Nhân có trần 4000 dòng (D-P50) và hiện có 3997 dòng.

## 3. Zig làm thế nào

Đọc từ Zig 0.17.1, thư mục `/opt/zig/lib/std`.

| Hành vi của Zig | Chỗ đọc | Quyết định của Rux |
|---|---|---|
| Người gọi đưa bộ đệm vào, không có heap ẩn | `heap/FixedBufferAllocator.zig:11` | D-A2 |
| Cấp phát là đẩy một con trỏ cuối; hết chỗ thì trả `null` | `heap/FixedBufferAllocator.zig:62` | D-A2, D-A13 |
| Khối cuối cùng được nới, co hoặc trả tại chỗ | `heap/FixedBufferAllocator.zig:58, 74, 114` | D-A8 |
| Trả khối không nằm cuối thì không có tác dụng | `heap/ArenaAllocator.zig:2-4, 620-623` | Khác Zig: D-A7 |
| Khối cùng cỡ được trả rồi dùng lại | `heap/memory_pool.zig:113, 127` | D-A7 |
| `resize` hứa không dời khối; `remap` được phép dời và trả địa chỉ mới | `mem/Allocator.zig:332, 362-370` | D-A8 |
| Danh sách lớn lên: thử `remap`, không được thì cấp mới, chép, trả cũ, ghi địa chỉ mới vào danh sách | `array_list.zig:466-490` | D-A8 |
| `reset` trả tất cả một lần | `heap/ArenaAllocator.zig:112`, `heap/FixedBufferAllocator.zig:226` | Khác Zig: D-A21 |
| Không có hàm dồn kho | đã tìm trong `heap/` và `mem/` | Khác Zig: D-A17 |

Zig không dồn được là vì địa chỉ khối nằm rải trong các slice của người dùng, và không ai có danh sách các slice đó. Rux giữ vị trí trong bảng của kho, nên có danh sách.

**Zig không bảo đảm những điều sau, còn Rux sẽ bảo đảm:**

| Lỗi | Zig 0.17.1 | Rux theo kế hoạch này |
|---|---|---|
| Dùng slice cũ sau khi danh sách lớn lên | Chỉ có chú thích: "An invalidated pointer may point either to valid or freed memory" (`array_list.zig:27-30`) | Người dùng không giữ được vị trí (D-A18) |
| Slice cũ sau khi `realloc` | Nhánh cấp mới ghi rác vào khối cũ (`mem/Allocator.zig:459`); nhánh `remap` thì không (`:451`). Không nhánh nào chặn việc dùng slice cũ | Như trên |
| Slice cũ sau `reset` của kho | `reset` chỉ đặt lại con trỏ cuối; lần cấp sau trả đúng các byte đó cho người khác | Không có `reset` khi còn thẻ sống (D-A21) |
| Trả hai lần cùng một khối của `memory_pool` | Không kiểm; khối vào danh sách trống hai lần (`memory_pool.zig:127-129`) | Lỗi biên dịch, hoặc không có tác dụng vì thẻ đã rỗng (D-A7) |
| Trả khối cho kho khác | `memory_pool.zig:126` ghi yêu cầu trong chú thích. `FixedBufferAllocator` dùng `assert` (`:123`), và `assert` bị bỏ ở chế độ tối ưu tốc độ | Lỗi biên dịch (D-A4) |
| Cấm danh sách dời khi còn con trỏ | `lockPointers` phải tự gọi, kiểm lúc chạy, và không kiểm ở chế độ tối ưu (`debug.zig:1851-1897`) | Không cần: không có con trỏ |

Zig có hai bộ cấp phát để tìm lỗi: `debug_allocator.zig` và `SafeAllocator.zig`. Chúng báo trả hai lần và giảm khả năng dùng lại địa chỉ.
Tài liệu của `SafeAllocator` chỉ hứa phần lớn lần ghi sau khi trả bị phát hiện. Đó là phát hiện lúc chạy, không phải chứng minh.

## 4. Các quyết định

Số quyết định cũ được giữ. Bốn quyết định cũ đã bị thay:

- **D-A1** ("không dồn bộ nhớ, vì Rux không có danh sách các thẻ đang sống"): thay bằng D-A17. D-A18 và D-A19 tạo ra danh sách đó.
- **D-A3** (số khối và độ dài nằm trong thẻ): thay bằng D-A18.
- **D-A9** (`reset` với hiệu ứng `clears T`) và **D-A10** (số đếm lần đặt lại): thay bằng D-A21.

### Kho và thẻ

- **D-A2. Kho có kích thước cố định, do chương trình khai báo và được truyền vào mỗi lời gọi.** Ví dụ `region pool: Arena<Names>`.
  - Lý do: người đọc thấy ngay bộ nhớ lấy từ đâu. Giới hạn là hằng số nên nhân chứng minh được. Lựa chọn khác: vùng nhớ lớn dần như `stdlib/zig/store.rux`. Khi đó mỗi lần đọc phải so với độ dài lúc chạy.
  - Ví dụ hệ quả: kho đầy thì `push` trả -1, không tự xin thêm bộ nhớ của hệ điều hành.
- **D-A4. Kho được nhận biết bằng kiểu `T`, và mỗi kiểu chỉ có một kho.** Struct `Arena` được khai báo với từ `unique`.
  - Luật: chỉ được có một `region` kiểu `Arena<Names>` trong cả chương trình. Không được viết `len` cho nó, và không được đặt nó làm trường của struct khác.
  - Lý do: trình biên dịch đã từ chối hai kiểu khác nhau (mục 2). Luật này đóng nốt trường hợp hai kho cùng kiểu. Lựa chọn khác: ghi số của kho vào thẻ và so lúc chạy. Điều này quyết định được khi biên dịch, nên không làm vậy.
  - Ví dụ hệ quả: cần hai kho thì viết `Arena<Names>` và `Arena<Notes>`.
- **D-A5. Thêm struct kín: `opaque struct`.** Ngoài module khai báo, không được đọc hay ghi trường và không được viết giá trị cho nó.
  - Lý do: hôm nay mọi trường đều công khai, nên ai cũng tạo được thẻ giả. Mọi quyết định sau dựa vào luật này. Lựa chọn khác: kiểm tra số thế hệ ở mỗi lần truy cập. Cách đó tốn thời gian chạy và không chặn được thẻ giả có đúng số thế hệ.
  - Ví dụ hệ quả: `let b = cache[0].name.row` ở ngoài module `arena` là lỗi biên dịch.
- **D-A6. Mỗi hàng có đúng một ô giữ thẻ.** Thẻ không chép được. Muốn đổi chỗ thì dùng `arena::swap`, muốn thêm một bản thì dùng `arena::copy` (chép dữ liệu sang hàng mới).
  - Lý do: hai ô cùng giữ một hàng thì trả ở ô này làm ô kia đọc nhầm. Đây là giả thiết chính của chứng minh Lean. Lựa chọn khác: đếm số ô cùng giữ một hàng. Tốn thêm bộ nhớ và phải cập nhật ở mỗi lần chép.
  - Ví dụ hệ quả: `cache[0].name = cache[1].name` bị từ chối, như hôm nay (D-D65).
- **D-A7. Trả khối bằng tham số `own`, và ô giữ thẻ bị làm rỗng tại chỗ.** Ví dụ `fn drop<T>(p: Arena<T>, own s: Text<T>)`.
  - Lý do: `own` cho trình biên dịch biết hàm lấy mất thẻ. Làm rỗng tại chỗ thì không còn số hàng cũ ở đâu cả.
  - Luật: truyền vào `own` được một ô trong vùng nhớ, hoặc một tham số `own` khác. Tham số chỉ mượn thì không. Sau đó tên tham số `own` không dùng được nữa.
  - Lựa chọn khác: ghi rác vào khối đã trả như Zig. Không cần, vì không còn thẻ nào đọc được khối đó.
  - Ví dụ hệ quả: `arena::drop(pool, cache[i].name)` rồi `arena::at(pool, cache[i].name, 0)` là hợp lệ và trả -1, vì ô rỗng là một chuỗi rỗng bình thường.
- **D-A8. Khi chuỗi lớn lên, thư viện chỉ sửa bảng.** Thứ tự làm: khối còn chỗ thì dùng tiếp; khối nằm cuối kho thì nới tại chỗ; nếu không thì lấy khối mới gấp đôi, chép, trả khối cũ, rồi ghi khối mới vào hàng.
  - Lý do: `ArrayList` của Zig làm đúng như vậy. Thẻ không đổi vì nó chỉ chứa số hàng. Lựa chọn khác: `let t2 = grow(t)`, tức lấy thẻ cũ và trả thẻ mới. Hàm có tham số kiểu không trả được thẻ, và cách này không dùng được trong vòng lặp.
  - Ví dụ hệ quả: thêm 1000 byte trong một vòng lặp chạy được dù chuỗi đổi khối nhiều lần. Không cấp được khối mới thì chuỗi còn nguyên.
- **D-A11. Không có thẻ cho một phần của khối.** Hàm cần một phần chuỗi thì nhận thẻ cùng vị trí đầu và cuối trong chuỗi.
  - Lý do: hai thẻ cùng trỏ vào một khối sẽ phá D-A6. Zig cho cắt slice tự do và để người viết tự lo. Lựa chọn khác: thẻ chỉ đọc có thời hạn. Nó cần luật thời hạn mà D-D3 đã hoãn.
  - Ví dụ hệ quả: muốn giữ riêng 5 byte đầu của một tên thì phải chép 5 byte đó sang một thẻ khác.

### Chứng minh, thư viện, luồng

- **D-A12. Giới hạn được nêu bằng hằng số, giữ trong `let`, và không thêm luật cho nhân.** Hàm đọc một số từ bảng, chép vào `let`, chặn biên, rồi mới dùng làm chỉ số.
  - Lý do: sự kiện về một trường mất sau mỗi lời gọi (D-D68), còn `let` thì giữ được. Nhân chỉ còn 3 dòng dưới trần. Lựa chọn khác: khai báo khoảng giá trị cho trường. Bỏ được phép so lúc chạy nhưng thêm điều phải tin. Để ở giai đoạn 3.
  - Ví dụ hệ quả: `requires i <= 63` với khối 64 byte được chấp nhận; đổi thành `i <= 64` thì nhân từ chối.
- **D-A13. Hết chỗ là một kết quả bình thường: hàm trả -1 và không đổi gì.** Hàm không tự dồn kho.
  - Lý do: kho đầy hay không phụ thuộc dữ liệu. Tự dồn sẽ trái yêu cầu của người dùng. Lựa chọn khác: dừng chương trình. Khi đó một tệp quá lớn làm mất cả phần đã xử lý. Ví dụ hệ quả: `push` trả -1 thì chương trình có thể gọi `compact(pool)` rồi thử lại.
  - Đề xuất thay đổi (2026-12-28, chưa làm, `error-handling.md` mục 12, giai đoạn Q9): `push`, `copy`, `reserve` trả `SysResult`, `Ok(độ dài mới)` hoặc `Err(ENOMEM)` thay cho -1, nên bên gọi buộc phải xem kết quả (R1, R7') và viết được `let n = try arena::push(pool, name, c)`. Trạng thái của kho khi `Err` vẫn như D-A13: không đổi gì, không tự dồn. Kèm dạng `push_fit` có `requires` về chỗ trống, không trả lỗi, cho chỗ nào chương trình chứng minh được là đủ chỗ.
- **D-A14. Kho thuộc về một luồng.** `worker` và `coro` không được chạm tới kho hay thẻ, kể cả qua hàm khác.
  - Lý do: hôm nay `worker` gọi hàm đọc kho vẫn dịch được rồi dừng với mã 71. Mảng thường thì bị từ chối khi biên dịch, và kho phải giống như vậy. Lựa chọn khác: thao tác nguyên tử như `ArenaAllocator` của Zig. Cách đó không ngăn hai luồng cùng ghi một chuỗi. Ví dụ hệ quả: muốn đưa một tên cho `worker` thì chép các byte qua một kênh.
- **D-A15. Thư viện `--shared` chỉ trả số và dữ liệu đã chép.** Không trả thẻ, không nhận bộ đệm ghi được của người gọi.
  - Lý do: mã C nằm ngoài trình biên dịch, nên không luật nào ở đây áp dụng được cho nó. Lựa chọn khác: trả một số đại diện cho thẻ và kiểm lúc chạy. Để ở giai đoạn 3, chỉ khi có người cần. Ví dụ hệ quả: thư viện xuất `name_len(id)` và `name_at(id, i)`, mỗi lần trả một số.
- **D-A16. Module mới là `stdlib/rux/arena.rux`, và `store.rux` giữ nguyên.**
  - Lý do: 13 module trong `stdlib/zig` dùng `store.rux` (D-D30). Đổi nó ngay sẽ động tới nhiều kết quả đã chốt. Lựa chọn khác: xây kho mới trên `store`. Khi đó không phân biệt được kho bằng kiểu. Ví dụ hệ quả: lỗi `store::give` ở mục 2 vẫn còn sau giai đoạn 1. Xem câu hỏi 5.

### Dồn kho

- **D-A17. Có dồn kho, và chỉ chạy khi chương trình gọi (thay D-A1).** `arena::compact(pool)` trả số byte vừa gộp được vào đoạn trống ở cuối kho.
  - Lý do: không dồn thì kho còn 10000 byte trống vẫn có thể không cấp được khối 8192 byte. Gọi tường minh thì người đọc thấy chỗ nào tốn thời gian và chỗ nào thẻ đang mượn hết hiệu lực. Lựa chọn khác: tự dồn khi `push` hết chỗ. Khi đó mọi lời gọi `push` đều có thể dời dữ liệu, trái yêu cầu của người dùng.
  - Ví dụ hệ quả: không hàm nào khác trong module `arena` gọi `compact`. D-A20 làm cho điều này được kiểm khi biên dịch.
- **D-A18. Vị trí chỉ nằm trong bảng của kho; thẻ chỉ chứa số hàng (thay D-A3).** `opaque struct Text<T> { row: i64, tag: [T; 1] }`. Số 0 là thẻ rỗng.
  - Lý do: dồn kho chỉ phải sửa bảng. Vùng nhớ mới bằng 0 nên thẻ mới hợp lệ mà không cần khởi tạo. Lựa chọn khác: để vị trí trong thẻ, và trình biên dịch sinh vòng lặp đi sửa mọi ô giữ thẻ khi dồn. Đọc nhanh hơn, nhưng vòng lặp đó nằm trong phần phải tin và mô hình Lean không thấy nó.
  - Cái giá: ở giai đoạn 2, mỗi lần đọc một byte phải đọc bảng ba lần (độ dài, số khối, vị trí khối). Chưa đo thời gian.
  - Ví dụ hệ quả: sau khi dồn, `cache[3].name` vẫn chứa số hàng 7, còn hàng 7 đã chỉ tới vị trí mới.
- **D-A19. Thẻ chỉ được nằm trong vùng nhớ; hàm chỉ mượn thẻ trong thời gian một lời gọi.** Đây là cách trình biên dịch biết mọi thẻ đang sống của một kho: chúng là các trường kiểu `Text<T>` của các vùng nhớ đã khai báo.
  - Lý do: tập các ô này hữu hạn và đọc được từ khai báo. Biến cục bộ thì sống chết theo dòng chạy, và quên trả sẽ làm mất hàng. Lựa chọn khác: cho biến cục bộ giữ thẻ và theo dõi việc chuyển. Cần thêm luật cho nhánh, vòng lặp và `return` sớm.
  - Ví dụ hệ quả: chuỗi tạm phải khai báo `region tmp: Text<Names>`.

  Trình biên dịch kiểm từng trường hợp như sau:

  | Nơi có thẻ | Quyết định | Kiểm gì |
  |---|---|---|
  | Vùng nhớ `region tmp: Text<Names>` | Cho phép, được ghi trong bảng | Struct kín; không `free`, `new`, `grow` (có sẵn) |
  | Trường của struct trong vùng nhớ, `cache[i].name` | Cho phép, được ghi trong bảng | Như trên; không gán cả struct (có sẵn) |
  | Tham số mượn `s: Text<Names>` | Cho phép tới hết lời gọi | Hết dùng được sau lời gọi có `moves Names` (D-A20) |
  | Tham số `own s: Text<Names>` | Cho phép tới khi bị lấy | Như trên, và hết dùng được sau khi truyền cho `own` |
  | Biến cục bộ kiểu thẻ, giá trị trả về | Cấm | Có sẵn |
  | Biến cục bộ, tham số hay giá trị trả về là struct **chứa** thẻ | Cấm | Mới: tìm trường kiểu kín ở mọi độ sâu |
  | `worker`, `coro`, hàm xuất ra của `--shared` | Cấm | Mới (D-A14, D-A15) |

- **D-A20. Hiệu ứng `moves T` viết ở chữ ký hàm.** `fn compact<T>(p: Arena<T>) -> i64 moves T`.
  - Luật 1: hàm nào gọi tới hàm có `moves Names`, dù qua nhiều tầng, thì phải tự khai `moves Names`. Thiếu là lỗi biên dịch, và thông báo nêu tên hàm bên dưới. Riêng `entry fn` không cần khai, vì không hàm nào gọi nó.
  - Luật 2: sau một lời gọi có `moves Names`, mọi tham số kiểu `Text<Names>` của hàm hiện tại hết dùng được. Trong nhánh `if`, một nhánh gọi là đủ. Trong vòng lặp, luật tính cả lần lặp sau.
  - Luật 3: trong một lời gọi, không được vừa mượn thẻ `Names` vừa có đối số gọi hàm `moves Names`.
  - Muốn dùng tiếp thì đi lại từ vùng nhớ: `cache[i].name` là một lần mượn mới, và bảng đã có vị trí mới.
  - Lý do: đây là yêu cầu "sau `compact` mọi thẻ cũ bị từ chối". Với D-A18, dùng tên cũ thật ra vẫn đọc đúng; vẫn cấm để an toàn không dựa vào riêng bảng, và để sau này thư viện được phép giữ vị trí trong lúc mượn. Lựa chọn khác: trình biên dịch tự suy ra và không bắt viết. Người đọc khi đó không thấy hàm nào dời dữ liệu.
  - Ví dụ hệ quả: hàm nhận `s`, gọi `compact(pool)`, rồi gọi `arena::at(pool, s, 0)` là lỗi biên dịch tại dòng cuối.
- **D-A21. Không có hàm đặt lại kho (thay D-A9 và D-A10).** Muốn kho trống thì `drop` từng ô giữ thẻ rồi gọi `compact`.
  - Lý do: đặt lại khi còn ô giữ thẻ sẽ để lại số hàng cũ. Chặn nó cần số đếm và một phép so ở mỗi lần đọc. Lựa chọn khác: trình biên dịch sinh vòng lặp xóa mọi ô giữ thẻ. Nhanh cho người viết, nhưng thêm mã sinh ra phải tin.
  - Ví dụ hệ quả: xóa 8 nhân viên là 16 lần `drop`. Chậm hơn `reset` của Zig.
- **D-A22. Các khối nằm liền nhau từ đầu kho, và `compact` trượt chúng xuống.** Bảng khối ghi vị trí, sức chứa và hàng sở hữu; hàng 0 là khối trống. Sức chứa là bội của 64.
  - Cách cấp: lấy ở cuối kho; hết thì tìm khối trống đầu tiên đủ lớn; không có thì trả -1.
  - Cách dồn: đi qua các khối theo thứ tự. Khối trống thì bỏ. Khối đang dùng thì chép xuống ngay sau khối đã dồn trước đó, rồi ghi số khối mới vào hàng của nó. Không cần bộ nhớ phụ, và không thất bại vì thiếu chỗ.
  - Lý do: khối nằm liền nhau thì "các khối rời nhau" đúng do cách xếp. Đích không bao giờ nằm sau nguồn, nên chép từ byte thấp lên là đúng dù hai đoạn chồng nhau. Lựa chọn khác: danh sách trống riêng cho từng cỡ. Cấp nhanh hơn, nhưng thêm bất biến "không khối nào vào danh sách hai lần".
  - Cái giá: một lần dồn chép tối đa 65536 byte; một lần cấp có thể tìm qua 1024 khối. Chưa đo.
  - Ví dụ hệ quả: khối `[trống 128][A 128][B 64]` thành `[A 128][B 64]`, đoạn trống cuối kho dài thêm 128 byte.
- **D-A23. Mức phân mảnh đọc được bằng ba hàm, và không phải là điều kiện an toàn.** `free_bytes(pool)`, `largest_free(pool)`, `free_blocks(pool)`.
  - Lý do: ba số nguyên này đủ để chương trình tự đặt ngưỡng. Dồn ở bất kỳ lúc nào cũng đúng: định lý ở mục 7.4 không có điều kiện về phân mảnh. Lựa chọn khác: entropy của các cỡ khối trống. Nó cần hàm logarit và không trả lời trực tiếp câu hỏi "khối n byte có cấp được không".
  - Ví dụ hệ quả: `if arena::largest_free(pool) * 2 < arena::free_bytes(pool) { arena::compact(pool) }`.
- **D-A24. Phép kiểm không thể sai mà vẫn sai thì dừng chương trình với một mã riêng, không trả -1.**
  - Lý do: ví dụ số khối đọc từ bảng nằm ngoài 0 đến 1023 nghĩa là thư viện có lỗi. Trả -1 sẽ giấu lỗi đó thành "hết chỗ". Lựa chọn khác: bỏ phép kiểm. Nhân sẽ từ chối, vì nó không biết khoảng giá trị của bảng.
  - Ví dụ hệ quả: số khối 5000 đọc từ bảng làm chương trình dừng ngay. Một số khối sai nhưng vẫn trong khoảng thì phép kiểm này không thấy; điều đó thuộc về chứng minh Lean.
- **D-A25. Chứng minh Lean là điều kiện hoàn thành của giai đoạn 1 và 2, không phải việc làm thêm.**
  - Lý do: đây là ưu tiên số một của người dùng, và mục 2 cho thấy nhân không thấy lỗi trong bảng. Lựa chọn khác: chỉ test ngẫu nhiên như bản đầu. Test không phủ mọi thứ tự thao tác.
  - Ví dụ hệ quả: thư viện chạy đúng mọi test nhưng thiếu định lý thì giai đoạn chưa xong.

Chương trình của người dùng sau giai đoạn 2 sẽ có dạng:

```
use rux.arena { Arena, Text }

struct Names { x: i64 }
struct Employee { id: i64, name: Text<Names>, role: Text<Names> }

region pool: Arena<Names>
region cache: Employee len 8

fn tidy() -> i64 moves Names {
  if arena::largest_free(pool) * 2 < arena::free_bytes(pool) {
    return arena::compact(pool)
  }
  return 0
}
```

## 5. Mọi trường hợp dùng thẻ cũ hoặc thẻ lạ

"Có sẵn" nghĩa là trình biên dịch hôm nay đã từ chối, đã thử. "Mới" nghĩa là phải thêm luật.

| Số | Trường hợp | Từ chối khi biên dịch? | Cách xử lý |
|---|---|---|---|
| 1 | Dùng tham số `own` sau khi trả, kể cả trong nhánh hay vòng lặp | Được | Mới (D-A7) |
| 2 | Trả một thẻ mà hàm chỉ được mượn | Được | Mới (D-A7) |
| 3 | Dùng tham số thẻ sau `compact`, trực tiếp hoặc qua hàm khác | Được | Mới (D-A20) |
| 4 | `compact` nằm trong đối số của lời gọi đang mượn thẻ | Được | Mới (D-A20, luật 3) |
| 5 | Hàm dời dữ liệu mà không khai `moves` | Được | Mới (D-A20, luật 1) |
| 6 | Giữ thẻ trong biến cục bộ qua `compact` | Được | Một phần có sẵn, một phần mới (D-A19) |
| 7 | Dùng `cache[i].name` sau `compact` | Không cần từ chối | Đây là lần mượn mới; bảng đã có vị trí mới |
| 8 | Dùng `cache[i].name` sau khi trả `cache[j].name` | **Không**: `i` và `j` chỉ biết lúc chạy | Ô rỗng, đọc ra -1 nhờ phép so độ dài vốn phải có |
| 9 | Tự viết, sửa hoặc chép số hàng | Được | Mới: struct kín (D-A5) |
| 10 | Đưa thẻ cho kho khác kiểu | Được | Có sẵn |
| 11 | Hai kho cùng kiểu | Được | Mới (D-A4) |
| 12 | Truyền cùng một tham số hai lần, có một lần là `own` | Được | Mới (D-A7) |
| 13 | Truyền `cache[i].name` cho `own` và `cache[j].name` cho tham số mượn, với `i = j` | **Không** | Cả hai là cùng một ô; ô rỗng sau khi trả, đọc ra -1 |
| 14 | `worker` hoặc `coro` dùng kho | Được | Mới (D-A14) |
| 15 | Mã của chính module `arena` dùng vị trí cũ | **Không** | Mô hình Lean nói mã phải làm gì; việc mã khớp mô hình phải tin (mục 7.5) |

## 6. Các kiểm tra còn lại lúc chạy và lý do

| Kiểm tra | Giai đoạn | Vì sao không quyết định được khi biên dịch |
|---|---|---|
| Kho còn chỗ không | 1 | Phụ thuộc dữ liệu |
| `i < len` khi đọc | 1 | Độ dài do dữ liệu quyết định; cũng xử lý trường hợp 8 và 13 |
| Số hàng, số khối, vị trí và sức chứa đọc từ bảng nằm trong khoảng của chúng | 1, 2 | Lean chứng minh chúng luôn đúng, nhưng nhân không dùng được kết quả của Lean. Giai đoạn 3 có thể bỏ |
| Độ dài đọc từ bảng nằm trong 0..1024 | 1 | Như dòng trên: nhân không giữ sự kiện nào về số đọc từ bảng. Sai thì dừng với mã 61 (D-A24) |
| Ô có đang rỗng không (số hàng bằng 0) | 1 | Ô rỗng là một chuỗi rỗng hợp lệ (D-A7), và chỉ dữ liệu lúc chạy cho biết ô nào rỗng |
| Khối còn đủ sức chứa, có nằm cuối kho không | 2 | Phụ thuộc thứ tự các lời gọi |
| Trong `compact`: đích không nằm sau nguồn, khối nằm trọn trong kho | 2 | Như dòng thứ ba. Kiểm một lần mỗi khối, không kiểm ở từng byte |

Không có kiểm tra nào ngoài bảng này. Khi viết code mà cần thêm, phải ghi vào bảng kèm lý do trước.

## 7. Chứng minh an toàn bộ nhớ

Đây là kết quả chính của kế hoạch.

### 7.1. Điều được khẳng định

Với mọi chương trình mà trình biên dịch và nhân chấp nhận, và với mọi thứ tự gọi `push`, `at`, `len`, `clear`, `copy`, `eq`, `swap`, `drop`, `compact`:

1. Không có lần đọc hay ghi nào nằm ngoài vùng nhớ. **Lớp: nhân.**
2. Không có thẻ giả, thẻ đã trả, thẻ mượn từ trước `compact`, hay thẻ của kho khác được dùng. **Lớp: trình biên dịch.**
3. Mỗi byte đọc hay ghi qua một thẻ nằm trong khối của đúng thẻ đó. Thao tác trên thẻ này không đổi chuỗi của thẻ khác. `compact` không đổi chuỗi nào. **Lớp: Lean.**

Điều 3 dùng điều 2 làm giả thiết, và áp dụng cho mã thư viện với điều kiện mã khớp mô hình. Mục 7.5 liệt kê phần phải tin. Mỗi câu nói "đã chứng minh" phải nêu lớp của nó.

### 7.2. Lớp nhân: mỗi truy cập trong giới hạn

Không thêm luật cho nhân và không có loại nghĩa vụ mới. Cột cuối cho biết đã thử hay chưa.

| Trong `compact` | Bộ sinh phải viết ra | Nhân dùng gì để chứng minh | Đã thử |
|---|---|---|---|
| Chỉ số nguồn `x` | `0 <= x`, `x <= 65535` | bất biến `g <= x`, điều kiện `x < e`, `e <= 65536` | có |
| Chỉ số đích `x - g` | `0 <= x - g`, `x - g <= 65535` | bất biến `g <= x`, `0 <= g`, `x < e` | có |
| Bất biến của vòng lặp chép | đúng lúc vào, và còn đúng sau mỗi lần lặp | phép kiểm của khối trước vòng lặp | có |
| Chỉ số bảng khối và bảng hàng | hai cận cho mỗi chỉ số | `requires` của hàm con và phép kiểm số hàng | có |
| `requires` tại mỗi lời gọi, `ensures` tại mỗi `return` | một nghĩa vụ cho mỗi điều kiện | sự kiện tại chỗ gọi | có |
| Phép cộng, trừ không tràn số | toán hạng nằm trong 2^24 | các chặn biên ở trên | có |

Dạng vòng lặp chép đã được nhân chấp nhận, với `a` là vị trí cũ, `g` là khoảng cách dời xuống, `e` là vị trí ngay sau khối:

```
  var x = a
  while x < e @bound(65536) invariant g <= x && x <= 65536 {
    p.data[x - g] = p.data[x]
    x += 1
  }
```

Dạng này được chấp nhận, còn dạng `data[d + i] = data[a + i]` thì không (mục 2). Không có phép kiểm nào ở từng byte.

Nếu bộ sinh không viết được nghĩa vụ cho một chương trình, hoặc khi dùng `--shared` hay `--no-kernel`, `rulc` không chạy nhân và giữ các phép kiểm lúc chạy.
Khi đó truy cập sai giới hạn làm chương trình dừng với mã 71, chứ không được chứng minh là không xảy ra. Vì vậy mỗi test chạy có tệp `.proved`.

**"Không hai khối nào chồng nhau" không phải là nghĩa vụ của nhân.** Nó nói về mọi cặp hàng trong bảng, mà nhân không giữ sự kiện nào về số đọc từ bảng.
Phần nhân kiểm được là đích không nằm sau nguồn của cùng một khối (`0 <= g`). Phần giữa các khối do Lean chứng minh.

### 7.3. Lớp trình biên dịch: một thẻ, một chủ, một kho

Các luật cần có: `opaque`, `unique`, `own`, `moves`, cấm biến cục bộ chứa thẻ, cấm `worker` và `coro`. Chúng quyết định được chỉ bằng đọc chương trình, không cần chạy.
Từ các luật này suy ra ba giả thiết mà Lean dùng:

- Số hàng chỉ do module `arena` ghi, nên chương trình của người dùng là một dãy thao tác của kho, không có gì khác.
- Mọi ô giữ thẻ của một kho nằm trong vùng nhớ, và ban đầu đều rỗng.
- Kho nhận được là kho duy nhất của kiểu đó.

Nhân và vfy không thấy các luật này, vì mọi thẻ và mọi kho nằm trong cùng một vùng nhớ. Mỗi luật có test từ chối và một bản trình biên dịch cố ý tắt luật đó (mục 9).

### 7.4. Lớp Lean: các bất biến của kho

**Đã có gì.** Tệp `RulSem.lean` có mô hình L0: số 64 bit, vùng nhớ cỡ cố định, `if`, `while`, lời gọi hàm, `requires`, `ensures`. L0 không có byte, struct, tham số kiểu, hay khái niệm cấp phát.
`RulSem/Sound.lean` và `RulSem/Kernel/` chứng minh các luật của nhân. `RulSem/OpFacts.lean` chứng minh các sự kiện của bộ sinh. `RulSem/CallEns.lean` nói về `ensures` sau lời gọi. Không tệp nào nói về ai sở hữu một khối.

**Cần thêm gì.** Một mô hình riêng của kho, không xây trên L0, trong `RulSem/Arena/`:

- Trạng thái gồm: bộ nhớ (hàm từ vị trí sang byte), danh sách khối (hàng sở hữu và sức chứa), độ dài của mỗi hàng, và số hàng trong mỗi ô giữ thẻ.
- Kiểu `Op` liệt kê các thao tác ở mục 7.1, và hàm `step` nói mỗi thao tác đổi trạng thái ra sao. Hàm này chạy được, nên dùng làm mô hình cho test ngẫu nhiên.
- `text w h`: chuỗi byte mà ô `h` đang giữ trong trạng thái `w`.

Các định lý của **giai đoạn 1**, tệp `Model.lean` và `Fixed.lean`:

| Tên | Phát biểu |
|---|---|
| `fixed_init` | Kho toàn số 0 thỏa bất biến |
| `fixed_step` | Mỗi thao tác giữ bất biến |
| `fixed_run` | Bất biến đúng sau mọi dãy thao tác |
| `fixed_disjoint` | Hai khối khác nhau không có byte chung |
| `fixed_partition` | Mỗi khối hoặc trống và không ô nào giữ, hoặc được đúng một ô giữ |
| `fixed_in_block` | Mọi byte đọc hay ghi qua một ô nằm trong khối của ô đó, và vị trí nhỏ hơn 65536 |
| `fixed_frame` | Thao tác trên một ô không đổi `text` của các ô khác |
| `fixed_push_text` | `push` thành công thì chuỗi dài thêm đúng byte đó; thất bại thì trạng thái không đổi |
| `fixed_drop_text` | Sau `drop`, ô đó là chuỗi rỗng và khối của nó trống |
| `two_holders_false` | Phản ví dụ: nếu hai ô giữ một hàng thì `fixed_frame` sai. Cho thấy D-A6 là cần thiết |

Các định lý của **giai đoạn 2**, tệp `Seg.lean` và `Compact.lean`:

| Tên | Phát biểu |
|---|---|
| `seg_disjoint`, `seg_partition` | Các khối rời nhau; khối trống, khối đang dùng và đoạn cuối phủ kín kho, không chồng nhau |
| `seg_row_unique` | Mỗi hàng sống có đúng một khối, và mỗi khối đang dùng có đúng một hàng |
| `seg_step`, `seg_run` | Mọi thao tác, kể cả `compact`, giữ bất biến. Không có điều kiện về phân mảnh |
| `seg_in_block`, `seg_frame`, `seg_push_text`, `seg_drop_text` | Như giai đoạn 1, kể cả khi `push` phải đổi khối |
| `slide_spec` | Vòng lặp chép xuống cho đúng nội dung cũ, dù hai đoạn chồng nhau |
| `compact_below` | Dồn các khối sau không đụng tới phần đã dồn |
| `compact_read` | Dãy (hàng, sức chứa, nội dung) của các khối đang dùng không đổi sau `compact` |
| `compact_text` | Với mọi ô giữ thẻ, `text` trước và sau `compact` bằng nhau; ô không bị sửa |
| `compact_free` | Sau `compact` không còn khối trống ở giữa; đoạn cuối dài bằng tổng chỗ trống cũ |
| `compact_alloc` | Sau `compact`, cấp n byte (làm tròn lên bội của 64) thành công khi và chỉ khi tổng chỗ trống đủ |
| `slide_up_false` | Phản ví dụ: nếu đích nằm sau nguồn thì vòng lặp này làm hỏng dữ liệu. Cho thấy phép kiểm `0 <= g` là cần thiết |

Đã viết thử `slide_spec`, `compact_below` và `compact_read` ở thư mục tạm: 84 dòng, Lean 4.37.0 chấp nhận, không dùng `sorry` (từ của Lean để bỏ qua một chứng minh). Phần dồn của bản thử:

```
def compact (m : Mem) : Nat → Nat → List Seg → Mem × List Seg
  | _, _, [] => (m, [])
  | a, d, s :: t =>
    if s.row = 0 then compact m (a + s.cap) d t
    else
      let r := compact (slide m a (a - d) s.cap) (a + s.cap) (d + s.cap) t
      (r.1, s :: r.2)

theorem compact_read (l : List Seg) : ∀ (m : Mem) (a d : Nat), d ≤ a →
    live (compact m a d l).1 d (compact m a d l).2 = live m a l
```

**Cỡ ước lượng**, chưa kiểm chứng: giai đoạn 1 khoảng 300 đến 500 dòng, giai đoạn 2 thêm 500 đến 900 dòng. Để so sánh, cả `lean-proof` hiện có 3314 dòng, và `OpFacts.lean` có 353 dòng.

### 7.5. Phần phải tin

| Phải tin | Sai thì sao | Bằng chứng thay cho chứng minh |
|---|---|---|
| Các luật ở mục 7.3 được cài đúng trong `rux.rux` | Có thể dùng thẻ cũ hoặc thẻ lạ: đọc nhầm chuỗi khác, vẫn trong vùng nhớ | Test từ chối; bản trình biên dịch tắt từng luật |
| `arena.rux` làm đúng như `step` của Lean | Như trên | Test ngẫu nhiên chạy cùng dãy thao tác trên thư viện và trên `step`, so mọi chuỗi sau mỗi bước |
| Bộ sinh tính đúng vị trí của trường (D-D52, D-D69) và viết đủ nghĩa vụ | Vị trí sai: ghi nhầm trường khác. Thiếu nghĩa vụ: có thể ra ngoài giới hạn | Test ngẫu nhiên đã có |
| Mã của nhân khớp với các luật đã chứng minh trong Lean | Chứng minh sai được chấp nhận | `lean-proof/L1.md` ghi rõ đây là chép tay |
| vfy, phần sinh mã máy, và Lean | Ngoài phạm vi kế hoạch này | Các cổng đã có |

Nối mã thư viện với mô hình bằng một định lý là việc lớn: phải thêm byte và cách xếp struct vào L0 rồi chép mã thư viện vào đó. Xem câu hỏi 6.

Câu được phép nói sau giai đoạn 2: "nhân chứng minh không đọc ghi ngoài vùng nhớ; trình biên dịch từ chối thẻ cũ; Lean chứng minh thuật toán của kho giữ nguyên dữ liệu".
Không được nói: "mã thư viện đã được chứng minh trong Lean".

## 8. Bốn điểm yếu được giải thế nào

- (1) Vị trí cũ vẫn được nhân chấp nhận. **Cách giải:** D-A18: vị trí không ra khỏi bảng. D-A20: thẻ mượn hết hiệu lực sau `compact`. **Còn lại:** Trường hợp 8, 13, 15.
- (2) Giới hạn thay đổi lúc chạy, nhân mất sự kiện. **Cách giải:** D-A2 và D-A12: giới hạn là hằng số, giữ trong `let`. **Còn lại:** Vài phép so ở mỗi lần truy cập.
- (3) Không theo dõi ai sở hữu một phần của kho. **Cách giải:** D-A6, D-A11, D-A19; định lý `fixed_partition` và `seg_row_unique`. **Còn lại:** Mã thư viện khớp mô hình.
- (4) Luồng và `--shared`. **Cách giải:** D-A14 và D-A15. **Còn lại:** `rulc --shared` không chạy nhân (câu hỏi 3).

## 9. Các giai đoạn

Mỗi bước đi theo thứ tự: test đỏ, sửa, chạy các cổng. Bước làm hỏng một test cũ thì dừng, và nguyên nhân được ghi vào tài liệu này.

### Giai đoạn 1: khối cố định, có chứng minh an toàn, chưa dồn

Kho có 64 khối, mỗi khối 1024 byte (câu hỏi 1). Hàng số `r` luôn dùng khối số `r`, nên bảng chỉ có độ dài và cờ đang dùng. Các hàm là `push`, `at`, `len`, `clear`, `copy`, `eq`, `swap`, `drop`.
`clear` giữ khối và đặt độ dài về 0.

Thứ tự:

1. **Test đỏ** ở hai bảng dưới, và các phát biểu định lý trong Lean, mỗi cái để `sorry`. Cổng Lean phải đỏ vì còn `sorry`.
2. **Lean**: chứng minh mọi định lý của giai đoạn 1. Làm trước thư viện, để lỗi thiết kế lộ ra trên mô hình.
3. **Trình biên dịch**: `opaque`, `unique`, `own`, cấm biến cục bộ chứa thẻ, cấm `worker` và `coro`.
4. **Thư viện**: `stdlib/rux/arena.rux`, theo sát hàm `step`, rồi test ngẫu nhiên so với `step`.
5. **Ví dụ**: `Employee` trong `examples/employee/staff/page.rux` dùng `Text` (câu hỏi 4).

Test chạy, đỏ hôm nay vì chưa có module `rux.arena`. Mỗi test có tệp `.proved`, để chắc rằng nhân thật sự chấp nhận (D-D47):

| Test | Kiểm |
|---|---|
| `arena_text_rw` | ghi rồi đọc lại 1024 byte; byte thứ 1025 nhận -1 |
| `arena_text_region` | thẻ trong `region cache: Emp len 8`, chỉ số là biến |
| `arena_block_reuse` | khối đã trả được dùng lại; ô đã trả đọc ra -1 |
| `arena_full` | lần cấp thứ 65 trả -1 và không chuỗi nào đổi |
| `arena_two_brands` | hai kho khác kiểu không ảnh hưởng nhau |
| `arena_push_loop` | thêm byte trong vòng lặp |
| `arena_swap` | đổi hai ô; `drop` một ô không ảnh hưởng ô kia |

Test phải bị từ chối:

| Test | Phải bị từ chối vì |
|---|---|
| `err_opaque_read`, `err_opaque_write`, `err_opaque_literal` | đọc, ghi, tự viết thẻ ngoài module |
| `err_arena_same_brand`, `err_arena_len`, `err_arena_field` | hai kho cùng kiểu; mảng các kho; kho làm trường của struct |
| `err_arena_worker` | `worker` gọi hàm đọc kho |
| `err_holder_local`, `err_holder_param` | biến cục bộ, tham số là struct chứa thẻ |
| `err_own_use_after`, `err_own_branch`, `err_own_loop` | dùng tham số `own` sau `drop`: thẳng, qua nhánh, qua vòng lặp |
| `err_own_borrowed`, `err_own_twice` | trả thẻ chỉ mượn; một tham số hai lần trong lời gọi có `own` |

Bốn test giữ luật cũ, đã xanh hôm nay: `err_arena_brand_mix`, `err_text_local`, `err_text_return`, `err_text_region_free`.

**Xong khi**: mọi test xanh; mọi định lý của giai đoạn 1 không còn `sorry`; mỗi luật mới có một bản trình biên dịch tắt luật đó và bản này làm test tương ứng thất bại; test ngẫu nhiên không thấy khác biệt.

### Giai đoạn 2: chuỗi lớn thêm và dồn kho

- **Lean trước**: các định lý của giai đoạn 2 ở mục 7.4, bắt đầu bằng `sorry` như trên.
- **Trình biên dịch**: hiệu ứng `moves T` với ba luật của D-A20.
- **Thư viện**: bảng hàng và bảng khối, mỗi bảng 1024 mục; lớn thêm theo D-A8; `compact`; ba hàm đo phân mảnh. Các bảng chiếm khoảng 40 KB cho kho 64 KB.

| Test đỏ | Kiểm |
|---|---|
| `arena_grow_last`, `arena_grow_move` | khối cuối nới tại chỗ; khối ở giữa được chép, dữ liệu còn đủ |
| `arena_grow_full` | không cấp được thì trả -1, chuỗi còn nguyên |
| `arena_append_self` | nối một chuỗi vào chính nó, qua một lần đổi khối |
| `arena_split_compact` | chỗ trống bị chia nhỏ: `push` trả -1; sau `compact` thì được |
| `arena_compact_data` | mọi chuỗi giữ nguyên sau khi dồn, kể cả khi nguồn và đích chồng nhau |
| `arena_compact_twice`, `arena_compact_none`, `arena_compact_all` | dồn hai lần; kho không có khối trống; kho không còn chuỗi nào |
| `arena_measure` | ba số đo đúng trước và sau khi dồn |
| `err_compact_use`, `err_compact_call` | dùng thẻ mượn sau `compact`: gọi thẳng, gọi qua hàm sâu hai tầng |
| `err_compact_branch`, `err_compact_loop` | `compact` trong một nhánh; trong vòng lặp mà lần lặp sau dùng thẻ |
| `err_compact_arg`, `err_moves_missing` | `compact` nằm trong đối số của lời gọi đang mượn thẻ; hàm gọi tới `compact` mà không khai `moves` |

Thêm ba bản thư viện cố ý sai: không ghi lại khối nào thuộc hàng nào; chép thiếu byte cuối; dời khối mà quên một khối trống. Bản thứ nhất đã biết là nhân chấp nhận (mục 2), nên test ngẫu nhiên phải bắt được cả ba.

**Xong khi**: như giai đoạn 1, cho các test và định lý của giai đoạn 2.

### Giai đoạn 3: tùy chọn, mỗi mục cần được duyệt riêng

| Mục | Thay đổi | Test đỏ |
|---|---|---|
| Khoảng giá trị cho trường, bỏ phép so khi đọc bảng | trình biên dịch; định lý mới trong Lean | `ok_field_range`, `bad_field_range` |
| Nối mã thư viện với mô hình (câu hỏi 6) | thêm byte và struct vào L0 | định lý `arena_refines` |
| Số đại diện cho bên C | thư viện, theo cách của `stdlib/slab.rux` | `ticket_stale`, `ticket_other_thread` |
| Chuyển `store.rux` sang struct kín. **ĐÃ LÀM** (B4 của `chore-plan.md`): `Block` giữ một khối, `Rows` giữ bảng nhiều khối; mọi lần đọc ghi được so với khối | thư viện | `err_store_give` |

Nhân, vfy và các phần sau nó không đổi ở cả hai giai đoạn. Bản mồi cũng không đổi, miễn là `rux.rux` và các module nó dùng không dùng cú pháp mới.

## 10. Các cổng kiểm tra

Chạy sau mỗi bước. Trước bước đầu tiên, chạy một lần và ghi số liệu làm mốc.

| Cổng | Lệnh | Yêu cầu |
|---|---|---|
| Lean (mới) | `lake build` trong `lean-proof` | dựng được; mỗi định lý ở mục 7.4 có `#print axioms`, và kết quả không có `sorryAx` |
| arena (mới) | `rux/check_arena.sh`, viết ở giai đoạn 1 | thư viện và `step` cho cùng kết quả; các bản thư viện cố ý sai bị bắt |
| bootstrap | `sh rux/bootstrap.sh` | bản dựng lần 2 và lần 3 giống nhau |
| attack | `bash rux/tests/attack/run.sh < /dev/null` và `bash rux/tests/attack_div/run.sh < /dev/null` | chạy riêng; chỉ `refuse_ffitrust_01_memsetlen` được phép thất bại |
| check_proof | `sh rux/check_proof.sh` | 0 thất bại; chạy bootstrap trước |
| check_vfy, check_x64, check_cli, check_m7 | `sh rux/check_vfy.sh`, và tương tự | như mốc |
| check_rux | `sh rux/check_rux.sh` | 0 thất bại mới; `verr_kernel_mask1` là lỗi đã biết, báo riêng |
| check_modules | `rux/check_modules.sh` | như mốc, thêm module `arena` |
| check_employee, shared | `sh rux/check_employee.sh`, `bash rux/tests/shared/run.sh` | tất cả qua, kết quả mong đợi không đổi |

Trong lúc chứng minh dở, cổng Lean đỏ là bình thường; mọi cổng khác phải xanh ở mỗi commit.
Không sửa kết quả mong đợi cũ để cho qua một cổng. Chương trình không dùng cú pháp mới phải cho ra mã giống hệt từng byte.

## 11. Câu hỏi người dùng phải quyết định

1. **Cỡ kho?** Đề xuất: 64 KB cho cả hai giai đoạn; giai đoạn 1 chia thành 64 khối, mỗi khối 1024 byte. Một tên 1000 byte vừa một khối. Cái giá: ở giai đoạn 1 một tên 10 byte cũng chiếm 1024 byte. Rux chưa có tham số kiểu là số, nên cỡ nằm trong module.
2. **Có thêm bốn từ `opaque`, `unique`, `own`, `moves` vào ngôn ngữ không?** Đề xuất: có. Thiếu `opaque`, `unique` hoặc `own` thì giả thiết của chứng minh Lean không còn đúng. Thiếu `moves` thì không từ chối được thẻ mượn từ trước `compact`. Tên các từ có thể đổi.
3. **Có cho `rulc --shared` chạy nhân kiểm chứng không?** Đề xuất: có, làm thành một việc riêng trước khi thư viện `--shared` nào dùng kho. Hôm nay nó bỏ qua nhân mà không báo.
4. **Có đổi ví dụ nhân viên sang `Text` ngay ở giai đoạn 1 không?** Đề xuất: có, làm bước cuối, giữ giới hạn 1000 và 500 byte. Đó là phép thử thật duy nhất cho yêu cầu ban đầu.
5. **Khi nào sửa `store.rux`?** Đề xuất: sau giai đoạn 2. Từ nay đến đó, lỗi `store::give` ở mục 2 vẫn còn, và 13 module dùng nó không có bảo đảm của kế hoạch này.
6. **Có cần chứng minh mã thư viện khớp với mô hình Lean không?** Đề xuất: có, nhưng sau giai đoạn 2, khi mã đã ổn định. Trước đó mã thư viện nằm trong phần phải tin và được kiểm bằng test ngẫu nhiên. Nếu bạn muốn nó là điều kiện của giai đoạn 1, giai đoạn 1 sẽ lớn hơn nhiều, vì L0 chưa có byte và struct.

## 12. Điều chưa kiểm chứng

- Chưa chạy cổng nào ở mục 10, vì không đổi code. Chưa thử luật mới nào của trình biên dịch, và chưa ước lượng số dòng cần thêm.
- `compact` mới chỉ được thử trên một kho ba khối, và chưa có test ngẫu nhiên. Chưa thử cả module giai đoạn 2, nên chưa biết tổng số nghĩa vụ so với trần 4096.
- Bản thử kho khối cố định của bản đầu dùng danh sách khối trống và để số khối trong thẻ. Bản theo D-A18 chưa được thử.
- Trong Lean chỉ có `slide_spec`, `compact_below` và `compact_read` đã được chứng minh, ở thư mục tạm. Các định lý khác mới có phát biểu bằng lời; phát biểu có thể phải sửa khi chứng minh. Bản thử dùng số tự nhiên không giới hạn, nên không nói gì về tràn số; phần đó do nhân lo.
- Chưa đo tốc độ: ba lần đọc bảng cho mỗi byte, tìm khối trống, và một lần dồn. Chưa thử đổi ví dụ nhân viên. Chỉ thử trên Linux x86_64.

## 13. Kết quả giai đoạn 1

Mọi quyết định của giai đoạn 1 được làm như đã viết. `moves` thuộc giai đoạn 2 (mục 9) nên chưa có trong ngôn ngữ.

| Phần | Ở đâu |
|---|---|
| Luật của trình biên dịch | các hàm `rx::ow_*` trong `rux/rux.rux`. Mọi lỗi đi qua `rx::ow_fail(luật, ...)`, nên tắt được từng luật |
| Thư viện | `stdlib/rux/arena.rux`, nhân chấp nhận cả module (`proved 368`) |
| Lean | `lean-proof/RulSem/Arena/Model.lean` và `Fixed.lean`: mười định lý ở mục 7.4 và năm định lý thêm (`fixed_reads`, `fixed_writes`, `fixed_clear_text`, `fixed_copy_text`, `fixed_swap_text`), không còn `sorry` |
| So thư viện với `step` | `rux/check_arena.sh`, chương trình `rux/tests/arena/drive.rux` và `lake exe arena_step` |
| Ví dụ | `examples/employee/staff/page.rux` |

`check_arena.sh` cần kho mã `lean-proof` ở `~/projects/lean-proof`, hoặc ở nơi ghi trong biến `LEAN_PROOF`.

Các điều cụ thể hơn bản kế hoạch, không đổi quyết định nào:

- `opaque` và `unique` chỉ đứng trước struct có tham số kiểu. Struct khác có thể nằm trong vùng nhớ thô, nơi luật của trường không đủ để giữ kín. Test `err_opaque_plain`.
- `own` chỉ đứng trước tham số có kiểu là struct có đối số kiểu. Test `err_own_type`.
- Không được gán cho một tham số giữ thẻ. Trước thay đổi này `s = t` dịch được: nó cho phép trả một thẻ chỉ mượn qua một tên `own`, trái với D-A7. Test `err_own_assign`.
- Luật cấm `worker` và `coro` đi theo lời gọi qua hàm khác, bảng hàm và trait.

Giới hạn đã đo:

- Bộ sinh nghĩa vụ mất khoảng 3,6 giây cho module `arena` và 4,3 giây cho `staff/page.rux`. Dựng ví dụ nhân viên mất 10 giây thay vì 0,8 giây. Lý do: bộ sinh thử nhiều tập con của các sự kiện; nhân chỉ mất 14 ms.
- In 20000 nhân viên (tệp 10 MB) mất 1,43 giây thay vì 0,87 giây, vì `at` kiểm lại số hàng và độ dài ở mỗi byte. Kết quả in ra giống nhau từng byte.
- Nhân chấp nhận mọi module của ví dụ nhân viên, nhưng bộ sinh không viết được nghĩa vụ cho tệp chính `employee.rux` (dòng 81, vùng `words` khai báo trong khối `data`). Điều này có từ trước. Tệp chính giữ kiểm tra lúc chạy.
- Chỉ thử trên Linux x86_64.

## 14. Kết quả giai đoạn 2

Mọi quyết định của giai đoạn 2 được làm như đã viết (D-A8, D-A17 đến D-A20, D-A22 đến D-A24).

| Phần | Ở đâu |
|---|---|
| Hiệu ứng `moves` | `rux/rux.rux`: các hàm `rx::ow_*`. Ba luật đi qua `rx::ow_fail` với tên `OW_MOVED`, `OW_ARG`, `OW_MISS`, nên tắt được từng luật |
| Thư viện | `stdlib/rux/arena.rux`: bảng hàng và bảng khối 1024 mục, lớn thêm theo D-A8, `compact`, `free_bytes`, `largest_free`, `free_blocks`; nhân chấp nhận cả module |
| Lean | `lean-proof/RulSem/Arena/Seg.lean` và `Compact.lean`, không còn `sorry`; `lake exe arena_seg` chạy mô hình |
| So thư viện với mô hình | `rux/check_arena_grow.sh`, chương trình `rux/tests/arena/grow_drive.rux`: 35 bản thư viện cố ý sai, cả 35 bị bắt, trong đó có ba bản kế hoạch yêu cầu |
| Luật của trình biên dịch | `rux/check_arena.sh`: các định lý Lean và 15 luật tắt từng cái (39 test thất bại đúng như phải) |

Các điều cụ thể hơn bản kế hoạch, không đổi quyết định nào:

- Giới hạn của giai đoạn 2 thay giới hạn của giai đoạn 1, nên kết quả mong đợi của ba test của giai đoạn 1 đổi, đã được người dùng duyệt: `arena_text_rw` (byte 1025 được nhận), `arena_full` (khối thứ 1025 bị từ chối, thay cho khối thứ 65), `arena_push_loop` (lần thêm thứ hai đủ 1000 byte, chuỗi dài 2000).
- Thư viện giai đoạn 1 không còn, nên `check_arena.sh` không còn so với `arena_step`; `drive.rux`, `ops.awk` và `wrong.txt` được bỏ, phần so với mô hình nằm trong `check_arena_grow.sh`.
- Bản "không ghi lại khối nào thuộc hàng nào" được bắt bởi phép kiểm của chính thư viện (dừng với mã 61) ở hàm `grow`, và bởi so với mô hình ở hàm `compact`.
- `err_moves_type` (`moves` đứng trước kiểu không có) là lỗi khai báo thường, không đi qua `rx::ow_fail`, nên không nằm trong danh sách luật tắt được.
