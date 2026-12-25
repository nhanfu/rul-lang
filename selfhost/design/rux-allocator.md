# Bộ cấp phát bộ nhớ và chuỗi dùng chung cho Rux: kế hoạch

Trạng thái: ĐỀ XUẤT, chưa viết code. Viết trên commit `3f736f07`. Các câu hỏi người dùng phải quyết định nằm ở mục 11.

Từ dùng trong tài liệu:

- **Vùng nhớ** (`region`): mảng khai báo tĩnh, là nơi duy nhất chứa dữ liệu của Rux.
- **Kho** (`Arena<T>`): một struct nằm trong vùng nhớ, chứa các byte để cấp phát. **Khối**: một đoạn byte của kho.
- **Thẻ** (`Text<T>`): struct nhỏ cho biết chuỗi nằm ở khối nào và dài bao nhiêu. Thẻ không chứa byte của chuỗi.
- **Nhân kiểm chứng**: chương trình `selfhost/proof/oblig.rux`, kiểm các chứng minh do trình biên dịch `selfhost/rux.rux` viết ra. Mỗi điều cần chứng minh gọi là một **nghĩa vụ**.
- **vfy**: chương trình `selfhost/vfy.rux`, kiểm mã trung gian sau khi biên dịch.
- **Lean**: công cụ chứng minh toán học. Kho mã `lean-proof` dùng nó để chứng minh các luật của nhân là đúng.
- **Bản mồi**: bản dịch sẵn của trình biên dịch trong `selfhost/seed-rux`, dùng để dựng trình biên dịch từ mã nguồn.
- **Test đỏ**: test viết trước và phải thất bại trước khi sửa code.
- Mã `D-D..`, `D-P..`, `D-N..`, `D-R..`: quyết định đã có trong `rux-data-types-plan.md`, `rux-proof.md`, `rux-modules.md`, `rux-refactor.md`.

## 1. Tóm tắt

- Không dồn bộ nhớ, không có heap ẩn. Kho có kích thước cố định và được truyền vào từng lời gọi, như Zig.
- Mỗi khối có đúng một thẻ. Thẻ không sao chép được, không tự tạo được và mang kiểu của kho. Vì vậy phần lớn lỗi dùng thẻ cũ thành lỗi biên dịch.
- Thư viện ghi thẳng khối mới vào chính thẻ đó khi chuỗi lớn lên. Không có thẻ cũ để dùng nhầm.
- Giai đoạn 1 và 2 không cần kiểm tra thế hệ lúc chạy, và không đổi nhân kiểm chứng, vfy hay bản mồi.
- Trình biên dịch phải thêm vài luật. Không có chúng thì thư viện vẫn chạy, nhưng người dùng có thể phá nó, và nhân vẫn báo "đã chứng minh".

## 2. Hiện trạng đã đo

Các chương trình thử được dịch bằng `selfhost/build/rulc` có sẵn trong cây này. Chúng nằm ở thư mục tạm, không đưa vào kho mã.

| Thử | Kết quả hôm nay |
|---|---|
| Đặt lại kho, cấp khối mới, rồi đọc bằng thẻ cũ | Dịch được, nhân báo `proved 133`, đọc ra dữ liệu của thẻ mới (22 thay vì 11) |
| Sửa trường của thẻ sau khi trả khối | Dịch được, `proved 210`, đọc ra dữ liệu của chuỗi khác |
| `store::give(xs.off, xs.size)` trên một `ArrayList` đang dùng | Dịch được, `proved 150`, hai danh sách dùng chung một khối |
| Thẻ của kho kiểu A đưa vào kho kiểu B | **Bị từ chối**: "the arguments give two different types for the type parameter" |
| Hai kho cùng kiểu A, dùng lẫn thẻ | Dịch được, `proved 86` |
| Dùng struct chứa thẻ sau khi struct đã bị chuyển đi | **Bị từ chối**: "use of a record value that was moved" |
| Chuyển đi trong vòng lặp một struct khai báo ngoài vòng lặp | **Bị từ chối** |
| Trong vòng lặp, truyền trường thẻ của struct ngoài vòng lặp cho hàm sửa nó | Dịch được và đúng: hàm sửa thẻ tại chỗ (D-D65) |
| Gán cả struct vào phần tử của vùng nhớ, hoặc lấy ra | **Bị từ chối**; chỉ truy cập được từng trường |
| Hàm `worker` gọi hàm đọc một struct có tham số kiểu trong vùng nhớ | Dịch được, `proved 45`, chạy thì dừng với mã 71 |
| Như trên, với một mảng thường | **Bị từ chối** khi biên dịch |
| `requires` trên trường của thẻ | Chứng minh được |
| `ensures` trên trường của thẻ | Dịch được, nhưng nơi gọi không nhận được sự kiện nào |
| Chặn biên một trường, gọi một hàm, rồi dùng lại trường đó làm chỉ số | Bị từ chối: sự kiện mất sau lời gọi (D-D68) |
| Như trên, nhưng chép trường vào `let` trước khi gọi | Chứng minh được |
| `rulc --shared` với chỉ số không có chặn biên | Dịch được, không báo gì: `rulc` bỏ qua nhân khi có `--shared` |

