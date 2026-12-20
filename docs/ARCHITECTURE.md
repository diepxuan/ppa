# ARCHITECTURE - Kiến trúc DiepXuan PPA

Tài liệu này mô tả kiến trúc repo `ppa`: repo này chứa gì, phần nào là nguồn,
phần nào là output, và dữ liệu đi qua những tầng nào trước khi tới máy người dùng.

Số liệu trong tài liệu đo tại commit `1c67916` ngày 2026-12-12.

---

## 1. Tổng quan

DiepXuan PPA là một APT repository tĩnh, phục vụ tại https://ppa.diepxuan.com.

Điểm dễ hiểu sai nhất: **repo này không chứa mã nguồn của package.** Repo này là
bản publish — nó chứa `.deb` đã build, metadata `reprepro` và script cài đặt.
Mã nguồn của từng package nằm trong git submodule (xem §4).

```
┌──────────────────────────────────────────────────────────────┐
│  repo ppa (repo này) — bản publish, KHÔNG build tại đây       │
│                                                              │
│  conf/     cấu hình reprepro (distributions, updates)         │
│  db/       database reprepro (packages.db, checksums.db)      │
│  dists/    10 codename × 3 arch = index APT đã ký             │
│  pool/     330 file .deb, 159 MB                              │
│  lists/    index Microsoft đã cache (cho Updates)              │
│  keyrings/ public key Microsoft + diepxuan                    │
│  key.gpg   public signing key  (7E0EC917A5074BD3)             │
│  install.sh  installer cho người dùng cuối                    │
│  src/      8 submodule → trỏ sang repo nguồn                  │
└───────────────────────────┬──────────────────────────────────┘
                            │ HTTPS
                            ▼
                  apt-get trên máy Debian/Ubuntu
```

Kích thước: working tree 154 MB, `.git` 862 MB, tổng 1015 MB. `.git` lớn hơn
working tree vì mỗi lần publish sinh commit mới chứa binary `.deb`; 253/390
commit là auto-commit của CI. Phương án giảm dung lượng: `docs/GIT-SIZE.md`.

---

## 2. Ranh giới nguồn và output

| Đường dẫn | Sửa tay? | Vai trò |
|---|---|---|
| `conf/` | Có | Cấu hình reprepro — nguồn sự thật về distro, arch, component |
| `install.sh` | Có | Installer người dùng cuối |
| `README.md`, `docs/`, `AGENTS.md`, `TOOLS.md` | Có | Tài liệu và protocol |
| `.github/workflows/` | Có | CI |
| `src/` | Không trực tiếp | Submodule, chỉ cập nhật con trỏ commit |
| `pool/` | **Không** | reprepro ghi khi `includedeb` |
| `dists/` | **Không** | reprepro sinh và ký khi `export` |
| `db/` | **Không** | Database reprepro |
| `lists/` | **Không** | `reprepro update` ghi cache index Microsoft |

Quy tắc: sửa `pool/`, `dists/`, `db/` bằng tay là sai. Chúng sinh từ
`reprepro includedeb` rồi `reprepro export`.

Kiểm tra tính nhất quán đã chạy tại 2026-12-12:

```
330 file .deb trong pool  ↔  330 dòng Filename trong index   → 0 thiếu, 0 thừa
30 cặp dists/<codename>/main/binary-*/Packages  ↔  .gz        → 0 lệch
10/10 InRelease                                               → Good signature
```

---

## 3. Cấu trúc thư mục

```text
ppa/
├── conf/
│   ├── distributions    10 codename, SignWith 7E0EC917A5074BD3
│   ├── updates          11 khối Updates kéo từ packages.microsoft.com
│   ├── updates-ms       allowlist package lấy từ Microsoft
│   └── options          verbose, ask-passphrase
├── db/                  packages.db, checksums.db, references.db, release.caches.db
├── dists/<codename>/    InRelease, Release, Release.gpg, main/binary-<arch>/
├── pool/main/<letter>/<package>/<package>_<version>_<arch>.deb
├── lists/               *_microsoft_*_Packages + _<codename>_lastseen
├── keyrings/            MicrosoftGPGKey*.gpg, microsoft*.asc (verify upstream)
│                        diepxuan.gpg = keyring PPA, cùng bytes key.gpg
├── key.gpg              public key publish cho client (cố định)
├── Release.gpg          chữ ký của chính file key
├── install.sh           installer, có kiểm tra fingerprint
├── src/                 8 submodule (xem §4)
├── docs/                INSTALL, TROUBLESHOOTING, MAINTAINER,
│                        Packages, Package-Build-Process, ARCHITECTURE, PROGRESS
└── .github/workflows/   main.yml, gpgsetup.yml
```

