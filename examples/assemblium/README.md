# Các kernel của `assemblium` chuyển sang Rux

Nguồn: https://github.com/abedelez/assemblium, giấy phép MIT (xem `LICENSE`). Kiểm kê toàn dự án: `doc/design/assemblium.md`.

Đã chuyển: SHA-256 (`sha256.rux`) và ChaCha20 (`chacha20.rux`), theo cấu trúc các hàm trong `src/net/tls13.asm`. Cả hai build có chứng minh, đọc stdin, ghi stdout. SHA-256 gọi `sha256_try` trước, CPU không có SHA-NI thì chạy các vòng viết bằng Rux. `asm/kernels.asm` chép nguyên `sha256_compress` và `chacha20_block` của họ để đo cùng một chương trình C (chỉ hai hàm này được chạy; không chạy script nào của dự án).

```sh
sh rux/bootstrap.sh
sh examples/assemblium/check.sh   # vector FIPS 180-4, RFC 8439, và so với sha256sum, openssl
sh examples/assemblium/bench.sh   # 256 MiB, cần gcc, nasm và openssl
```

## Thời gian (02/01/2027)

256 MiB, trung vị 15 lần, máy ảo x86-64 4 nhân có SHA-NI, AVX2, AVX-512. Thời gian gồm cả đọc và ghi (riêng đọc, ghi khoảng 35 ms). Giữa các lần chạy lệch tới khoảng 8%.

| | SHA-256 (ms) | ChaCha20 (ms) |
|---|---:|---:|
| Rux | 230 | 672 |
| Rux, không dùng `sha256_try` | 970 | |
| hàm của `assemblium`, gọi từ `ref.c` | 995 | 596 |
| C, `gcc -O2` (`ref.c`) | 845 | 654 |
| OpenSSL, assembly chỉ dùng lệnh vô hướng | 689 | 416 |
| OpenSSL, assembly dùng SHA-NI hoặc vector | 184 | 91 |

- SHA-256: `sha256_try` làm Rux nhanh hơn 4 lần trên CPU có SHA-NI, còn chậm hơn OpenSSL khoảng 1,25 lần. Không có SHA-NI thì ngang hàm của `assemblium`.
- ChaCha20: chậm hơn hàm của `assemblium` khoảng 1,1 lần (phần XOR của họ trong bảng này là C, không phải `chacha20_xor`), và hơn OpenSSL vector 7 lần.
- Đề xuất tiếp: `doc/design/simd-builtins.md`.

## Chỗ Rux phải viết vòng

- Không có `store_le32`: ChaCha20 ghi kết quả từng byte.
- Không có `u32`: mỗi phép cộng phải `& MASK32`.
- Không có vector: mười sáu từ của ChaCha20 là mười sáu biến `i64`.
- Không có mảng cục bộ: lịch thông điệp của SHA-256 là một vùng `arena`.
