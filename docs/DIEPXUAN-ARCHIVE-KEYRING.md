
> **Cập nhật 2026-12-20 — đã chốt và triển khai.** Package trở thành chủ sở
> hữu keyring thay vì chia quyền hay để `install.sh` làm chủ. Nội dung dưới
> đây giữ nguyên làm hồ sơ phân tích lúc 2026-12-12; các điểm đã đổi:
>
> - Package **chỉ ship** `/usr/share/keyrings/diepxuan.gpg` — file keyring
>   tĩnh trong repo nguồn (`src/keyrings/diepxuan.gpg`), không export từ
>   secret CI. Bỏ `etc/apt/sources.list.d/diepxuan.list` khỏi package;
>   `install.sh` sở hữu file đó, package không ghi/xoá.
> - `install.sh` không tự ghi keyring nữa: bootstrap qua index HTTPS (so
>   SHA256, fingerprint, verify InRelease bằng keyring trong `.deb`), rồi
>   cài `diepxuan-archive-keyring`.
> - `Description`, `README` đã sửa đúng chức năng DiepXuan PPA; `postinst`
>   chạy `apt-get update` khi PPA đã cấu hình.
> - `preinst`/`postrm` dùng `dpkg-maintscript-helper` để nâng cấp từ 1.0.3
>   giữ nguyên `sources.list` (không để lại obsolete conffile bị purge xoá).
> - Version: push/PR lấy từ `debian/changelog`; chỉ release/tag mới override.
> - Đề xuất ở §6 và phần "Mô tả vẫn nói Microsoft" ở §2: đã thực hiện, trừ
>   việc gộp/đổi tên hai package (chưa làm).

# diepxuan-archive-keyring — chức năng thực tế

**Phân tích ngày:** 2026-12-12
**Package:** `diepxuan-archive-keyring` 1.0.3, 8 bản build (4 Debian + 4 Ubuntu)
**Nguồn:** `diepxuan/diepxuan-archive-keyring` (trước đây tên `package-repositories`)

Trả lời ngắn: package này **cài source list của chính DiepXuan PPA**, không
phải Microsoft. Tên package, mô tả và README đều nói "Microsoft" — đó là tàn
dư của một lần đổi mục đích.

Phần cài Microsoft thật nằm ở package **khác**: `diepxuan-repositories` 1.0.2.
Đọc `postinst` của nó mới thấy logic tải `packages-microsoft-prod.deb`. Xem §5.

---

## 1. Thực tế package cài gì

Giải nén `diepxuan-archive-keyring_1.0.3+debian~12_all.deb`, chỉ có **4 file**:

```
/etc/apt/sources.list.d/diepxuan.list             89 byte
/usr/share/keyrings/diepxuan.gpg                1742 byte
/usr/share/doc/diepxuan-archive-keyring/changelog.gz
/usr/share/doc/diepxuan-archive-keyring/copyright
```

Nội dung `diepxuan.list`:

```text
deb [signed-by=/usr/share/keyrings/diepxuan.gpg] https://ppa.diepxuan.com/ bookworm main
```

Codename được **hardcode riêng cho từng bản build** — đúng 8 bản cho 8 codename:

| Bản build | Nội dung source list |
|---|---|
| `1.0.3+debian~11` | `https://ppa.diepxuan.com/ bullseye main` |
| `1.0.3+debian~12` | `https://ppa.diepxuan.com/ bookworm main` |
| `1.0.3+debian~13` | `https://ppa.diepxuan.com/ trixie main` |
| `1.0.3+ubuntu~18.04` | `https://ppa.diepxuan.com/ bionic main` |
| `1.0.3+ubuntu~20.04` | `https://ppa.diepxuan.com/ focal main` |
| `1.0.3+ubuntu~22.04` | `https://ppa.diepxuan.com/ jammy main` |
| `1.0.3+ubuntu~24.04` | `https://ppa.diepxuan.com/ noble main` |
| `1.0.3+ubuntu~25.04` | `https://ppa.diepxuan.com/ plucky main` |