---

## 4. Submodule — nguồn package

8 submodule, tất cả trỏ repo `diepxuan/*`. Path thực tế lấy từ `.gitmodules`:

| Path | Repo |
|---|---|
| `src/diepxuan/management` | diepxuan/management |
| `src/diepxuan/diepxuan-archive-keyring` | diepxuan/diepxuan-archive-keyring |
| `src/diepxuan/php-sqlsrv` | diepxuan/php-sqlsrv |
| `src/diepxuan/php-pdo_sqlsrv` | diepxuan/php-pdo_sqlsrv |
| `src/diepxuan/php-runkit7` | diepxuan/php-runkit7 |
| `src/runkit7` | diepxuan/runkit7 |
| `src/php-ext` | diepxuan/php-ext |
| `src/github` | diepxuan/.github (chứa workflow dùng chung) |

Chưa checkout trong workspace này (`git submodule status` trả `-<sha>`). Muốn
build cần `git submodule update --init --recursive` và quyền SSH tới GitHub.

Lưu ý: `src/diepxuan/repositories` **không phải** submodule. Package
`diepxuan-repositories` được publish sẵn trong `pool/`, nhưng repo
`diepxuan/package-repositories` không được khai báo trong `.gitmodules`.
Đây là lệch giữa tài liệu cũ và thực tế — xem `docs/PROGRESS-2026-12-12.md` §4.

---

## 5. Luồng build và publish

Ba giai đoạn, mỗi giai đoạn một workflow khác nhau:

```
[1] Build & Test            [2] Publish              [3] Repository Update
repo nguồn (submodule)      cập nhật con trỏ          build đa OS + reprepro
build.sh + dpkg-buildpackage  submodule trong ppa      .deb vào pool/ + dists/
        │                          │                          │
        └── .deb, .dsc ────────────┴──────────────────────────┘
                                                              ▼
                                                    commit "Auto-commit add
                                                    .deb files to APT repository"
```

| Giai đoạn | Workflow | Chạy ở đâu |
|---|---|---|
| 1. Build & Test | `src/diepxuan/<package>/.github/workflows/main.yml`, gọi `src/build.sh` **bên trong repo nguồn** | repo nguồn |
| 2. Publish | `src/github/.github/workflows/debian-package-publish.yml` | repo nguồn |
| 3. Repository Update | `src/github/.github/workflows/debian-package-ppa.yml`, orchestrate bởi `.github/workflows/main.yml` | repo này |

`.github/workflows/main.yml` ở repo này là bộ điều phối của giai đoạn 3:

1. `detect-changes` — đọc `git submodule status`, lọc `src/diepxuan/*`, so
   `git diff origin/main...HEAD`. `workflow_dispatch` thì build tất cả.
2. `package-build` — matrix **không giới hạn song song**, gọi workflow dùng
   chung `diepxuan/.github/.github/workflows/debian-package-ppa.yml@main` với
   `module: ${{ matrix.package }}`.
3. Secrets cần: `GPG_KEY`, `GPG_KEY_ID`, `GIT_COMMITTER_EMAIL`, `SSH_ID_RSA`.

### Script build nằm ở đâu

Có **8** `build.sh` trong workspace, chia 4 nhóm khác nhau:

| Nhóm | File | Dòng | Sync |
|---|---|---:|---|
| wrapper | `ductn-lar`, `ductn-m2` (2 bản chỉ khác tên) | 394 | tay |
| tổng hợp | `management` | 767 | — |
| php | `php-ext` + `php-sqlsrv`, `php-pdo_sqlsrv`, `php-runkit7` | 643 | 1 nguồn: `php-ext` |
| keyring | `diepxuan-archive-keyring` | 436 | — |

Số dòng luôn chạy được bằng `wc -l`, nên đừng ghi cứng cho cả file — dòng
trong bảng chỉ là snapshot. Mọi `build.sh` của module nằm ở
`<module>/src/build.sh`; `debian/` cũng nằm dưới `src/` (đã chuyển từ commit
`0d41422`, 2026-05-02).

Nhóm php có **một nguồn**: `diepxuan/php-ext`. Phát hiện dữ kiện, không đoán:
`.github/workflows/main.yml` của `php-ext` có job `package-sync`, trên push vào
`main` thì push sang 3 repo con, còn push ở repo con thì merge về. Đã kiểm chứng
bằng run `50278349887`: sau khi merge vào `php-ext`, 3 repo con nhận đúng commit
đó và `src/php-ext` + 3 submodule php trong repo này được bump trong một commit
sync. Workflow này trước đây chạy **cả trên `pull_request`** (run
`25239075578`, event=pull_request, package-sync success) nên đã bị chặn lại.

