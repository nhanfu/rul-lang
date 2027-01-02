# `assemblium`: kiểm kê trước khi chuyển sang Rux

Ngày 02/01/2027. Nguồn: https://github.com/abedelez/assemblium tại `67c98aa`. Mục tiêu người dùng đặt: chuyển sang Rux để xem trình biên dịch cần thêm gì, nhắm tốc độ gần assembly.

Cách làm: đọc mã và đếm bằng một script riêng (không nằm trong kho). Không build, không chạy chương trình hay script nào của dự án. Các con số hiệu năng trong README của họ chưa được kiểm.

## 1. Giấy phép

MIT, `Copyright (c) 2026 Assemblium Contributors`. Được chuyển đổi và phát hành lại nếu giữ nguyên thông báo bản quyền và giấy phép. Không thấy thông báo bản quyền của bên thứ ba trong `src/`; `brotli_dict.inc` là từ điển của RFC 7932, và `render/font.asm` chứa dữ liệu phông không ghi nguồn.

## 2. Kích thước

Trình duyệt viết hoàn toàn bằng NASM x86-64: 74 file `.asm`, 265 nghìn dòng (khoảng 200 nghìn dòng lệnh, 8 nghìn dòng dữ liệu, còn lại là chú thích và dòng trống), khoảng 1900 hàm. README ghi 78 file, hơn 269 nghìn dòng.

| Thư mục | Dòng | Dòng lệnh | Nội dung |
|---|---:|---:|---|
| `src/render` | 96 759 | 72 074 | layout, vẽ, phông, ảnh, video, âm thanh AAC, PDF, WebGPU, devtools |
| `src/js` | 61 993 | 49 440 | máy ảo JavaScript (25 nghìn dòng), thư viện chuẩn, WASM, hai JIT |
| `src/net` | 48 640 | 35 647 | TLS 1.3, QUIC, HTTP/2 và 3, X.509, nén, CDP, MCP |
| `src/dom` | 24 473 | 19 377 | HTML, CSS |
| `src/sys` (cả Windows, macOS) | 22 900 | 15 953 | syscall, cửa sổ, luồng, sandbox, lưu trữ |
| còn lại | 10 399 | 7 807 | `main.asm`, `mem.asm`, `util.asm`, markdown, audio |

Phần `sys/win64` và `sys/macos` (14 nghìn dòng) không cần cho đích Linux.

## 3. Lệnh đặc biệt

| Loại | Số lệnh | Ở đâu |
|---|---:|---|
| SSE2 vector (packed) | khoảng 1000 | `svg` 183, `webgpu` 154, `quic` 121, `fb` 111, `webgl` 78, `media/audio` 74, `tls13` 57, `h264` 52, `vp8` 49, `ttf` 37 |
| số thực vô hướng trên thanh ghi `xmm` | khoảng 4300 | `svg`, `pdf_view`, `webgl`, `css`, `ttf` |
| AVX | 55 | chỉ `webgpu` |
| AES-NI, PCLMULQDQ | 24 | chỉ `quic` (AES-GCM); có đường phần mềm khi CPU không có |
| `mul`, `adc`, `sbb`, `div` | khoảng 300 | `tls13` (X25519, Poly1305), `x509` (số lớn), `layout`, `css` |
| `bswap` | khoảng 175 | đọc số big-endian trong các giao thức và định dạng |
| `rep movs/stos` | 30 | chép, điền vùng nhớ |
| `lock` và tương tự | khoảng 140 | luồng, đếm cấp phát |

Không có lệnh SHA: SHA-256 và SHA-384 là mã vô hướng thường.

## 4. Quy ước gọi

- Ghi trong README và đầu file: nội bộ dùng System V AMD64; nhiều hàm chú thích `name(rdi=.., rsi=..) -> rax` và liệt kê thanh ghi bị ghi đè.
- Thực tế có quy ước riêng: khoảng 155 hàm đọc `rbx` (hoặc `r15`, `r13`) mà người gọi đã đặt sẵn, dùng như con trỏ ngữ cảnh: `layout` (`rbx` = ngữ cảnh, `r13` = nút DOM), `webgpu`, hai JIT, `regex` (`rbx`), `js/modules` (`r15`), `jpeg` (`rbx` = trạng thái). Số này do script đoán, đã đọc xác nhận ở `jpeg` và `layout`.
- Sang Rux, con trỏ ngữ cảnh thành tham số vùng nhớ hoặc vùng toàn cục, nên không cần quy ước riêng; cái mất là thanh ghi được giữ suốt chuỗi lời gọi.