Key trong `diepxuan.gpg` chính là key ký PPA:

```
pub rsa3072/7E0EC917A5074BD3 2023-03-13 [SC]
    Key fingerprint = C8BD 5D6C 638E 8A11 9389 2926 7E0E C917 A507 4BD3
uid Tran Ngoc Duc <ductn@diepxuan.com>
```

Trùng khớp 100% với `key.gpg` ở root repo và `install.sh`
(`EXPECTED_KEY_FINGERPRINT`).

**Kết luận:** package này làm đúng một việc — thay thế `install.sh` trong
trường hợp muốn cài bằng APT thay vì `curl | bash`.

---

## 2. Mâu thuẫn: tên và mô tả nói Microsoft

Metadata của package:

```text
Package: diepxuan-archive-keyring
Description: DiepXuan Microsoft APT repository setup
  This package adds Microsoft APT repository and GPG key to the system.
  It enables installation of msodbcsql18, unixodbc-dev and other
  Microsoft packages for PHP SQL Server extensions.
```

README của repo nguồn cũng vậy:

> Package `diepxuan-repositories` adds Microsoft APT repository to the system.
> This will: 1. Import Microsoft GPG key to `/usr/share/keyrings/microsoft-prod.gpg`
> 2. Add Microsoft APT repository to `/etc/apt/sources.list.d/microsoft-prod.list`

**Nhưng trong `.deb` không có một file Microsoft nào.** Kiểm chứng:

```bash
$ find . -iname '*microsoft*'
(không có kết quả)
$ cat /etc/apt/sources.list.d/diepxuan.list
deb [signed-by=/usr/share/keyrings/diepxuan.gpg] https://ppa.diepxuan.com/ bookworm main
```

Không có `microsoft-prod.gpg`, không có `microsoft-prod.list`, `postinst` rỗng:

```bash
#!/bin/bash
set -e
case "$1" in
configure) ;;
abort-upgrade|abort-remove|abort-deconfigure) ;;
esac
exit 0
```

Không chạy `apt-get update`, không import key, không ghi file. Toàn bộ việc
cài đặt chỉ là dpkg giải nén 2 file tĩnh.

---

## 3. Nguyên nhân mâu thuẫn — đổi mục đích giữa các version

Changelog kể đúng câu chuyện:

```text
diepxuan-archive-keyring (1.0.3) unstable
  * Package rename to diepxuan-archive-keyring

diepxuan-archive-keyring (1.0.2) unstable
  * Update Microsoft APT repository setup to follow Microsoft standard
  * Use packages.microsoft.com config package method
  * Support both Debian (8-13) and Ubuntu (14.04-26.04)

diepxuan-archive-keyring (1.0.0) unstable
  * Initial release.
  * Add Microsoft APT repository setup.
  * Import Microsoft GPG key.
```

Dòng thời gian:

1. **1.0.0–1.0.2** — package tên `diepxuan-repositories`, làm đúng như mô tả:
   cài Microsoft repo (`msodbcsql18`, `unixodbc-dev`) cho PHP SQL Server.
   Đây là lý do `conf/updates-ms` allowlist `msodbcsql18`, `unixodbc-dev`.
2. **1.0.3** — đổi tên thành `diepxuan-archive-keyring` và **đổi nội dung**:
   giờ cài source list của chính DiepXuan PPA. Tên mới đúng với nội dung mới.
   Logic Microsoft cũ **không bị xoá** — nó vẫn nằm trong `postinst` của
   `diepxuan-repositories` 1.0.2 (xem §5).
3. **Mô tả và README chưa được cập nhật theo.** `Description` của
   `diepxuan-archive-keyring` vẫn nói Microsoft, trong khi chính nó không còn
   làm việc đó.

