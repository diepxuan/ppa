# Nguồn gốc package trong DiepXuan PPA

**Đo ngày:** 2026-12-12, commit `c227478`
**Câu hỏi:** những package được build ở đây lấy nguồn từ đâu?

Trả lời ngắn: **repo này không build gì cả.** Nó là bản publish — chứa `.deb`
đã build sẵn, metadata reprepro và script cài đặt. Nguồn thật nằm ở **8 nơi
khác nhau**, thuộc 3 nhóm hoàn toàn khác nhau về bản chất: 6 nguồn nội bộ
DiepXuan build, 1 nguồn Microsoft, 1 nguồn Ubuntu.

---

## 1. Tổng quan: 57 package, 3 nhóm nguồn

Đếm theo tên package duy nhất trong `pool/`: **57**. Phân loại bằng trường
`Maintainer` trong control của từng `.deb`:

| Nhóm | Tên package | File `.deb` | Maintainer | Nguồn |
|---|---:|---:|---|---|
| **A. DiepXuan tự build** | **53** | 324 | `Tran Ngoc Duc <ductn@diepxuan.com>` | 6 nguồn nội bộ |
| **B. Microsoft** | 1 (`msodbcsql18`, 3 version) | 3 | `Microsoft SQL ODBC Team <mssql-odbc@microsoft.com>` | packages.microsoft.com |
| **C. Ubuntu** | 3 (`unixodbc`, `unixodbc-dev`, `odbcinst`) | 3 | `Ubuntu Developers <ubuntu-devel-discuss@lists.ubuntu.com>` | archive.ubuntu.com |

330 file `.deb` = 324 DiepXuan + 3 Microsoft + 3 Ubuntu. Khác số tên package
(57) vì mỗi tên có nhiều bản cho nhiều codename/arch.

Nhóm B và C **không build ở đây**. Chúng được kéo về qua tầng `Updates` của
reprepro (`conf/updates`, `conf/updates-ms`), rồi nằm trong `pool/` để
`apt install` phân giải được dependency.

---

## 2. Nhóm A — 53 tên package DiepXuan tự build

Đọc trường `Source:` trong từng `.deb` để biết package nào build từ source
package nào:

| Source package | Số binary package | Binary package | Build từ đâu |
|---|---:|---|---|
| `diepxuan` | 5 | `ductn`, `ductn-dbgsym`, `ductn-ll`, `lar`, `m2` | repo **`diepxuan/management`** |
| `php-sqlsrv` | 11 | `php-sqlsrv`, `php-sqlsrv-all-dev`, `php8.1..8.5-sqlsrv`, `-dbgsym` | `diepxuan/php-sqlsrv` |
| `php-pdo-sqlsrv` | 11 | `php-pdo-sqlsrv`, `-all-dev`, `php8.1..8.5-pdo-sqlsrv`, `-dbgsym` | `diepxuan/php-pdo_sqlsrv` |
| `php-runkit7` | 19 | `php-runkit7`, `-all-dev`, `php7.2..8.5-runkit7`, `-dbgsym` | `diepxuan/php-runkit7` |
| `ductn-ll` | 1 | `ductn-ll` | repo `diepxuan/management`, thư mục `packages/ductn-ll` |
| `ductn-lar` | 1 | `ductn-lar` | repo `diepxuan/management`, thư mục `packages/ductn-lar` |
| `ductn-m2` | 1 | `ductn-m2` | repo `diepxuan/management`, thư mục `packages/ductn-m2` |
| `diepxuan-archive-keyring` | 1 | `diepxuan-archive-keyring` | `diepxuan/diepxuan-archive-keyring` |
| `diepxuan-repositories` | 1 | `diepxuan-repositories` | repo `diepxuan/package-repositories` |

Cộng 8 source package trên (gồm `ductn-dbgsym` là package phụ của `diepxuan`)
ra 53 tên package, 324 file `.deb` sau khi tách codename × arch.

### 2.1 Phát hiện quan trọng — `ductn`, `lar`, `m2` build từ repo `management`

Dễ hiểu sai nhất: **`ductn` không có repo riêng.** Ba package `ductn`, `m2`,
`lar` đều có `Source: diepxuan` và build từ **cùng một repo** là
`diepxuan/management`.

Bằng chứng:

```bash
# control của repo nguồn khai 3 Package
$ grep '^Package:' /data/ductnd/src/debian/control
Package: ductn
Package: m2
Package: lar

$ dpkg-deb -f pool/main/d/diepxuan/lar_5.8.8+debian~13_all.deb Source
diepxuan
```

Submodule `src/diepxuan/management` trong repo này pin commit
`e0bc9450` — đúng commit **`chore(release): 5.8.8 — fleet dashboard + gossip
nhiều mạng (#67)`** của repo `management`. Khớp với `ductn` 5.8.8 trong
`pool/`. Nghĩa là con trỏ submodule đang phản ánh đúng bản đã publish.