Bản thử của giai đoạn 1 cũng đã chạy: kho 64 khối, mỗi khối 1024 byte, có danh sách khối trống, thẻ nằm trong `cache: Emp len 8`.
Nhân chấp nhận riêng module đó (`proved 146`) và cả chương trình dùng nó (`proved 268`). Khối đã trả được dùng lại đúng, và thẻ cũ đọc ra -1.
Vậy phần thư viện của giai đoạn 1 viết được bằng trình biên dịch hiện tại.

Giới hạn sẵn có mà kế hoạch phải theo:

- Một hàm có tham số kiểu nhận tối đa 3 tham số. Mỗi struct chỉ có một tham số kiểu.
- Độ dài mảng là số viết trực tiếp, tối đa 65536 phần tử.
- Chương trình có tối đa 16 vùng nhớ kiểu này, tổng cộng 1048576 từ 8 byte (8 MB).
- Một chương trình có tối đa 4096 nghĩa vụ.
- Nhân có trần 4000 dòng (D-P50) và hiện có 3997 dòng.

## 3. Zig làm thế nào

Đọc từ Zig 0.14.1, thư mục `/usr/lib/zig0.14/lib/std`.

| Hành vi của Zig | Chỗ đọc | Quyết định của Rux |
|---|---|---|
| Người gọi đưa bộ đệm vào, không có heap ẩn | `FixedBufferAllocator.zig:11` | D-A2 |
| Cấp phát là đẩy một con trỏ cuối; hết chỗ thì trả `null` | `FixedBufferAllocator.zig:62` | D-A2, D-A13 |
| Khối cuối cùng được nới, co hoặc trả tại chỗ (`isLastAllocation`) | `FixedBufferAllocator.zig:58, 74, 114` | D-A8 |
| Trả khối không nằm cuối thì không có tác dụng | `arena_allocator.zig:7-9, 244` | Khác Zig: D-A7 |
| Khối cùng cỡ được trả vào danh sách trống rồi dùng lại | `memory_pool.zig`, `create` và `destroy` | D-A7 |
| Danh sách lớn lên: thử nới tại chỗ, không được thì cấp mới, chép, trả cũ, ghi địa chỉ mới vào chính danh sách | `array_list.zig:456` | D-A8 |
| Slice cũ hết hiệu lực chỉ là quy ước trong chú thích | `array_list.zig:36-39` | Khác Zig: D-A5, D-A6 |
| Khi trả, bộ nhớ bị ghi đè bằng giá trị rác để lộ lỗi | `mem/Allocator.zig:411` | Không cần: D-A7 |
| `reset` trả tất cả một lần | `arena_allocator.zig:96`, `FixedBufferAllocator.zig:145` | D-A9 |
| Không dồn bộ nhớ | không có hàm nào làm việc này trong các tệp trên | D-A1 |
| An toàn đa luồng là một lớp bọc riêng có khóa | `ThreadSafeAllocator.zig` | Khác Zig: D-A14 |

## 4. Các quyết định

### Bộ nhớ và thẻ

- **D-A1. Không dồn bộ nhớ.**
  - Lý do: Zig không dồn. Muốn dồn thì phải tìm và sửa mọi thẻ đang sống, mà Rux không có danh sách các thẻ đó.
  - Lựa chọn khác: dồn qua một bảng trung gian. Mỗi lần đọc sẽ tốn thêm một lần tra bảng.
  - Ví dụ hệ quả: ở giai đoạn 2, kho có thể còn 10000 byte trống mà vẫn không cấp được một khối 8192 byte, vì chỗ trống bị chia thành khối nhỏ. Hàm trả -1. Chương trình phải đặt lại kho hoặc khai báo kho lớn hơn.

- **D-A2. Kho có kích thước cố định, do chương trình khai báo và được truyền vào mỗi lời gọi.** Ví dụ `region pool: Arena<Names>`.
  - Lý do: như Zig, người đọc thấy ngay bộ nhớ lấy từ đâu. Kích thước cố định thì giới hạn là hằng số, nên điểm yếu (2) biến mất từ gốc.
  - Lựa chọn khác: vùng nhớ lớn dần như `stdlib/zig/store.rux`. Khi đó mỗi lần đọc phải so với `len(store_mem)`, vì nhân không biết độ dài sau một lời gọi.
  - Ví dụ hệ quả: `arena::push(pool, t.s, 65)` ghi vào `pool`. Kho đầy thì trả -1, không tự xin thêm bộ nhớ của hệ điều hành.

- **D-A3. Thẻ gồm số khối và độ dài: `struct Text<T> { block: i64, len: i64 }`.** Số 0 nghĩa là thẻ rỗng, khối thật đánh số từ 1. Giai đoạn 2 thay `block` bằng vị trí đầu và thêm sức chứa.
  - Lý do: vùng nhớ mới luôn bằng 0, nên thẻ và kho mới đều hợp lệ mà không cần hàm khởi tạo.
  - Lựa chọn khác: khối đánh số từ 0. Khi đó một thẻ chưa dùng sẽ trỏ vào khối 0 của chuỗi khác.
  - Ví dụ hệ quả: `region cache: Emp len 8` có `name: Text<Names>` dùng được ngay, và cả 8 tên đều rỗng.