`src/diepxuan/build.sh` (bản cũ, dput lên Launchpad, không workflow nào gọi)
đã bị **xoá**. Nó còn hỏng với layout hiện tại: còn dùng đường dẫn
`$source_dir/debian/changelog` trong khi mọi module đã chuyển thành
`src/debian/`, và `set -e` khiến script chết ngay ở bước đọc changelog
(thực đo: `dpkg-parsechangelog` exit 25). Nếu cần xem lại, lấy từ lịch sử git
(commit cuối là `c064eff`, 2026-04-21).

`dput` lên Launchpad `caothu91ppa` đã bị tắt ở mọi nơi (`DPUT_ENABLED=false` ở
`management`, `php-ext`, `diepxuan-archive-keyring`; `ductn-lar`/`ductn-m2` bỏ
hẳn). Kênh publish duy nhất là reprepro trong repo này.

---

## 6. Mô hình dữ liệu APT

Đơn vị tổ chức là **codename**, không phải version số. Mỗi codename là một
`Suite` độc lập trong `conf/distributions`:

```
Codename: noble
Architectures: amd64 arm64 i386
Components: main
Update: noble-microsoft
SignWith: 7E0EC917A5074BD3
```

10 codename đang cấu hình:

| Nhóm | Codename |
|---|---|
| Debian | buster, bullseye, bookworm, trixie |
| Ubuntu | bionic, focal, jammy, noble, oracular, plucky |

Client dùng một dòng source:

```text
deb [signed-by=/usr/share/keyrings/diepxuan.gpg] https://ppa.diepxuan.com <codename> main
```

Vì vậy cùng một version package phải build lại cho từng codename. Hệ quả trực
tiếp: version trong `pool/` luôn có hậu tố `+<distrib>~<release>`, ví dụ
`5.8.8+ubuntu~24.04`, `5.8.8+debian~13`.

Một package có mặt ở nhiều arch sẽ có nhiều hơn một file `.deb` cho mỗi
codename. `all` chỉ build một lần.

---

## 7. Chain of trust GPG

```
key.gpg (public, commit trong repo)
   │ fingerprint C8BD5D6C638E8A11938929267E0EC917A5074BD3
   │ key ID 7E0EC917A5074BD3, RSA 3072, tạo 2023-03-13, không hết hạn
   ▼
install.sh  ── tải key.gpg, so fingerprint với hằng số hardcode
   │           sai → exit 1, không cài gì
   ▼
/usr/share/keyrings/diepxuan.gpg
   │
   ▼
apt-get  ── verify dists/<codename>/InRelease
```

Đã xác minh tại 2026-12-12:

```
key.gpg                              → C8BD5D6C638E8A11938929267E0EC917A5074BD3
keyrings/diepxuan.gpg                → C8BD5D6C638E8A11938929267E0EC917A5074BD3
install.sh EXPECTED_KEY_FINGERPRINT  → C8BD5D6C638E8A11938929267E0EC917A5074BD3
package diepxuan-archive-keyring      → cùng keyring (file tĩnh src/keyrings/)
dists/*/InRelease                    → 10/10 Good signature
```

Sở hữu (từ 2026-12-20):

- `diepxuan-archive-keyring` **sở hữu keyring** `/usr/share/keyrings/diepxuan.gpg`.
  Keyring là file tĩnh trong repo nguồn, không export từ secret CI → binding
  không đổi giữa các lần build (sqv Debian 13 đòi binding có hiệu lực tại thời
  điểm chữ ký InRelease).
- `install.sh` **sở hữu** `/etc/apt/sources.list.d/diepxuan.list`, và cài
  package để lấy keyring. Package không ship/ghi/xoá file sources.list.
- `install.sh` bootstrap khi chưa có PPA: tải InRelease + index HTTPS, lấy
  `.deb`, so SHA256, trích keyring, so fingerprint với hằng số ghim, verify
  chữ ký InRelease bằng keyring đó + hash index khớp digest đã ký, rồi
  `apt-get install` (resolve dependency; `--reinstall` nếu keyring lệch).
- `gpg-setup` action **không** export key.gpg nữa; `gpgsetup.yml` cũng không
  export — key công khai chỉ đổi khi sửa file tĩnh + bump package.

Cấm commit private key. `key.gpg`, `Release.gpg`, `keyrings/*.gpg` đều là
public key — commit bình thường.

