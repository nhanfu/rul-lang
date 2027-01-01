# S sang ngôn ngữ khác: compile sang Rux, AI transpile phần còn lại

Trạng thái: **đề xuất theo hướng Nhân chọn ngày 1/1/2027**. Chưa sửa `doc/s/LANGUAGE.md` hay `rux/s/`.

Hướng này thay cho bản đầu (một lõi độc lập, nhiều backend viết tay), vốn nặng và khó giữ tương thích.
Bản đầu còn trong lịch sử git (commit 1b4d3d61).

## 1. Cách làm

```
file.sp ──► sp (compiler viết tay) ──► Rux ──► binary      bản chuẩn
   │                                              │
   └──► AI transpile ──► file.py, file.ts, ... ───┴──► so kết quả trên cùng input
```

- **Rux là đích chính thức.** Compiler `sp` tất định, và hành vi của binary Rux là nghĩa của chương trình S.
- **Ngôn ngữ khác do AI viết**, đọc từ file `.sp` (không đọc từ code Rux đã sinh, vì code đó mang các giới
  hạn của Rux như list cố định và pool text). Code được viết theo thói quen của ngôn ngữ đích.
- **Không đòi theo một spec tổng quát.** Không cần IR, interpreter tham chiếu, hồ sơ đích hay file binding.

Đổi lại: S vẫn gắn với Rux về nghĩa, và bản transpile không được bảo đảm bằng compiler, chỉ bằng test.

## 2. Cổng nhận bản transpile

Bản AI viết chỉ được giữ khi:

1. Chạy cùng input với binary Rux cho **cùng stdout và cùng mã thoát**, trên mọi `example` trong file,
   các ca test sẵn có và input ngẫu nhiên sinh theo kiểu, `check`, `max`.
2. Sai thì AI sửa rồi chạy lại. Không qua thì không giữ, và báo input làm lệch.

Được phép khác:

- giới hạn tài nguyên của Rux (1024 phần tử mỗi list, pool text 16 KiB): bản đích không cần bắt chước;
- nội dung stderr, tốc độ, kiểu viết code.

Code sinh ra được **commit và duyệt như code thường**, kèm hash của file `.sp` ở đầu. File `.sp` đổi thì
transpile lại. Không transpile lúc chạy.