- **D-A4. Kho được nhận biết bằng kiểu `T`, và mỗi kiểu chỉ có một kho.** `T` là một struct do chương trình đặt tên, không chứa dữ liệu của chuỗi.
  - Lý do: trình biên dịch đã từ chối hai kiểu khác nhau (mục 2). Phần còn thiếu là hai kho cùng kiểu, nên phải thêm luật từ chối vùng `Arena<T>` thứ hai có cùng `T`.
  - Lựa chọn khác: ghi số của kho vào thẻ và so lúc chạy. Cách đó trái với quy tắc của người dùng, vì điều này quyết định được khi biên dịch.
  - Ví dụ hệ quả: `region p1: Arena<Names>` và `region p2: Arena<Names>` là lỗi biên dịch. Cần hai kho thì viết `Arena<Names>` và `Arena<Notes>`.

- **D-A5. Thêm struct kín: `opaque struct`.** Ngoài module khai báo, không được đọc hay ghi trường và không được viết giá trị cho trường. Chỉ được viết thẻ rỗng `Text<Names> {}`.
  - Lý do: hôm nay mọi trường đều công khai, nên ai cũng tạo được thẻ giả hoặc chép số khối ra ngoài. Mọi quyết định sau dựa vào luật này.
  - Lựa chọn khác: kiểm tra thế hệ ở mỗi lần truy cập. Cách đó tốn thời gian chạy và vẫn không chặn được thẻ giả có đúng số thế hệ.
  - Ví dụ hệ quả: `let b = t.s.block` ở ngoài module là lỗi biên dịch. Muốn biết độ dài thì gọi `arena::len(pool, t.s)`.

- **D-A6. Thẻ chỉ chuyển đi được, không chép được, nhưng không bắt buộc phải trả.**
  - Lý do: D-D4 và D-D67 đã cho sẵn phần "không chép". Kho của Zig cũng cho phép quên trả, vì đặt lại kho sẽ trả tất cả. Quên trả làm mất chỗ nhưng không đọc nhầm dữ liệu.
  - Lựa chọn khác: bắt buộc mỗi thẻ được trả đúng một lần. Điều này kiểm được khi biên dịch với biến cục bộ, nhưng mỗi `return` sớm phải trả hết các thẻ. Đây là câu hỏi 4 ở mục 11.
  - Ví dụ hệ quả: một hàm tạo thẻ 64 lần mà không trả thì lần thứ 65 nhận -1.

- **D-A7. Trả khối bằng tham số `own`, và thẻ bị làm rỗng tại chỗ.** Ví dụ `fn drop<T>(p: Arena<T>, own s: Text<T>)`.
  - Lý do: hôm nay truyền một struct có tham số kiểu là cho mượn (D-D65), nên trình biên dịch không biết hàm đã trả khối. `own` cho nó biết điều đó. Vì thẻ là bản duy nhất, làm rỗng tại chỗ nghĩa là không còn số khối cũ ở đâu cả.
  - Khác Zig: Zig phải ghi rác vào bộ nhớ đã trả để lộ lỗi. Rux không cần, vì không còn thẻ nào đọc được khối đó.
  - Lựa chọn khác: chuyển cả struct chứa thẻ vào hàm. Hàm có tham số kiểu không nhận được giá trị struct, nên mỗi kho sẽ cần một hàm riêng.
  - Ví dụ hệ quả: `arena::drop(pool, t.s)` rồi `arena::at(pool, t.s, 0)` là lỗi biên dịch. Với `cache[i].name` thì xem trường hợp 6 ở mục 5.

- **D-A8. Khi chuỗi lớn lên, thư viện ghi khối mới vào chính thẻ đó.** Thứ tự làm: khối còn chỗ thì dùng tiếp; khối nằm cuối kho thì nới tại chỗ; nếu không thì cấp khối mới, chép, trả khối cũ.
  - Lý do: `ArrayList` của Zig làm đúng như vậy (`array_list.zig:456`). Thẻ là bản duy nhất, nên sau khi ghi không còn thẻ cũ. Kết quả bằng với việc tiêu thụ thẻ cũ khi biên dịch, và còn dùng được trong vòng lặp.
  - Lựa chọn khác: `let t2 = grow(t)`, tức tiêu thụ thẻ cũ và trả thẻ mới. Rux cấm chuyển trong vòng lặp một giá trị khai báo ngoài vòng lặp, nên không thêm được từng byte trong vòng lặp. Hàm có tham số kiểu cũng không trả về được một thẻ.
  - Ví dụ hệ quả: `while i < n @bound(1000) { arena::push(pool, t.s, c) }` chạy được dù chuỗi phải đổi khối nhiều lần. Nếu không cấp được khối mới thì thẻ và dữ liệu cũ còn nguyên.