Đây là nợ tài liệu, không phải lỗi chức năng — nhưng nghiêm trọng vì người
dùng đọc `apt show` sẽ tưởng package cài Microsoft repo.

---

## 4. Quan hệ với `install.sh`

Hai đường cài đặt **trùng mục đích**, khác cơ chế:

| | `install.sh` | `diepxuan-archive-keyring` |
|---|---|---|
| Cơ chế | `curl \| bash` | `apt install` |
| Tự dò codename | có (`/etc/os-release`) | không — hardcode lúc build |
| Kiểm fingerprint key | **có** — so với hằng số | không — key đã nằm trong `.deb` |
| Cài `ductn` | có (trừ `--repository-only`) | **không** |
| Chạy `apt-get update` | có | **không** (`postinst` rỗng) |
| Ghi đè `diepxuan.list` | có | có (là `conffile`) |

Chú ý: `diepxuan.list` được khai là `conffile`, nên nếu sửa tay apt sẽ hỏi
khi upgrade. Đây là thiết kế đúng.

Điểm yếu đáng kể: package **không chạy `apt-get update`**. Người dùng cài xong
phải tự chạy, nếu không `apt install ductn` tiếp theo sẽ không thấy package.
`install.sh` làm việc này, package thì không — README nguồn cũ có nhắc
`postinst` chạy update, nhưng `postinst` hiện tại rỗng.

---

## 5. Quan hệ với `diepxuan-repositories` — hai package, một gốc

Trong `pool/` có **cả hai**, và chúng làm **hai việc khác nhau**:

| | `diepxuan-repositories` 1.0.2 | `diepxuan-archive-keyring` 1.0.3 |
|---|---|---|
| File tĩnh | **không có** (chỉ doc) | `diepxuan.list` + `diepxuan.gpg` |
| `postinst` | **có logic** — tải `packages-microsoft-prod.deb`, `dpkg -i`, `apt-get update` | **rỗng** — chỉ `exit 0` |
| Việc thật | cài Microsoft repo | cài DiepXuan PPA repo |
| Codename có mặt | 5/10 | 8/10 |
| `copyright` trỏ | `package-repositories` | `package-repositories` |

Đọc `postinst` của `diepxuan-repositories` mới thấy nó chính là package
"Microsoft APT repository setup" đúng như mô tả cũ:

```bash
CONFIG_URL="https://packages.microsoft.com/config/${DIST_NAME}/${DISTRIB_VERSION_ID}/packages-microsoft-prod.deb"
curl -fsSL -o "$CONFIG_FILE" "$CONFIG_URL"
dpkg -i "$CONFIG_FILE"
apt-get update
```

Nên có một sự **hoán đổi chức năng** giữa hai package:

- `diepxuan-repositories` 1.0.2: **cài Microsoft repo** (đúng code, thiếu file tĩnh)
- `diepxuan-archive-keyring` 1.0.3: **cài PPA DiepXuan** (có file tĩnh, `postinst` rỗng)

Hai việc này cần cả hai — nhưng hiện tại chúng nằm ngược tên và ngược mô tả.

Cả hai cùng `copyright` trỏ `package-repositories`, và GitHub redirect repo đó
sang `diepxuan-archive-keyring` (xem `docs/PACKAGE-SOURCES.md` §5). Nên:

- `diepxuan-repositories` = tên cũ, 1.0.2, rỗng, **không nên dùng**.
- `diepxuan-archive-keyring` = tên mới, 1.0.3, làm việc thật.

Trong index, `diepxuan-archive-keyring` có mặt ở **8/10 codename**,
`diepxuan-repositories` chỉ **5/10** — phù hợp với việc bản cũ đã ngừng.

---

## 6. Có thực sự cần package này không

Đây là câu hỏi em nghĩ Sếp nên cân nhắc.