## 5. Phần nóng

Chọn theo việc hàm làm, chưa đo bằng profiler. "Lệnh" là số lệnh tĩnh của hàm.

| Nhóm | File | Hàm (số lệnh) | Lệnh đặc biệt |
|---|---|---|---|
| mã hóa | `net/tls13` | `sha256_compress` (107), `chacha20_block` (55), `poly1305_block` (81), `fe_mul` (90), `fe_reduce`, `x25519_scalarmult` | SSE2 ở ChaCha20; `mul`, `adc` |
| mã hóa | `net/quic` | `aes128_ecb_block` (258), `ghash_mul_pclmul` (61), bản phần mềm tương ứng | AES-NI, PCLMULQDQ |
| mã hóa | `net/x509`, `net/mlkem768` | `bn_mont_mul` (107), `sha384_compress`, `keccak_f1600` (128), `mlkem_ntt`, `mlkem_inv_ntt` | `mul`, `adc` |
| giải nén | `net/inflate`, `net/brotli` | `inflate_raw` (306), `huff_decode` (36, đọc từng bit), `crc32_compute`, `adler32_compute`, `br_huff_decode` | `rep` |
| video | `render/h264` | `cabac_dec_bin` (50) và `cabac_read_bit` (mỗi lần một bit), `h264_mc_luma` (369), `h264_idct4x4_add`, `h264_deblock_*_seg`, `h264_pred_*`, `h264_yuv420_to_bgra` | SSE2 ở đổi màu và dự đoán |
| video, ảnh | `render/vp8`, `jpeg`, `png` | `vp8_idct4x4_add`, `vp8_loop_filter`, `vp8_yuv420_to_bgra`, `_jpeg_idct_1d`, `_jpeg_huff_decode`, `_jpeg_refill_bits`, `png_decode` | SSE2 ở đổi màu |
| âm thanh | `render/aac` | `aac_imdct` (133), `aac_huff_decode` | SSE2 số thực |
| điểm ảnh | `render/fb`, `ttf` | `fb_fill_rect`, `_fb_blend_px`, `fb_blit_alpha_mask`, `fb_blit_image_scaled`, tô gradient, `fb_draw_box_shadow`, `_ttf_rasterize_slot` | SSE2 |
| HTML, CSS | `dom/html`, `dom/css` | `html_scan_byte` (SSE2 và `bsf`), `html_decode_arena`, `css_selector_matches`, `css_match_compound` | SSE2 |
| JavaScript, WASM | `js/vm`, `js/wasm` | trình thông dịch | lớn, để sau |

## 6. Rux đang thiếu gì

Suy từ danh sách trên và những gì Rux có hôm nay; chưa viết thử kernel nào để xác nhận.

| Thiếu | Ảnh hưởng | Ghi chú |
|---|---|---|
| vector số nguyên (16, 32 byte) | đổi màu, tô, trộn điểm ảnh, ChaCha20, quét HTML | lớn nhất: hầu hết mã SSE2 ở trên |
| cộng có nhớ (`adc`) | X25519, Poly1305, số lớn | Rux đã có `mul_high_u`; `adc` viết được bằng so sánh nhưng dài hơn |
| builtin AES, PCLMULQDQ | AES-GCM | đường phần mềm của họ chuyển được ngay |
| số 32 bit tự cuộn | SHA-256, ChaCha20 | Rux chỉ có `u32` được chứng minh trong khoảng, phải `& MASK32` |
| đếm bit 0 (`bsf`), `bswap` rời | quét, đọc dòng bit | Rux có `load_be32`, `find_byte3` |

Các việc backend đã nêu trong `perf-x64.md` (bớt lệnh thừa, dùng thêm thanh ghi) cũng áp dụng ở đây.

## 7. Thứ tự đề xuất

1. SHA-256, ChaCha20, Poly1305, X25519: nhỏ, tự đứng được, dự án có sẵn vector kiểm thử (`tests/crypto_vectors.asm`).
2. `inflate`, CRC-32, Adler-32, rồi Brotli.
3. Vòng điểm ảnh của `fb`, rồi IDCT và đổi màu YUV.
4. Quét HTML, khớp selector CSS.

Mỗi kernel: chuyển sang Rux, dịch bản gốc bằng `nasm`, gọi cả hai trên cùng dữ liệu, ghi thời gian và số lệnh. Phần còn lại của trình duyệt chỉ chuyển sau khi các số này ổn.