- **D-A9. Đặt lại kho làm chết mọi thẻ của kho đó khi biên dịch (giai đoạn 2).** Hàm đặt lại khai báo hiệu ứng: `fn reset<T>(p: Arena<T>) clears T`.
  - Luật: sau lời gọi, mọi biến cục bộ chứa thẻ kiểu `T` coi như đã chuyển đi. Hiệu ứng lan qua các hàm gọi nhau: hàm nào gọi tới `reset(pool)` thì cũng có hiệu ứng `clears Names`.
  - Lý do: thẻ không nằm được ở nơi trình biên dịch không thấy, trừ trong vùng nhớ. Trình biên dịch đã biết đi theo các lời gọi (`rx::rec_reach` tìm hàm gọi lại chính nó).
  - Với vùng nhớ: chương trình có vùng nhớ chứa thẻ kiểu `T` thì bị từ chối ở lời gọi `reset` của `T`. Giai đoạn 3 mới nới luật này.
  - Lựa chọn khác: chỉ kiểm lúc chạy, trái với quy tắc của người dùng.
  - Ví dụ hệ quả: chương trình đọc ra 22 thay vì 11 ở mục 2 thành lỗi biên dịch tại dòng dùng `s.h`.

- **D-A10. Không có kiểm tra thế hệ ở giai đoạn 1 và 2. Giai đoạn 3 chỉ thêm một số đếm lần đặt lại cho mỗi kho.** Thẻ ghi số đếm lúc nhận khối; khác số đếm của kho thì coi như rỗng.
  - Lý do: việc trả từng khối không cần số thế hệ, vì thẻ duy nhất đã được làm rỗng. Chỉ `reset` với thẻ nằm trong vùng nhớ là không quyết định được khi biên dịch, và nó tác động lên cả kho.
  - Chi phí: 8 byte mỗi kho, 8 byte mỗi thẻ, và ở mỗi lần truy cập thêm một lần đọc, một phép so sánh, một lệnh rẽ nhánh. Chưa đo thời gian.
  - Lựa chọn khác: số thế hệ cho từng khối như `stdlib/slab.rux`. Nó cần khi thẻ là số nguyên chép được, điều mà D-A5 đã cấm.
  - Ví dụ hệ quả: sau `reset(pool)`, `cache[3].name` đọc ra chuỗi rỗng, không đọc ra tên của người khác.

- **D-A11. Không có thẻ cho một phần của khối.** Hàm cần một phần chuỗi thì nhận thẻ cùng vị trí đầu và cuối.
  - Lý do: đây là điểm yếu (3). Hai thẻ cùng trỏ vào một khối sẽ phá luật "một khối một thẻ", và mọi luật ở trên mất hiệu lực. Zig cho cắt slice tự do và để người viết tự lo.
  - Lựa chọn khác: thẻ chỉ đọc có thời hạn. Nó cần luật thời hạn mà D-D3 đã hoãn.
  - Ví dụ hệ quả: muốn giữ riêng 5 byte đầu của một tên thì phải chép 5 byte đó sang một thẻ mới.

### Chứng minh, thư viện, luồng

- **D-A12. Giới hạn được nêu bằng hằng số, qua giá trị `i64` trả về, và không thêm luật cho nhân.**
  - Cách viết: hàm cấp phát có `ensures 0 <= result && result <= 64`. Hàm truy cập chép trường vào `let`, chặn biên, rồi mới dùng làm chỉ số.
  - Lý do: `ensures` trên giá trị trả về thành sự kiện ở nơi gọi (D-P83). `ensures` trên trường thì không, và sự kiện về trường mất sau mỗi lời gọi (D-D68). Một `let` thì giữ được. Nhân chỉ còn 3 dòng dưới trần.
  - Lựa chọn khác: khai báo khoảng giá trị cho trường, ví dụ `block` luôn từ 0 đến 64. Cách này bỏ được một phép so sánh lúc chạy nhưng thêm điều phải tin. Để ở giai đoạn 3.
  - Ví dụ hệ quả: `requires i <= 63` với khối 64 byte được chấp nhận; đổi thành `i <= 64` thì nhân từ chối (đã thử cả hai).

- **D-A13. Hết chỗ là một kết quả bình thường: hàm trả -1 và không đổi gì.** Giống `error.OutOfMemory` của Zig và D-D31.
  - Lý do: kho có đầy hay không phụ thuộc dữ liệu, nên không biết được khi biên dịch.
  - Lựa chọn khác: dừng chương trình. Khi đó một tệp quá lớn làm mất cả phần đã xử lý.
  - Ví dụ hệ quả: `push` vào kho đầy trả -1 và chuỗi vẫn giữ các byte đã có.

- **D-A14. Kho thuộc về một luồng. `worker` và `coro` không được chạm tới kho hay thẻ, kể cả qua hàm khác.**
  - Lý do: `worker` đã không nhận được giá trị struct. Nhưng hôm nay một `worker` gọi hàm đọc kho vẫn dịch được rồi dừng với mã 71. Mảng thường thì bị từ chối khi biên dịch, và kho phải giống như vậy.
  - Lựa chọn khác: khóa quanh kho như `ThreadSafeAllocator` của Zig. Khóa giữ cho kho đúng, nhưng không ngăn hai luồng cùng ghi một chuỗi.
  - Ví dụ hệ quả: muốn đưa một tên cho `worker` thì chép các byte qua một kênh; bên nhận chép vào vùng nhớ của nó.

