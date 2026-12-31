# Viết lại một mã nguồn sang ngôn ngữ khác bằng nhiều agent: nhanh và ít tốn token

Rút ra từ một đợt port trình biên dịch C++ (khoảng 183.000 dòng) sang một ngôn ngữ mới, áp dụng được cho
mọi dự án viết lại. Các con số là số quan sát trong đợt đó, không phải chuẩn chung.

## Quy tắc bắt buộc: không làm trùng file

Không có ngoại lệ. Vi phạm thì không giao việc.

**Không hai agent nào cùng sửa một file.**

- Trước khi giao, viết ra danh sách file mỗi việc được ghi. Ghi danh sách đó vào đề bài.
- So với danh sách của các việc đang chạy. Có một file trùng thì việc mới phải **chờ**, chạy nối tiếp.
- Chưa biết việc sẽ sửa file nào thì coi như trùng, chạy một mình.
- Thư mục làm việc riêng (worktree) **không** giải quyết được chuyện này. Nó chỉ hoãn xung đột đến lúc gộp.
- Bắt agent "tự gộp và giải quyết xung đột" không thay cho quy tắc này.
- Cần nhiều agent cùng mở rộng một phần thì trước hết cho **một** agent tách file đó theo loại, rồi mới chia.
- Script chạy hàng đợi phải tự giữ quy tắc: chỉ lấy việc có danh sách file không giao với việc đang chạy.

**Không chép file hay mã.**

- Không bao giờ bảo agent "chép file X rồi sửa". Phần dùng chung phải là module, do một agent viết trước.
- Trước khi viết mới, tìm xem đã có file hoặc hàm làm việc đó chưa. Có thì gọi nó.
- Sau mỗi lần gộp, kiểm mã trùng. Thấy trùng thì dừng giao việc và gộp lại trước.

## Nguyên tắc gốc

Tốc độ và chi phí không do số agent quyết định, mà do ba thứ:

1. Mỗi việc có **kiểm được tự động** không.
2. Phần dùng chung có **được viết trước** không.
3. Mỗi việc có **đủ nhỏ và không đụng nhau** không.

Thiếu một trong ba thì thêm agent chỉ đốt thêm token.

## Làm theo thứ tự này

### 1. Dựng công cụ chuẩn trước khi port dòng nào

Công cụ chuẩn là chương trình chạy mã gốc và in ra kết quả đúng ở từng điểm trung gian.

- Gọi được **từng hàm hoặc từng bước**, có ảnh chụp trước và sau, để mỗi việc nhỏ kiểm riêng được.
- Biên dịch sẵn một lần. Agent chỉ chạy, không phải dựng lại (ở đây mỗi lần biên dịch C++ tốn khoảng 5 GB RAM).
- Kết quả in ra phải **chứa mọi thông tin mà mã cần để quyết định**. Nếu định dạng in giấu trường nào (hằng số,
  cờ, dữ liệu toàn chương trình), các hàm đọc trường đó sẽ kẹt. Đây là chỗ tốn công vô ích nhiều nhất.
- Cho phép chạy các bước chuẩn bị đứng trước, nếu không nhiều bước không bao giờ đổi gì và không kiểm được.
- Bỏ qua những khác biệt vô nghĩa (ví dụ cách đánh số giá trị) bằng cách chuẩn hoá trước khi so.

Kiểm công cụ chuẩn trước: nó đã từng in cả những lệnh mã gốc đã bỏ, làm bản port đúng bị báo lệch.

### 2. Viết phần dùng chung trước

Đọc và ghi dữ liệu, cấu trúc dữ liệu chính, kiểu, bảng tên. Giao cho **một** agent, xong mới giao việc khác.

Sai lầm đã mắc: bảo mỗi agent chép bộ đọc (1.500 đến 2.400 dòng) vào thư mục riêng cho "độc lập". Kết quả là
khoảng 30.000 dòng trùng, lỗi phải sửa nhiều nơi, mỗi agent tốn token đọc lại, và các bản sao không nối được
với nhau.

Xem trước giới hạn của ngôn ngữ đích (số tham số, số trường, số vùng nhớ tối đa). Chia sai thì tới lúc ghép
mới đụng trần.

### 3. Chạy thử vài việc rồi mới mở rộng

Giao 2 đến 3 việc, đọc kỹ báo cáo, sửa đề bài và công cụ, rồi mới tăng. Lỗi của đề bài nhân lên theo số agent.

### 4. Chia việc

- Một việc là **một hàm hoặc một tính năng**, không phải "cả file vài nghìn dòng".
- Mỗi file chỉ có **một người sửa** tại một thời điểm. Hai việc cùng đổi một định dạng phải chạy nối tiếp:
  một thay đổi ở bộ phân tích đã làm hỏng hai phần khác đang đọc định dạng cũ.
- Tách mã theo loại (mỗi loại câu lệnh, mỗi loại biểu thức một chỗ) để nhiều agent mở rộng song song.
- Việc phụ thuộc nhau thì lập thứ tự. Một agent khảo sát và viết kế hoạch (khoảng 100.000 token) rẻ hơn nhiều
  so với vài agent mò mẫm.