---

## 8. Tầng Updates — kéo package Microsoft

PPA không tự build `msodbcsql18`, `unixodbc`, `odbcinst`. Nó kéo từ
packages.microsoft.com qua cơ chế `Updates` của reprepro:

```
conf/updates      11 khối: <codename>-microsoft, Method trỏ Microsoft prod
conf/updates-ms   allowlist: msodbcsql18, unixodbc-dev, libc6, libstdc++6,
                  libkrb5-3, openssl, debconf, unixodbc, odbcinst
```

Chỉ 5/10 codename bật `Update` (bullseye, bookworm, noble, oracular, plucky).
5 codename còn lại bị comment: buster, trixie, bionic, focal, jammy.

Điểm cần biết:

- `trixie-microsoft` (từ 2026-12-20) dùng
  `VerifyRelease: EB3E94ADBE1229CF|EE4D7792F748182B` — cả hai key có trong
  `keyrings/` và được publish job import vào `GNUPGHOME`; không còn
  `blindtrust`.
- `lists/` giữ index Microsoft đã tải (`*_microsoft_*_Packages`) và file
  `_<codename>_lastseen` để reprepro biết đã xử lý tới đâu. 5 file lastseen
  khớp đúng 5 codename bật Update.

reprepro không có option chọn keyring theo distribution: nó dùng **toàn bộ**
key trong `GNUPGHOME` để verify Release upstream (`VerifyRelease`) và secret
key trong đó để ký Release/InRelease (`SignWith: 7E0EC917A5074BD3`). Vì vậy
keyring Microsoft được import vào cùng `GNUPGHOME` với secret key PPA
(action `gpg-setup` import secret key vào `~/.gnupg`).

---

## 9. Workflow CI thực tế

Chỉ có 2 file, khác với danh sách trong tài liệu cũ:

| File | Vai trò | Trigger |
|---|---|---|
| `main.yml` | Điều phối build matrix theo submodule thay đổi | push/PR `main`, `workflow_dispatch` |
| `gpgsetup.yml` | Gia hạn GPG key (không export key.gpg — key công khai là artifact cố định) | chỉ `workflow_dispatch` |

`main.yml` bỏ qua path `**.md`, `docs/**`, chính nó. `concurrency` cancel
theo ref. `package-build` cần `contents: write` để CI commit `.deb` trở lại.

---

## 10. Ràng buộc kỹ thuật

| Ràng buộc | Hệ quả |
|---|---|
| Repo chứa binary `.deb` | clone 1015 MB; lịch sử phình mỗi lần publish. Muốn nhẹ phải đổi cách lưu trữ, không phải `git gc`. Xem `docs/GIT-SIZE.md` |
| `.deb` trong git | mỗi publish sinh commit mới, 253/390 commit là auto-commit |
| `SignWith` một key duy nhất | key hết hạn hoặc mất = toàn bộ 10 codename không verify được. `gpgsetup.yml` tồn tại để gia hạn định kỳ |
| Build đa OS qua Docker + QEMU | CI chậm, `max-parallel: 1` để tránh tranh chấp repo |
| `reprepro` single-writer | hai job publish đồng thời sẽ hỏng `db/`. Không bỏ `max-parallel: 1` |
| Codename là đơn vị | thêm distro mới = sửa `conf/distributions`, `conf/updates`, `docs/`, workflow |

---

## 11. Điều không làm

- Không sửa tay `pool/`, `dists/`, `db/`. Sinh lại bằng reprepro.
- Không commit private key, passphrase, secret CI.
- Không build package trong repo này; build ở repo nguồn rồi publish sang.
- Không bỏ `max-parallel: 1` khi chưa có cơ chế lock khác.
- Không force push `main`, không viết lại lịch sử `main` (xem `AGENTS.md` §6.2).
- Không đổi `SignWith` hay fingerprint khi chưa phối hợp cập nhật `install.sh`,
  `key.gpg`, `README.md`, `docs/INSTALL.md`, `docs/TROUBLESHOOTING.md` cùng lúc.

---

## 12. Liên quan

- `docs/INSTALL.md` — cài đặt, kiểm tra, gỡ cấu hình
- `docs/TROUBLESHOOTING.md` — lỗi APT/GPG thường gặp
- `docs/MAINTAINER.md` — checklist trước khi phát hành
- `docs/Packages.md` — danh mục package (có phần đã lỗi thời)
- `docs/Package-Build-Process.md` — quy trình build 3 giai đoạn
- `docs/PROGRESS-2026-12-12.md` — báo cáo tiến độ và khoảng trống
