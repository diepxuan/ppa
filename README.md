# DiepXuan PPA

DiepXuan PPA là repository APT chính thức để phát hành các package Debian/Ubuntu của DiepXuan.

Repository public:

```text
https://ppa.diepxuan.com
```

Mục tiêu của repo này là cung cấp một cách cài đặt ổn định, dễ kiểm tra và an toàn cho các package nội bộ, package hạ tầng và PHP extension cần dùng trong hệ sinh thái DiepXuan.

## Cài đặt nhanh

Cài repository và package `ductn`:

```bash
curl -fsSL https://ppa.diepxuan.com/install.sh | bash
```

Hoặc dùng `wget`:

```bash
wget -qO- https://ppa.diepxuan.com/install.sh | bash
```

Nếu chỉ muốn thêm repository mà chưa cài package:

```bash
curl -fsSL https://ppa.diepxuan.com/install.sh | bash -s -- --repository-only
```

Sau đó cài package khi cần:

```bash
sudo apt install ductn
```

## Package tiêu biểu

Một số package được phát hành qua PPA này:

- `ductn` — CLI chính
- `ductn-ll`, `ductn-lar`, `ductn-m2` — wrapper lệnh
- `lar`, `m2` — transitional, chuyển sang `ductn-lar`/`ductn-m2`
- `diepxuan-archive-keyring` — cấu hình PPA cho APT
- `diepxuan-repositories` — cấu hình Microsoft repo
- `php-sqlsrv`, `php-pdo_sqlsrv`, `php-runkit7` — PHP extensions

Danh sách package khả dụng khác nhau theo distro và codename; xem
[docs/Packages.md](docs/Packages.md) để biết version thật của từng codename.

## Hệ điều hành hỗ trợ

Repository được tổ chức theo Debian/Ubuntu codename.

Ví dụ các codename đang được dùng:

| Hệ điều hành | Codename |
| --- | --- |
| Debian 10 | `buster` (không build được — EOL 2024-06-30) |
| Debian 11 | `bullseye` |
| Debian 12 | `bookworm` |
| Debian 13 | `trixie` |
| Ubuntu 18.04 | `bionic` |
| Ubuntu 20.04 | `focal` |
| Ubuntu 22.04 | `jammy` |
| Ubuntu 24.04 | `noble` |
| Ubuntu 24.10 | `oracular` |
| Ubuntu 25.04 | `plucky` |

`install.sh` tự phát hiện codename từ `/etc/os-release` hoặc `/etc/lsb-release`.

## Bảo mật repository

APT repository được ký bằng GPG key sau:

```text
Key ID:      7E0EC917A5074BD3
Fingerprint: C8BD 5D6C 638E 8A11 9389 2926 7E0E C917 A507 4BD3
```

Installer sẽ:

1. Tải `InRelease` + index của đúng codename/architecture từ `https://ppa.diepxuan.com`.
2. Lấy `.deb` của `diepxuan-archive-keyring` từ index, đối chiếu SHA256.
3. Trích keyring trong `.deb`, kiểm fingerprint với hằng số ghim.
4. Xác minh chữ ký `InRelease` bằng chính keyring đó, rồi đối chiếu SHA256 của index với digest trong `Release` đã ký.
5. Cài `diepxuan-archive-keyring` bằng `apt` — keyring tại `/usr/share/keyrings/diepxuan.gpg` do **package** quản lý (`dpkg -S` báo package).
6. Ghi APT source vào `/etc/apt/sources.list.d/diepxuan.list` (file này do installer sở hữu, package không ghi/xoá).
7. Chạy `apt-get update`.

Điểm quan trọng: keyring là artifact cố định do package `diepxuan-archive-keyring` ship, không sinh lại mỗi lần build (binding signature không đổi). Installer không tự ghi keyring; nó cài package và để package làm việc đó.

Kiểm tra keyring trên máy:

```bash
dpkg -S /usr/share/keyrings/diepxuan.gpg
gpg --show-keys --with-fingerprint --keyid-format long /usr/share/keyrings/diepxuan.gpg
```

## Kiểm tra nhanh

Kiểm tra key public:

```bash
curl -fsSL https://ppa.diepxuan.com/key.gpg | gpg --show-keys --with-fingerprint --keyid-format long
```

Kiểm tra keyring đã cài trên máy:

```bash
gpg --show-keys --with-fingerprint --keyid-format long /usr/share/keyrings/diepxuan.gpg
```

Kiểm tra source list:

```bash
cat /etc/apt/sources.list.d/diepxuan.list
```

Ví dụ với Debian 12 Bookworm:

```text
deb [signed-by=/usr/share/keyrings/diepxuan.gpg] https://ppa.diepxuan.com bookworm main
```

## Xử lý lỗi phổ biến

Nếu gặp lỗi:

```text
NO_PUBKEY 7E0EC917A5074BD3
```

Chạy lại installer ở chế độ chỉ cấu hình repository:

```bash
curl -fsSL https://ppa.diepxuan.com/install.sh | bash -s -- --repository-only
sudo apt-get update
```

Nếu máy đang có keyring cũ hoặc keyring bị ghi đè, installer sẽ tự cài lại
package để trả file về bản của package:

```bash
curl -fsSL https://ppa.diepxuan.com/install.sh | bash -s -- --repository-only
sudo apt-get update
```

Không nên xoá tay keyring: nó thuộc sở hữu của package, muốn reset thì
`sudo apt-get install --reinstall diepxuan-archive-keyring`.

Xem hướng dẫn chi tiết tại:

- `docs/INSTALL.md`
- `docs/TROUBLESHOOTING.md`

## Tài liệu dành cho maintainer

- `docs/INSTALL.md`: hướng dẫn cài đặt và kiểm tra repository.
- `docs/TROUBLESHOOTING.md`: xử lý lỗi APT/GPG thường gặp.
- `docs/MAINTAINER.md`: quy trình kiểm tra script và tài liệu trước khi phát hành.

## Phát triển

Kiểm tra syntax script:

```bash
bash -n install.sh
```

Kiểm tra fingerprint key public:

```bash
curl -fsSL https://ppa.diepxuan.com/key.gpg | gpg --show-keys --with-colons --fingerprint | awk -F: '$1 == "fpr" {print $10; exit}'
```

Kỳ vọng:

```text
C8BD5D6C638E8A11938929267E0EC917A5074BD3
```

Mọi thay đổi nên đi qua branch riêng, commit rõ ràng và PR để review trước khi merge.
