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

Đã làm chuẩn thì lỗi của Rux sẽ thành "nghĩa" của S. Đo trên `claude/s-plan` (fa871f6c):

| Thử | Spec nói | Thực tế |
|---|---|---|
| `9223372036854775807 + 1` | dừng, báo dòng | không dừng, in `-0`, exit 0 |
| `4000000000 * 4000000000` | dừng, báo dòng | in số âm sai, exit 0 |
| `1 / 0` | không nói | exit 63, không báo dòng |
| `strings.char_at("Nhân", 2)` | một ký tự | một byte, chuỗi hỏng |
| literal có chữ ngoài ASCII | text bất kỳ | bị từ chối |

- Tràn số và chia 0: sửa ở Rux (việc tràn số đã chuyển cho phần đang làm compiler).
- Chữ tiếng Việt: trước khi Rux đếm theo ký tự, test so sánh chỉ dùng được input ASCII, và bản Python sẽ
  khác bản Rux ở `length`, `char_at`, `slice` với chữ có dấu.

## 5. Việc cần làm

1. Viết `doc/s/TRANSPILE.md`: hướng dẫn cho AI, gồm các bẫy về nghĩa (tràn số 64 bit; `/`, `%` làm tròn về
   0; list, map, record là bản chép; map duyệt theo thứ tự thêm; action không ghi gì khi lỗi) và danh sách
   "được phép khác" ở mục 2.
2. Viết script so sánh: build bản Rux, chạy cả hai trên bộ input, báo chỗ lệch.
3. Thử với Python trên các ví dụ đã build được (`gcd`, `matrix`, `tokenizer`, `todo`, `transfer`,
   `inventory`), ghi tỉ lệ qua ngay lần đầu.
4. Thêm vào `LANGUAGE.md` một đoạn ngắn "Ngôn ngữ khác" trỏ tới cổng ở mục 2.