### 5. Viết đề bài

Đề bài ngắn, trỏ tới file thay vì chép nội dung. Mẫu:

```
Port ĐÚNG MỘT hàm: <tên> ở <file gốc>. Không port phần còn lại, không đọc lan.
Thư mục làm việc: <worktree>. Chỉ ghi trong <thư mục>. Commit, không push.
Dùng module chung <tên>, không chép. Mẫu tham khảo: <một file đã đạt>.
Trước tiên viết 5 ca test mà công cụ chuẩn CÓ đổi kết quả. Không tạo được thì báo và DỪNG.
Lệnh build: <lệnh đầy đủ>. Lệnh so: <lệnh đầy đủ>.
Mã gốc là chuẩn. Cái gì chưa port được thì thoát với mã "chưa hỗ trợ", không đoán.
Báo cáo: dòng kết quả cuối, và điều gì chưa làm được.
```

Hai câu đáng giá nhất: **điều kiện dừng sớm** (một agent dừng sau khoảng 1 phút, 55.000 token, thay vì viết mã
không kiểm được) và **cấm đoán** (từ chối rõ ràng tốt hơn kết quả sai lặng lẽ).

### 6. Kiểm và gộp

- Người điều phối **tự chạy lại phép so**, không tin báo cáo. Viết sẵn một script: build, so, gộp nếu đạt, push.
- "Không lệch" chưa đủ. Phải đếm **bao nhiêu ca mã gốc thật sự đổi kết quả**. 48/48 khớp mà 0 ca có đổi thì
  chưa kiểm gì cả. Bản từ chối mọi đầu vào cũng báo 0 lệch.
- Sau khi gộp, chạy **toàn bộ** bộ kiểm, không chỉ của phần vừa gộp.
- Commit sửa đổi của chính mình trước khi dựng công cụ hoặc gộp. Không đặt lại nhánh của agent khi chưa thấy
  gộp thành công.

## Bao nhiêu agent, mỗi việc to cỡ nào

Đây là quy tắc kinh nghiệm từ một đợt, chưa được đo có đối chứng.

**Phạm vi một việc** đạt khi trả lời "có" cho cả năm câu:

- Kiểm được bằng một lệnh, và mã gốc thật sự đổi kết quả trên ít nhất 5 ca.
- Nói được trong một câu ("port hàm X", "thêm vòng lặp `for`").
- Chỉ cần đọc vài trăm, cùng lắm khoảng một nghìn dòng mã gốc.
- Chỉ ghi vào thư mục hoặc file không ai khác đang sửa.
- Đoán là xong dưới khoảng 300.000 token. Lớn hơn thì chia tiếp.

Việc quá nhỏ cũng phí: mỗi agent mới tốn một khoản cố định để đọc đề, đọc module chung và mẫu (việc nhỏ nhất
quan sát được vẫn tốn khoảng 55.000 token). Vài hàm cùng file, cùng cấu trúc dữ liệu thì nên gộp một việc.

### Chia việc: những lỗi đã mắc

**Trước khi giao, lọc danh sách "còn thiếu".**

- Tên chưa có thư mục không có nghĩa là chưa port: mã có thể nằm dưới tên khác hoặc gộp trong một file lớn.
  Tìm theo tên hàm gốc trong toàn bộ mã đích. Đã từng giao 5 bước đã có sẵn, và một phép so A/B bị hỏng vì
  2 trong 5 bước có bản cũ cho agent xem.
- Nhiều tên có thể là cùng một hàm (bí danh). Gộp lại trước khi chia.
- Kiểm mỗi việc **làm được**: công cụ chuẩn có đổi kết quả trên đầu vào nào không, phần dùng chung có đủ
  thông tin không. Một đợt 6 agent giao theo danh sách tên mà không kiểm: đa số dừng vì bị chặn, chỉ ra một
  phần việc.
- Nhiều agent cùng kẹt một lý do thì giao **một** agent mạnh hơn sửa phần dùng chung, rồi mới chia lại. Sau đó
  nhớ giao ngay các việc vừa được mở khoá.

**Việc lớn giao cho model rẻ phải ghi rõ cách làm dần:** "port từng mảnh, commit mảnh nào xong mảnh đó, không
hỏi lại; bản port một phần kèm danh sách thiếu là kết quả tốt". Không ghi thì agent hay đọc xong, thấy lớn,
rồi dừng xin phép mà không viết gì.

**Hết việc port thì vẫn còn việc không đụng file ai:** viết thêm test khó cho phần đã port (mỗi agent một nhóm
thư mục riêng), khảo sát chỉ đọc, viết chương trình thật để tìm chỗ thiếu. Không spawn chỉ cho đủ số.

**Mở rộng một chương trình đã có thì đề bài phải ghi "sửa tại chỗ".** Không ghi, agent viết file thứ hai làm
lại phần đọc, phải tốn thêm một đợt gộp.

**Đổi phần dùng chung thì chạy mọi bộ kiểm của những nơi dùng nó**, kể cả ngoài thư mục được giao. Một thay đổi
ở thư viện qua hết test của các bước dùng nó nhưng làm trình biên dịch không build được (318/318 ca lỗi).