- **D-A15. Thư viện `--shared` chỉ trả số và dữ liệu đã chép. Không trả thẻ, không nhận bộ đệm ghi được của người gọi.**
  - Lý do: luật cấm `buf_mut` giữ nguyên. Hàm xuất ra ngoài đã không trả được struct. Mỗi luồng của chương trình chủ có vùng nhớ riêng, nên số khối của luồng này vô nghĩa ở luồng khác.
  - Lựa chọn khác: trả một số `i64` đại diện cho thẻ. Bên C chép và sửa số đó tự do, nên phải kiểm cả thế hệ lẫn luồng lúc chạy. Để ở giai đoạn 3, và chỉ khi có người cần.
  - Ví dụ hệ quả: thư viện xuất `name_len(id)` và `name_at(id, i)`, mỗi lần trả một số. Bên C tự ghi vào bộ đệm của mình.

- **D-A16. Module mới là `stdlib/rux/arena.rux`, và `store.rux` giữ nguyên.** `Arena` và `Text` nằm cùng một module, vì hàm của kho phải đọc được trường của thẻ.
  - Lý do: `store.rux` (D-D30) là kho chung của 13 module trong `stdlib/zig`. Đổi nó ngay sẽ động tới nhiều kết quả đã chốt.
  - Lựa chọn khác: xây kho mới trên `store`. Khi đó mọi chuỗi dùng chung một kho, và không phân biệt được kho bằng kiểu.
  - Ví dụ hệ quả: lỗi `store::give` ở mục 2 vẫn còn sau giai đoạn 1. Xem câu hỏi 8.

Chương trình của người dùng sau giai đoạn 1 sẽ có dạng:

```
use rux.arena { Arena, Text }

struct Names { x: i64 }
struct Employee { id: i64, name: Text<Names>, role: Text<Names> }

region pool: Arena<Names>
region cache: Employee len 8

fn set_first(k: i64, c: i64) -> i64 {
  if 0 <= k && k < 8 {
    return arena::push(pool, cache[k].name, c)
  }
  return -1
}
```

## 5. Mọi trường hợp dùng thẻ cũ

"Có sẵn" nghĩa là trình biên dịch hôm nay đã từ chối, đã thử. "Mới" nghĩa là phải thêm luật.

| Số | Trường hợp | Từ chối khi biên dịch? | Cách xử lý |
|---|---|---|---|
| 1 | Dùng thẻ cục bộ sau khi trả | Được | Mới: `own` (D-A7) |
| 2 | Trả trong một nhánh `if`, dùng sau đó | Được | Luật nhánh có sẵn cho struct, mở rộng cho `own` |
| 3 | Trả trong vòng lặp thẻ khai báo ngoài vòng lặp | Được | Như trên |
| 4 | Dùng thẻ cục bộ sau `reset`, trực tiếp hoặc qua hàm khác | Được | Mới: `clears` (D-A9) |
| 5 | Dùng struct chứa thẻ sau khi đã chuyển đi | Được | Có sẵn |
| 6 | Dùng `cache[i].name` sau khi trả `cache[j].name` | **Không**: `i` và `j` chỉ biết lúc chạy | Thẻ rỗng, đọc ra -1 nhờ phép so độ dài vốn phải có |
| 7 | Dùng `cache[i].name` sau `reset` | Giai đoạn 2: được, bằng cách từ chối cả chương trình. Giai đoạn 3: **không** | Giai đoạn 3: so số đếm (D-A10) |
| 8 | Chép số khối ra biến rồi dùng sau khi trả | Được | Mới: struct kín (D-A5) |
| 9 | Tự viết hoặc sửa thẻ | Được | Mới: struct kín |
| 10 | Đưa thẻ cho kho khác kiểu | Được | Có sẵn |
| 11 | Đưa thẻ cho kho khác cùng kiểu | Được | Mới: một kho cho mỗi kiểu (D-A4) |
| 12 | Dùng khối cũ sau khi chuỗi lớn lên | Không xảy ra ngoài thư viện | Thẻ duy nhất được ghi lại (D-A8) |
| 13 | Truyền một thẻ hai lần trong một lời gọi, có một lần là `own` | Được | Mới, cùng luật `own` |
| 14 | Trả một thẻ mà hàm chỉ được mượn | Được | Mới: tham số không có `own` thì không trả được |
| 15 | `worker` hoặc `coro` dùng kho | Được | Mới (D-A14) |
| 16 | Bên C giữ một số đại diện cũ | **Không**: mã C nằm ngoài trình biên dịch | Giai đoạn 1 và 2 không có số này; giai đoạn 3 kiểm lúc chạy |
| 17 | Mã của chính module `arena` giữ số khối cũ | **Không** | Phải tin; xem mục 7 |

## 6. Các kiểm tra còn lại lúc chạy và lý do

| Kiểm tra | Giai đoạn | Vì sao không quyết định được khi biên dịch |
|---|---|---|
| Kho còn chỗ không | 1 | Phụ thuộc số chuỗi trong dữ liệu |
| `i < len` khi đọc | 1 | Độ dài do dữ liệu quyết định; cũng xử lý trường hợp 6 |
| Số khối nằm trong 1 đến 64, khi đọc từ thẻ, từ danh sách trống hoặc từ bộ đếm của kho | 1 | Quyết định được về nguyên tắc, nhưng nhân mất sự kiện khi đọc trường từ vùng nhớ (D-D68). Giai đoạn 3 có thể bỏ |
| Khối còn đủ sức chứa, có nằm cuối kho không | 2 | Phụ thuộc thứ tự các lời gọi |
| Số đếm lần đặt lại | 3 | Trường hợp 7 |
| Số đại diện từ bên C | 3 | Trường hợp 16 |