### 2.2 `lar` và `m2` chỉ là transitional package

Đọc mô tả mới thấy bản chất:

```
Package: lar
Depends: ductn-lar
Description: Transitional package for ductn-lar
 This package safely migrates existing lar installations to ductn-lar.
```

`lar`/`m2` gần như rỗng — chỉ có `/usr/share/doc/lar/changelog.gz` và
`copyright`. Chúng tồn tại để chuyển người dùng cũ sang `ductn-lar`/`ductn-m2`.
Đây là lý do lỗi ở báo cáo tiến độ §5.0 nặng: package chuyển tiếp không có
đích đến thì cài hỏng.

### 2.3 `ductn-ll` / `ductn-lar` / `ductn-m2` — tách ra từ `management`

Ba wrapper này có `Source:` riêng (`ductn-ll`, `ductn-lar`, `ductn-m2`),
nhưng nằm **trong repo `management`** tại `packages/ductn-{ll,lar,m2}/debian/`.
Tách ra ở PR #52 `refactor(packaging): split wrapper source packages`.

Giá trị: chúng là wrapper mỏng, version `1.0.0+ppa~1`, `Depends: ductn`
không kèm version — nên luôn kéo `ductn` mới nhất của codename. Đây là chủ
đích, không phải publish thiếu (khác với giả định ban đầu trong báo cáo tiến độ
§5.6).

### 2.4 `php-*` — 3 repo, dùng chung template

`php-sqlsrv`, `php-pdo_sqlsrv`, `php-runkit7` là 3 repo riêng, mỗi repo build
9–19 binary package (một package cho mỗi phiên bản PHP × codename).

Cả 3 repo và `php-ext` đang pin **cùng một SHA `0d414223`**:

```bash
$ git submodule status | grep 0d414223
-0d414223 src/diepxuan/php-pdo_sqlsrv
-0d414223 src/diepxuan/php-runkit7
-0d414223 src/diepxuan/php-sqlsrv
-0d414223 src/php-ext
```

Kiểm trên GitHub, cùng một commit message:

```
diepxuan/php-sqlsrv:     0d41422 refactor: restructure debian files under module subdirectories (#12)
diepxuan/php-pdo_sqlsrv: 0d41422 refactor: restructure debian files under module subdirectories (#12)
diepxuan/php-runkit7:    0d41422 refactor: restructure debian files under module subdirectories (#12)
diepxuan/php-ext:        0d41422 refactor: restructure debian files under module subdirectories (#12)
```

Đây là hệ quả của việc `php-ext` là repo gốc chứa build system, 3 repo kia là
clone dùng chung cấu trúc. Cùng SHA **không phải lỗi** — cùng template, cùng
lần restructure.

---

## 3. Nhóm B và C — 4 package kéo từ ngoài

| Package | Version | Nguồn thật | Vào PPA bằng cách |
|---|---|---|---|
| `msodbcsql18` | 18.5.1.1-1 / 18.6.2.1-1 / 18.7.2.1-1 | packages.microsoft.com | `conf/updates` khối `<codename>-microsoft` |
| `unixodbc` | 2.3.11-3 | Ubuntu archive (`Source: unixodbc`) | `reprepro update` |
| `unixodbc-dev` | 2.3.11-3 | Ubuntu archive | `reprepro update` |
| `odbcinst` | 2.3.11-3 | Ubuntu archive | `reprepro update` |

Cơ chế: `conf/updates` khai 11 khối `Method: https://packages.microsoft.com/...`,
`conf/updates-ms` giới hạn danh sách package được lấy (`msodbcsql18`,
`unixodbc`, `odbcinst`, `libc6`, `libstdc++6`, `libkrb5-3`, `openssl`,
`debconf`, ...). reprepro tải index về `lists/` rồi copy `.deb` vào `pool/`.

Điểm cần biết: **chỉ 5/10 codename bật `Update`** (bullseye, bookworm, noble,
oracular, plucky). Đây chính là nguyên nhân gốc của lỗi thiếu `unixodbc`/
`odbcinst` trên bookworm/noble/oracular đã ghi ở báo cáo tiến độ §5.0b — index
Microsoft đã cache trong `lists/` **không có** hai package này cho các codename
đó, trong khi bullseye thì có.

---

## 4. 8 submodule — nguồn khai báo

`.gitmodules` khai 8 submodule. Nhưng **không phải submodule nào cũng build ra
package, và không phải package nào cũng có submodule.**