**Script hàng đợi đếm chung mọi loại agent thì giới hạn của loại này chặn loại kia.** Đếm riêng từng hàng.

### Nhiều nhóm cùng làm (máy này và máy khác)

- Một nhánh đồng bộ, mỗi bên chỉ ghi file của mình; ghi phần nhận **trước khi** làm, đọc file bên kia trước khi
  giao việc và sau mỗi lần gộp.
- Bên kia muốn gộp thì ghi rõ "sẵn sàng gộp", commit và lệnh kiểm. Người gộp tự chạy lệnh đó.
- Ghi rõ **phiên bản mã gốc** đang đối chiếu. Đã có lúc hai bên so với hai phiên bản khác nhau và tưởng là lỗi.
- Quyết định đổi phiên bản gốc hỏi người chủ dự án trước: nó làm mọi phần đã port phải đo lại.

**Số agent chạy cùng lúc** là số nhỏ nhất trong bốn giới hạn:

| Giới hạn | Cách ước |
|---|---|
| Số việc độc lập đang sẵn sàng | không sửa chung file, không chờ nhau |
| Sức kiểm của người điều phối | mỗi kết quả phải được kiểm và gộp trước khi hỏng dây chuyền |
| Hạn mức | (token còn lại trong cửa sổ) chia (token một việc) là số việc chạy được |
| Máy | RAM chia cho việc nặng nhất mỗi agent chạy |

Mức thực tế:

- Phần lõi các bên còn phụ thuộc nhau (kiểu, cây cú pháp): **1 đến 3 agent**, chia theo thư mục rõ ràng.
- Nhiều hàm độc lập cùng một khuôn, đã có module chung và công cụ so: **5 đến 12 agent**.
- Bắt đầu với 2 đến 3. Tăng khi phần lớn việc đạt ngay lần đầu, giảm khi có nhiều việc kẹt cùng một lý do,
  vì lúc đó phải sửa đề bài hoặc công cụ trước.

## Tiết kiệm token

| Việc nên làm | Vì sao |
|---|---|
| Model rẻ cho việc có đề rõ và kiểm được | công cụ chuẩn bắt lỗi thay cho model đắt |
| Một việc nhỏ cho mỗi agent mới | ngữ cảnh ngắn; việc một hàm thường tốn 80.000 đến 300.000 token |
| Cho agent nghỉ khi ngữ cảnh quá dài (khoảng 200.000 đến 300.000) | mỗi lượt mang theo toàn bộ phần cũ |
| Dùng lại agent chỉ khi việc sau thật sự cần điều nó đã đọc | đỡ đọc lại, nhưng kéo theo ngữ cảnh |
| Người điều phối chỉ đọc vài dòng cuối của log | log dài làm đầy ngữ cảnh điều phối |
| Chờ thông báo khi xong, không hỏi thăm liên tục | mỗi lần hỏi là một lượt tính tiền |
| Đặt **số agent tối đa** cho mỗi nhà cung cấp và giữ hàng đợi | người dùng tăng giảm chi tiêu được |

## Hạn mức và máy

- Mỗi gói có hạn mức (theo 5 giờ, theo tuần). Khoảng 40 agent mở cùng lúc đã làm cạn hạn mức 5 giờ, rồi **đứng
  yên mà không báo lỗi**. Sau khi mở agent, kiểm sau vài phút xem log có tiến không, và đọc log của công cụ
  chạy agent để tìm lỗi hạn mức.
- Giới hạn số việc nặng chạy cùng lúc (biên dịch), nếu không máy hết RAM.
- Đăng nhập có thể hết hạn giữa chừng. Công việc phải nằm trong commit để tiếp tục được.

## Báo cáo tiến độ cho trung thực

- Nói rõ số nào tự kiểm, số nào agent báo.
- Phần trăm theo khối lượng mã chỉ là ước lượng.
- Nói rõ đã chạy được từ đầu đến cuối hay chưa. Nhiều mảnh rời đạt test không có nghĩa là có sản phẩm. Nên
  dựng sớm **một đường đi hẹp xuyên suốt** (ví dụ dịch được `return 1+2`), rồi mở rộng dần. Đợt này làm ngược
  lại, đổ nhiều agent vào các bước tối ưu rời trước, nên rất lâu mới có thứ chạy từ đầu đến cuối.

## Danh sách kiểm trước khi mở nhiều agent

- [ ] Công cụ chuẩn chạy được cho từng việc, biên dịch sẵn
- [ ] Phần dùng chung đã viết và đã kiểm
- [ ] Đã có đường đi hẹp xuyên suốt, hoặc kế hoạch để có
- [ ] Đã chạy thử 2 đến 3 việc và sửa đề bài
- [ ] Hai việc song song không sửa chung file hay định dạng
- [ ] Mỗi việc đã kiểm là chưa ai làm và làm được
- [ ] Đã ghi phiên bản mã gốc dùng để đối chiếu, và công cụ chuẩn nằm ở chỗ không mất khi khởi động lại
- [ ] Có script kiểm, gộp, push
- [ ] Đã đặt số agent tối đa và biết hạn mức
