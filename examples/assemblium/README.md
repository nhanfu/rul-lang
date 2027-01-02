# Các kernel của `assemblium` chuyển sang Rux

Nguồn: https://github.com/abedelez/assemblium, giấy phép MIT (xem `LICENSE`). Kiểm kê toàn dự án: `doc/design/assemblium.md`.

Đã chuyển: SHA-256 (`sha256.rux`) và ChaCha20 (`chacha20.rux`), theo cấu trúc các hàm trong `src/net/tls13.asm`. Cả hai build có chứng minh, đọc stdin, ghi stdout. Chưa chạy mã gốc của `assemblium`, nên chưa có số so trực tiếp với họ.

```sh
sh rux/bootstrap.sh
sh examples/assemblium/check.sh   # vector FIPS 180-4, RFC 8439, và so với sha256sum, openssl
sh examples/assemblium/bench.sh   # 256 MiB, cần gcc và openssl
```

## Thời gian (02/01/2027)

256 MiB, trung vị 11 lần, máy ảo x86-64 4 nhân có SHA-NI, AVX2, AVX-512. Thời gian gồm cả đọc và ghi.

| | SHA-256 (ms) | ChaCha20 (ms) |
|---|---:|---:|
| Rux | 971 | 650 |
| C, `gcc -O2` (`ref.c`) | 848 | 564 |
| OpenSSL, assembly chỉ dùng lệnh vô hướng | 660 | 409 |
| OpenSSL, assembly dùng SHA-NI hoặc vector | 187 | 89 |

- Với lệnh vô hướng, Rux chậm hơn C khoảng 1,15 lần và chậm hơn assembly viết tay 1,5 đến 1,6 lần.
- Khoảng cách lớn đến từ lệnh đặc biệt: assembly có SHA-NI hoặc vector nhanh hơn Rux 5 đến 7 lần.
- `sha256_compress` của `assemblium` chỉ dùng lệnh vô hướng; `chacha20_block` của họ dùng SSE2, mỗi lần một khối.

## Chỗ Rux phải viết vòng

- Không có `store_le32`: ChaCha20 ghi kết quả từng byte.
- Không có `u32`: mỗi phép cộng phải `& MASK32`.
- Không có vector: mười sáu từ của ChaCha20 là mười sáu biến `i64`.
- Không có mảng cục bộ: lịch thông điệp của SHA-256 là một vùng `arena`.