**Vấn đề logic:** package này cài source list trỏ về `ppa.diepxuan.com` — chính
là repo chứa package này. Nghĩa là để cài được nó, người dùng **phải đã có**
PPA trong source list rồi. Nó là bootstrap tự tham chiếu.

So sánh:

- Muốn cài `diepxuan-archive-keyring` qua APT → cần PPA trong sources.
- Có PPA trong sources → đã cần `install.sh` hoặc thao tác tay.
- Vậy package này chỉ hữu ích khi người dùng **đã** cấu hình PPA và muốn
  chuẩn hoá lại file `diepxuan.list` (ví dụ sau khi sửa tay, hoặc muốn
  downgrade key).

Nó **không** giải quyết bài toán bootstrap lần đầu — `install.sh` làm việc đó,
và làm tốt hơn vì có kiểm fingerprint.

**Đề xuất:** giữ package (nó hữu ích cho chuẩn hoá), nhưng:

1. Sửa `Description` của `diepxuan-archive-keyring` — bỏ chữ "Microsoft", nói
   rõ "DiepXuan PPA repository setup". Hiện tại mô tả **sai hoàn toàn** với
   nội dung.
2. Sửa README repo nguồn `diepxuan-archive-keyring` tương ứng.
3. Thêm `apt-get update` vào `postinst` của `diepxuan-archive-keyring` (hoặc
   nói rõ trong README là phải tự chạy).
4. Xem xét gộp hoặc đổi tên cho rõ: hiện `diepxuan-repositories` cài Microsoft,
   `diepxuan-archive-keyring` cài DiepXuan — ngược với tên gọi. Người dùng
   `apt install` theo tên sẽ nhận sai chức năng.

Điểm 1 và 4 là vấn đề định danh, sửa nhanh. Điểm 4 cần Sếp quyết vì ảnh
hưởng tên package đã publish.

---

## 7. Cách tự kiểm

```bash
cd /data/ppa
f=pool/main/d/diepxuan-archive-keyring/diepxuan-archive-keyring_1.0.3+debian~12_all.deb

# Chỉ 4 file, không có Microsoft
dpkg-deb -c "$f"

# Source list trỏ PPA DiepXuan
dpkg-deb -x "$f" /tmp/ak && cat /tmp/ak/etc/apt/sources.list.d/diepxuan.list

# Key trùng key.gpg ở root
gpg --show-keys --with-colons --fingerprint /tmp/ak/usr/share/keyrings/diepxuan.gpg \
  | awk -F: '$1=="fpr"{print $10; exit}'
gpg --show-keys --with-colons --fingerprint key.gpg | awk -F: '$1=="fpr"{print $10; exit}'

# postinst không làm gì
dpkg-deb -e "$f" /tmp/ak/DEBIAN && cat /tmp/ak/DEBIAN/postinst

# Mô tả vẫn nói Microsoft (mâu thuẫn)
dpkg-deb -f "$f" Description
```

Thêm phép so sánh hai package:

```bash
# archive-keyring: có file tĩnh, postinst rỗng
dpkg-deb -e pool/main/d/diepxuan-archive-keyring/diepxuan-archive-keyring_1.0.3+debian~12_all.deb /tmp/a3
wc -l /tmp/a3/postinst          # 11 dòng

# repositories: không file tĩnh, postinst có logic Microsoft
dpkg-deb -x pool/main/d/diepxuan-repositories/diepxuan-repositories_1.0.2+debian~13_all.deb /tmp/r2
dpkg-deb -e pool/main/d/diepxuan-repositories/diepxuan-repositories_1.0.2+debian~13_all.deb /tmp/r2/DEBIAN
grep -c 'packages.microsoft.com' /tmp/r2/DEBIAN/postinst   # > 0
```

Kỳ vọng: `archive-keyring` có 4 file tĩnh, source list `ppa.diepxuan.com`,
`postinst` chỉ `exit 0`, description chứa "Microsoft"; `repositories` không có
file tĩnh, `postinst` tải `packages.microsoft.com`.