Không có kiểm tra nào ngoài bảng này. Khi viết code mà cần thêm, phải ghi vào bảng kèm lý do trước.

## 7. Phần chứng minh

**Nhân chứng minh được ngay, không cần luật mới** (đã thử):

- Chỉ số `(b - 1) * 1024 + i` nằm trong 65536, từ `1 <= b <= 64` và `0 <= i < 1024`.
- `ensures` của hàm cấp phát tại mỗi `return`, và `requires` tại mỗi lời gọi.
- Địa chỉ của phần tử trong vùng nhớ chung của các struct có tham số kiểu (luật R16, D-D16).
- Hai tham số có thể là cùng một thẻ. Chương trình ghi thẻ này rồi dùng chặn biên cũ của thẻ kia bị từ chối.

**Trình biên dịch phải viết ra**: giai đoạn 1 và 2 không có loại nghĩa vụ mới. Các loại đang có là đủ:
hai cận của chỉ số, hai cận của địa chỉ, và các điều kiện của `requires`, `ensures`. Ở giai đoạn 3, nếu khai báo khoảng giá trị cho trường,
trình biên dịch phải viết một nghĩa vụ ở mỗi lần ghi trường và một sự kiện ở mỗi lần đọc.

**Phải tin, không ai kiểm chứng**:

- Như D-D52 và D-D69: trình biên dịch tính đúng vị trí của trường. Sai thì ghi nhầm trường khác, nhưng vẫn trong vùng nhớ.
- Các luật `opaque`, `own`, `clears` và "một kho cho mỗi kiểu" chỉ được kiểm trong `rux.rux`. vfy không thấy chúng, vì mọi thẻ và mọi kho nằm trong cùng một vùng nhớ.
- Trong module `arena`: danh sách trống không chứa một khối hai lần, và mỗi khối chỉ có một thẻ. Nhân chỉ biết chỉ số nằm trong kho. Bằng chứng là test ngẫu nhiên so với một mô hình.

Vì vậy câu được phép nói là: "nhân chứng minh không đọc ghi ngoài vùng nhớ; trình biên dịch từ chối thẻ cũ".
Không được nói "nhân chứng minh không có thẻ cũ". Nếu một luật mới bị lỗi, hậu quả là đọc nhầm chuỗi khác trong kho, không phải đọc ra ngoài vùng nhớ.

## 8. Bốn điểm yếu được giải thế nào

| Điểm yếu | Cách giải | Còn lại |
|---|---|---|
| (1) Vị trí cũ vẫn được nhân chấp nhận | D-A4 đến D-A9: từ chối ở trình biên dịch | Trường hợp 6, 7, 16, 17 |
| (2) Giới hạn thay đổi lúc chạy, nhân mất sự kiện | D-A2 và D-A12: kho cố định, giới hạn là hằng số, giữ trong `let` | Một phép so số khối ở mỗi lần truy cập |
| (3) Không theo dõi ai sở hữu một phần của kho | D-A6 và D-A11: một khối một thẻ, không có thẻ cho một phần | Bên trong thư viện phải tin |
| (4) Luồng và `--shared` | D-A14 và D-A15 | `rulc --shared` không chạy nhân (câu hỏi 6) |

## 9. Các giai đoạn

Mỗi bước đi theo thứ tự: test đỏ, sửa, chạy các cổng kiểm tra. Bước làm hỏng một test cũ thì dừng, và nguyên nhân được ghi vào tài liệu này.

### Giai đoạn 1: một kho, khối cố định, không lớn thêm, không dồn, không đặt lại

Kho có 64 khối, mỗi khối 1024 byte (câu hỏi 1). Các hàm là `push`, `at`, `len`, `clear`, `copy`, `eq`, `swap`, `drop`.
`clear` giữ khối và đặt độ dài về 0, như `clearRetainingCapacity` của Zig. Không có hàm ghi vào giữa chuỗi, vì nó cần 4 tham số.

Thứ tự:

1. **Test đỏ** ở hai bảng dưới.
2. **Trình biên dịch**: `opaque struct` và thẻ rỗng `{}`; `own`; một kho cho mỗi kiểu; `worker` và `coro` không tới được kho. Làm trước thư viện, để không có lúc nào thư viện được dùng mà thiếu luật bảo vệ.
3. **Thư viện**: `stdlib/rux/arena.rux`.
4. **Ví dụ**: `Employee` trong `examples/employee/staff/page.rux` dùng `Text` thay `[u8; 1000]` và `[u8; 500]`. Kết quả của `check_employee` phải y như cũ (câu hỏi 7).

Test chạy, đỏ hôm nay vì chưa có module `rux.arena`:

| Test | Kiểm |
|---|---|
| `arena_text_rw` | ghi rồi đọc lại một chuỗi 1024 byte; byte thứ 1025 nhận -1 |
| `arena_text_region` | thẻ trong `region cache: Emp len 8`, chỉ số là biến |
| `arena_block_reuse` | khối đã trả được dùng lại; phần tử đã trả đọc ra -1 |
| `arena_full` | lần cấp thứ 65 trả -1 và không chuỗi nào đổi |
| `arena_two_brands` | hai kho khác kiểu không ảnh hưởng nhau |
| `arena_push_loop` | thêm byte trong vòng lặp vào thẻ khai báo ngoài vòng lặp |

Năm test không cần `own` có thêm tệp `.proved`, để chắc rằng nhân thật sự chấp nhận (D-D47). `arena_block_reuse` cũng có, sau bước 2.

Test phải bị từ chối. Các chương trình tương đương cho năm test đầu hôm nay dịch được (mục 2):

| Test | Phải bị từ chối vì |
|---|---|
| `err_opaque_read` | đọc trường của thẻ ngoài module |
| `err_opaque_write` | ghi trường của thẻ ngoài module |
| `err_opaque_literal` | viết `Text<Names> { block: 3, len: 1 }` ngoài module |
| `err_arena_same_brand` | hai vùng `Arena<Names>` |
| `err_arena_worker` | `worker` gọi hàm đọc kho |
| `err_own_use_after` | dùng thẻ sau `drop` |
| `err_own_branch` | `drop` trong một nhánh rồi dùng |
| `err_own_loop` | `drop` trong vòng lặp một thẻ ở ngoài |
| `err_own_borrowed` | trả thẻ mà hàm chỉ được mượn |
| `err_own_twice` | một thẻ hai lần trong lời gọi có `own` |
| `err_own_hole` | chuyển đi một struct có một thẻ đã trả |

Thêm một test giữ luật cũ, đã xanh hôm nay: `err_arena_brand_mix`, đưa thẻ cho kho khác kiểu.

Mỗi luật mới còn cần một bản trình biên dịch cố ý tắt luật đó, như cách `check_proof.sh` làm với `desc-*`. Bản đó phải làm test tương ứng thất bại.
Một test ngẫu nhiên so thư viện với mô hình, chạy ngoài kho mã như các lần trước.

### Giai đoạn 2: chuỗi lớn thêm và đặt lại kho

- **Thư viện**: khối có cỡ là lũy thừa của 2, từ 64 đến 65536 byte, mỗi cỡ một danh sách trống như `store.rux`. Lớn thêm theo D-A8. Thẻ đổi thành vị trí đầu, độ dài và sức chứa.
- **Trình biên dịch**: hiệu ứng `clears T` (D-A9).
- **Nhân, vfy, Lean, bản mồi**: không đổi.

| Test đỏ | Kiểm |
|---|---|
| `arena_grow_last` | khối cuối kho được nới tại chỗ, vị trí không đổi |
| `arena_grow_move` | khối ở giữa được chép sang khối mới, dữ liệu còn đủ, khối cũ được dùng lại |
| `arena_grow_full` | không cấp được thì trả -1, chuỗi còn nguyên |
| `arena_append_self` | nối một chuỗi vào chính nó, qua một lần đổi khối |
| `arena_split_free` | còn chỗ nhưng bị chia nhỏ: trả -1 (D-A1) |
| `arena_reset_reuse` | sau `reset`, cấp lại được toàn bộ kho |
| `err_reset_use` | dùng thẻ cục bộ sau `reset` |
| `err_reset_call` | như trên, `reset` nằm trong hàm được gọi, sâu hai tầng |
| `err_reset_param` | hàm mượn một thẻ, gọi `reset`, rồi dùng thẻ đó |
| `err_reset_loop` | `reset` trong vòng lặp khi còn thẻ ở ngoài |
| `err_reset_region` | chương trình có vùng nhớ chứa thẻ của kho đó |

### Giai đoạn 3: tùy chọn, mỗi mục cần được duyệt riêng

| Mục | Thay đổi | Test đỏ |
|---|---|---|
| Số đếm lần đặt lại, để `reset` dùng được khi thẻ nằm trong vùng nhớ | thư viện; trình biên dịch bỏ lỗi `err_reset_region` | `arena_reset_region`: phần tử cũ đọc ra rỗng |
| Khoảng giá trị cho trường, bỏ phép so số khối | trình biên dịch; định lý mới trong Lean; nhân không đổi | `ok_field_range`, `bad_field_range` |
| Số đại diện cho bên C | thư viện, dùng cách của `stdlib/slab.rux` | trong `tests/shared`: `ticket_stale`, `ticket_other_thread` |
| Mô hình sở hữu thẻ trong Lean | chỉ `lean-proof` | định lý "một khối có nhiều nhất một thẻ" |
| Chuyển `store.rux` sang struct kín | thư viện | `err_store_give`: chương trình ở mục 2 bị từ chối |

### Phần nào phải đổi ở đâu