| Submodule | Repo | Build ra | Pin |
|---|---|---|---|
| `src/diepxuan/management` | diepxuan/management | `ductn`, `m2`, `lar`, `ductn-ll`, `ductn-lar`, `ductn-m2` | `e0bc9450` (5.8.8) |
| `src/diepxuan/php-sqlsrv` | diepxuan/php-sqlsrv | 11 package `php*-sqlsrv` | `0d414223` |
| `src/diepxuan/php-pdo_sqlsrv` | diepxuan/php-pdo_sqlsrv | 11 package `php*-pdo-sqlsrv` | `0d414223` |
| `src/diepxuan/php-runkit7` | diepxuan/php-runkit7 | 19 package `php*-runkit7` | `0d414223` |
| `src/diepxuan/diepxuan-archive-keyring` | diepxuan/diepxuan-archive-keyring | 1 package | `1d4438f` |
| `src/php-ext` | diepxuan/php-ext | không build trực tiếp — là build system cho `php-*` | `0d414223` |
| `src/runkit7` | diepxuan/runkit7 | không build trực tiếp — upstream cho `php-runkit7` | `7fc4af0` |
| `src/github` | diepxuan/.github | không build — chứa workflow dùng chung | `5986448` |

Chưa checkout trong workspace này (`git submodule status` trả `-<sha>`). Muốn
build phải `git submodule update --init --recursive` và có SSH key tới GitHub.

### 4.1 `management` — submodule có nhưng không có package tên `management`

Nghịch lý dễ nhầm: submodule tên `management`, nhưng **không có `.deb` nào tên
`management`**. Repo đó build ra `ductn`, `lar`, `m2`, và 3 wrapper. Xác nhận:

```bash
$ grep -h '^Package: management' dists/*/main/binary-*/Packages | wc -l
0
$ find pool -iname 'management*.deb' | wc -l
0
```

Vậy `README.md`, `TOOLS.md`, `docs/Packages.md` liệt kê package `management` là
**sai** — không phải "chưa publish" mà là **không tồn tại từ đầu**. Tên package
đã đổi thành `ductn` từ lâu.

---

## 5. Phát hiện phụ — `package-repositories` đã bị đổi tên

`docs/Packages.md` §3.1 khai package `diepxuan-repositories` build từ repo
`diepxuan/package-repositories`. Thực tế:

```bash
$ gh api repos/diepxuan/package-repositories --jq '.full_name'
diepxuan/diepxuan-archive-keyring
```

GitHub redirect: repo `package-repositories` đã được **đổi tên thành
`diepxuan-archive-keyring`**. Nhưng `pool/` lại có **cả hai** package
`diepxuan-archive-keyring` (1.0.3) và `diepxuan-repositories` (1.0.2) với nội
dung khác nhau — nên đây là hai package khác nhau, không phải một.

Cần Sếp xác nhận: `diepxuan-repositories` còn được build từ đâu, hay đã ngừng
phát triển và chỉ còn bản cũ trong `pool/`?

---

## 6. Bảng tra nhanh: package → nguồn

| Package | Nguồn |
|---|---|
| `ductn`, `ductn-dbgsym`, `lar`, `m2` | `diepxuan/management`, `src/debian/` |
| `ductn-ll`, `ductn-lar`, `ductn-m2` | `diepxuan/management`, `packages/ductn-*/debian/` |
| `php-sqlsrv*`, `php8.x-sqlsrv*` | `diepxuan/php-sqlsrv` |
| `php-pdo-sqlsrv*`, `php8.x-pdo-sqlsrv*` | `diepxuan/php-pdo_sqlsrv` |
| `php-runkit7*`, `php7.x/8.x-runkit7*` | `diepxuan/php-runkit7` |
| `diepxuan-archive-keyring` | `diepxuan/diepxuan-archive-keyring` |
| `diepxuan-repositories` | `diepxuan/package-repositories` (**đã đổi tên**, cần xác nhận) |
| `msodbcsql18` | packages.microsoft.com |
| `unixodbc`, `unixodbc-dev`, `odbcinst` | archive.ubuntu.com |

---

## 7. Cách tự kiểm lại

```bash
# Tổng số package và phân loại theo maintainer
for f in $(find pool -name '*.deb'); do
  dpkg-deb -f "$f" Package Maintainer
done | paste - - | sort -u | awk -F'\t' '{print $2}' | sort | uniq -c

# Package build từ source package nào
for f in $(find pool -name '*.deb'); do
  dpkg-deb -f "$f" Package Source 2>/dev/null
done | paste - - | sort -u

# Submodule pin vs version đã publish
git submodule status
dpkg-deb -f pool/main/d/diepxuan/ductn_5.8.8+debian~12_amd64.deb Version
```

Kỳ vọng: 53 tên package maintainer DiepXuan, 1 Microsoft, 3 Ubuntu (330 file .deb); `lar`/`m2`/
`ductn` cùng `Source: diepxuan`; submodule `management` pin `e0bc9450` khớp
`ductn` 5.8.8.