Lý do phải có cổng: một nghiên cứu năm 2023 đo tỉ lệ LLM dịch code đúng chỉ từ 2,1% đến 47,3%
([Pan và cộng sự](https://arxiv.org/abs/2308.03109)). Model bây giờ khá hơn, nhưng nên đo chứ đừng giả
định. So hai bản trên input ngẫu nhiên là cách Cedar dùng để giữ bản Rust khớp với mô hình Lean của họ
([How We Built Cedar](https://arxiv.org/html/2407.01688v1)). Test vẫn có thể sót khác biệt.

## 3. Chỗ chưa so được

Những gì bản Rux chưa build thì không có bản chuẩn để so: `ai`, `tune`, `extern` từ `process` hay `rux`,
`endpoint`, `role`, `limits` dạng byte, `io.lines`. Với các phần này, bản transpile chỉ được kiểm bằng `example`
viết tay, và phải ghi rõ là chưa đối chiếu. AI không được tự bịa thư viện cho `extern`: thiếu thì dừng và hỏi.

## 4. Bản Rux phải đúng trước

Đã làm chuẩn thì lỗi của Rux sẽ thành "nghĩa" của S. Đo trên `claude/s-plan` (6c9249aa):

| Thử | Spec nói | Thực tế |
|---|---|---|
| tràn số (`+`, `*`) | dừng, báo dòng | đúng: `line N: integer overflow`, exit 59 (trước fa871f6c chạy tiếp ra số sai) |
| `1 / 0` | không nói | dừng: `line N: division by zero`, exit 59 |
| `strings.char_at("Nhân", 2)` | một ký tự | một byte, chuỗi hỏng (bản Rux ghi rõ là đếm byte) |
| literal có chữ ngoài ASCII | text bất kỳ | bị từ chối |

Chữ tiếng Việt: trước khi Rux đếm theo ký tự, test so sánh chỉ dùng được input ASCII, và bản Python sẽ
khác bản Rux ở `length`, `char_at`, `slice` với chữ có dấu. `LANGUAGE.md` nên thêm exit 59 cho tràn số và
chia 0.

## 5. Chứng minh nghiệp vụ và bất biến vòng lặp

Mục tiêu: người viết luật nghiệp vụ trong `.sp`, compiler chứng minh code (kể cả code AI điền vào `ai`) giữ
đúng luật đó. Proof chỉ bảo đảm những luật đã viết ra, không phát hiện được luật còn thiếu.

### 5.1 Viết trong S

Giữ nguyên `require`, `reject`, `ensure ... else Name`: đó là luật mà **dữ liệu** có thể vi phạm, vi phạm thì
từ chối. Thêm hai dạng là lời hứa mà **code** không bao giờ được vi phạm:

- `invariant expr` ngay dưới `while` hoặc `for each`: đúng trước vòng lặp và sau mỗi vòng, kể cả khi `skip`
  hay `stop`. `done` là các phần tử đã xử lý xong.
- `prove expr` trong `function` hoặc `action`: đúng ở mọi đường trả về thành công.

```
action pay_all(wallet: Wallet, orders: list of Order) -> money
    changes wallet
    require all o in orders: o.amount >= 0.00 else BadAmount
    require wallet.balance >= sum o.amount for o in orders else NotEnoughCash
    let paid = 0.00
    for each o in orders
        invariant paid == sum x.amount for x in done
        invariant wallet.balance == old wallet.balance - paid
        increase paid by o.amount
        decrease wallet.balance by o.amount
    prove wallet.balance >= 0.00
    return paid
```

### 5.2 Nghĩa

1. Mọi `invariant` và `prove` được **kiểm lúc chạy**: sai thì dừng `line N: invariant failed`, exit 63.
2. Compiler **thử chứng minh** lúc compile và báo từng dòng: đã chứng minh hay chưa.
3. **Đã chốt (Nhân, 1/1/2027):** chưa chứng minh được là **lỗi compile**, giống `requires` của Rux. Trong
   lúc Rux chưa đủ sức (mục 5.3) thì compiler mới chỉ báo cáo; bật lỗi sau bước 5.4 tương ứng.

Bản AI transpile giữ chúng thành kiểm lúc chạy. Proof chỉ có ở đường Rux.

### 5.3 Rux hôm nay chứng minh được gì

Thử bằng `ruxc` trên `develop` (44dc958):

| Cần | Kết quả |
|---|---|
| bất biến trên biến số, thân vòng lặp chạy thẳng | chứng minh được |
| thân vòng lặp có `if` đổi một biến trong bất biến, kể cả `if c { n += 1 }` | trên `develop` bị từ chối (D-M5); **đã sửa** trên nhánh `claude/rux-if-facts` (D-P120), chưa merge |
| `forall` trong bất biến vòng lặp | chưa hỗ trợ |
| `ensures` nói về mọi phần tử của mảng | chưa hỗ trợ |
| tổng các phần tử từ đầu tới chỉ số `i` | bị từ chối (hàm spec trên arena chỉ nhận chỉ số hằng 0..16) |
| `old` | chưa có |
| giá trị trên 16.777.216 | bị từ chối, tức tiền trên 167.772,16 |

Bất biến của record trong S hiện chỉ kiểm lúc chạy.

### 5.4 Thứ tự làm

Mỗi bước có một chương trình đúng phải chứng minh được và một chương trình sai phải bị từ chối.

1. S: cú pháp `invariant`, `prove`, `done`, kiểm lúc chạy, và báo cáo "chưa chứng minh". Chưa cần sửa Rux.
2. Rux: giữ được điều đã biết sau `if` (kiểm từng nhánh). Đã làm cho thân vòng lặp; `ensures` sau `if` ngoài vòng
   lặp thì chưa.
3. Rux: chứng minh với số lớn trong miền `i64`, kèm nghĩa vụ không tràn.
4. Rux: `forall` trong bất biến và trên mảng, rồi `old`.
5. Rux: tổng theo chỉ số biến. Khó nhất: gate `ok_ledger_n` cho việc tương tự đã thử nhiều đợt và còn mở.

## 6. Việc cần làm (transpile)

1. Viết `doc/s/TRANSPILE.md`: hướng dẫn cho AI, gồm các bẫy về nghĩa (tràn số 64 bit; `/`, `%` làm tròn về
   0; list, map, record là bản chép; map duyệt theo thứ tự thêm; action không ghi gì khi lỗi) và danh sách
   "được phép khác" ở mục 2.
2. Viết script so sánh: build bản Rux, chạy cả hai trên bộ input, báo chỗ lệch.
3. Thử với Python trên các ví dụ đã build được (`gcd`, `matrix`, `tokenizer`, `todo`, `transfer`,
   `inventory`), ghi tỉ lệ qua ngay lần đầu.
4. Thêm vào `LANGUAGE.md` một đoạn ngắn "Ngôn ngữ khác" trỏ tới cổng ở mục 2.