| Phần | Giai đoạn 1 | Giai đoạn 2 | Giai đoạn 3 |
|---|---|---|---|
| Thư viện | `arena.rux` mới | cỡ khối, lớn thêm, `reset` | theo từng mục |
| Trình biên dịch `rux.rux` | bốn luật | `clears T` | khoảng giá trị |
| Nhân `oblig.rux` | không đổi | không đổi | dự kiến không đổi |
| vfy và các phần sau nó | không đổi | không đổi | không đổi |
| Lean | không đổi | không đổi | hai mục |
| Bản mồi | không đổi, miễn là `rux.rux` và module nó dùng không dùng cú pháp mới | như trên | như trên |

## 10. Các cổng kiểm tra

Chạy sau mỗi bước. Trước bước đầu tiên, chạy một lần và ghi số liệu làm mốc.

| Cổng | Lệnh | Yêu cầu |
|---|---|---|
| bootstrap | `sh selfhost/bootstrap.sh` | bản dựng lần 2 và lần 3 giống nhau |
| attack | `bash selfhost/tests/attack/run.sh < /dev/null` và `bash selfhost/tests/attack_div/run.sh < /dev/null` | chạy riêng, không cùng lúc với cổng khác; chỉ `refuse_ffitrust_01_memsetlen` được phép thất bại |
| check_proof | `sh selfhost/check_proof.sh` | 0 thất bại; chạy bootstrap trước |
| check_vfy | `sh selfhost/check_vfy.sh` | như mốc |
| check_x64 | `sh selfhost/check_x64.sh` | như mốc |
| check_cli | `sh selfhost/check_cli.sh` | như mốc |
| check_m7 | `sh selfhost/check_m7.sh` | như mốc |
| check_rux | `sh selfhost/check_rux.sh` | 0 thất bại mới; `verr_kernel_mask1` là lỗi đã biết, báo riêng |
| check_modules | `selfhost/check_modules.sh` | như mốc, thêm module `arena` |
| check_employee | `sh selfhost/check_employee.sh` | tất cả qua, kết quả mong đợi không đổi |
| shared | `bash selfhost/tests/shared/run.sh` | tất cả qua |

Không sửa kết quả mong đợi cũ để cho qua một cổng. Chương trình không dùng cú pháp mới phải cho ra mã giống hệt từng byte.

## 11. Câu hỏi người dùng phải quyết định

1. **Cỡ kho ở giai đoạn 1?** Đề xuất: 64 khối, mỗi khối 1024 byte. Một tên 1000 byte vừa một khối, và 8 nhân viên cần 16 khối. Cái giá: một tên 10 byte cũng chiếm 1024 byte. Rux chưa có tham số kiểu là số, nên cỡ nằm trong module.
2. **Có thêm `opaque struct` vào ngôn ngữ không?** Đề xuất: có. Không có nó thì thẻ giả và số khối chép ra ngoài không chặn được khi biên dịch.
3. **Cú pháp `own` và `clears T` có được không?** Đề xuất: có. Cả hai viết ở chữ ký hàm, nên người đọc thấy hàm nào lấy mất thẻ.
4. **Quên trả một thẻ cục bộ có phải là lỗi biên dịch không?** Đề xuất: không, như kho của Zig. Nhưng trình biên dịch kiểm được điều này, nên quy tắc "kiểm khi biên dịch" của bạn có thể dẫn tới câu trả lời ngược lại.
5. **Chuỗi lớn lên bằng cách sửa thẻ tại chỗ (D-A8), thay cho thẻ cũ bị tiêu thụ và trả thẻ mới?** Đề xuất: sửa tại chỗ. Cách kia không dùng được trong vòng lặp với luật chuyển hiện tại.
6. **Có cho `rulc --shared` chạy nhân kiểm chứng không?** Đề xuất: có, làm thành một việc riêng trước khi thư viện `--shared` nào dùng kho. Hôm nay nó bỏ qua nhân mà không báo; kiểm tra lúc chạy vẫn còn.
7. **Có đổi ví dụ nhân viên sang `Text` ngay ở giai đoạn 1 không?** Đề xuất: có, làm bước cuối, giữ giới hạn 1000 và 500 byte. Đó là phép thử thật duy nhất cho yêu cầu ban đầu.
8. **Khi nào sửa `store.rux`?** Đề xuất: giai đoạn 3. Từ nay đến đó, lỗi `store::give` ở mục 2 vẫn còn.
9. **Có cần chứng minh luật sở hữu trong Lean không?** Đề xuất: sau giai đoạn 2, khi luật đã ổn định. Trước đó các luật này chỉ dựa vào test.

## 12. Điều chưa kiểm chứng

- Chưa chạy cổng nào ở mục 10 cho tài liệu này, vì không đổi code.
- Chưa thử luật mới nào của trình biên dịch. Chưa ước lượng số dòng cần thêm.
- Chưa thử giai đoạn 2: cỡ khối, chép khối và số nghĩa vụ nó sinh ra so với trần 4096.
- Chưa thử đổi ví dụ nhân viên. Chưa biết tổng số nghĩa vụ của nó sau khi đổi.
- Chưa đo tốc độ, kể cả chi phí của số đếm lần đặt lại.
- Kho `lean-proof` chỉ được tìm theo từ khóa (cho mượn, chuyển, sở hữu) và không thấy mô hình nào về sở hữu.
- Chỉ thử trên Linux x86_64.
