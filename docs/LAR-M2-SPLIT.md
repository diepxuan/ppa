# Tách ductn-lar / ductn-m2 — báo cáo kết quả

**Ngày:** 2026-12-13
**Vấn đề gốc:** `lar` và `m2` không cài được trên 6/10 codename.

---

## 1. Nguyên nhân gốc

`ductn-lar`/`ductn-m2` build trong repo `management` tại `packages/`, giữ
**version cố định `1.0.0+ppa~1`**. reprepro dùng khoá
`(package, version, codename)`, nên lần build thứ hai trở đi nó bỏ qua:

```
Skipping inclusion of 'ductn-lar' '1.0.0+ppa~1' in 'jammy|main|amd64',
as it has already '1.0.0+ppa~1'.
```

Tái lập được bằng reprepro local, chạy `includedeb` hai lần cùng file.

Hệ quả — DB reprepro trước khi sửa:

```
$ reprepro -b . ls ductn-lar
ductn-lar | 1.0.0+ppa~1 | bullseye | amd64, arm64, i386
ductn-lar | 1.0.0+ppa~1 | bookworm | amd64, arm64, i386
ductn-lar | 1.0.0+ppa~1 |   trixie | amd64, arm64, i386
ductn-lar | 1.0.0+ppa~1 |    focal | amd64, arm64, i386
```

Thiếu **buster, bionic, jammy, noble, oracular, plucky**. Meta package `lar`
(`Depends: ductn-lar`) vì thế broken trên đúng 6 codename đó.

Đối chiếu: `ductn-ll` có đủ 10/10 vì version mang distro
(`4.8.7+debian~10`, `5.7.0+ubuntu~24.04`).

---

## 2. Việc đã làm

| Repo | Thay đổi |
|---|---|
| `diepxuan/ductn-lar` | Repo mới, chứa `src/build.sh` ghim version theo codename |
| `diepxuan/ductn-m2` | Repo mới, tương tự |
| `diepxuan/ppa` | Thêm 2 submodule `src/diepxuan/ductn-lar`, `ductn-m2` (PR #46) |
| `diepxuan/management` | Gỡ `packages/ductn-lar`, `packages/ductn-m2` (PR #71) |
| `diepxuan/management` | Tắt `dput` Launchpad (PR #70) — luôn fail, chỉ tạo warning |

Version nay theo codename: `1.0.0+debian~12`, `1.0.0+ubuntu~24.04`, ...

---

## 3. Sáu lỗi phát hiện và sửa trong quá trình

Mỗi lỗi chỉ lộ ra khi chạy CI thật, không đoán được từ đọc code.

| # | Triệu chứng | Nguyên nhân | Sửa |
|---|---|---|---|
| 1 | `dch: command not found` (exit 127) | Bước bump version chạy trước bước cài `devscripts` | Đảo thứ tự |
| 2 | `sudo: command not found` | Container `ubuntu:*` đã là root, không có sudo | Dùng helper `run_as_sudo` |
| 3 | `Could not open lock file` | Bỏ sudo sai: runner user là `runner` | (cùng sửa #2) |
| 4 | `dch: fatal error ... Cannot find debian/changelog` | Chưa `cd` vào source tree | `cd "$source_dir"` |
| 5 | `key is not signature-capable` | Key ký PPA **hết hạn 2025-03-12** | Gia hạn key trong CI |
| 6 | `cannot access .../dists/` | `git stash` xoá artefact; `dists_dir` sai chỗ | Ghi ra `<repo>/dists` |
| 7 | `Unable to locate package build-essential` | `oracular` EOL, archive không còn Release | Fallback `old-releases` |

Lỗi #7 có một lần sửa sai đáng ghi lại: probe dò EOL dùng `curl`, mà
container không có `curl`, nên probe trả rỗng và script đổi **nhầm** các distro
còn sống sang `old-releases`, làm hỏng 7/10 job. Sửa lần hai: probe bằng
`/dev/tcp`, và chỉ đổi khi server trả đúng `404`/`410`.

Đã kiểm chứng hàm probe trên server thật:

```
noble      KEEP (code='200')
focal      KEEP (code='200')
bionic     KEEP (code='200')
oracular   SWITCH (404)
```

---

## 4. Kết quả

Trạng thái index sau khi publish (`c227478` → `4003e86`):

| Codename | `ductn-lar` | `ductn-m2` | Trước |
|---|---|---|---|
| buster | – | – | – (Debian 10 EOL 2024, không build được) |
| bullseye | `1.0.0+ppa~1` | `1.0.0+ppa~1` | có (bản cũ) |
| bookworm | `1.0.0+ppa~1` | `1.0.0+ppa~1` | có (bản cũ) |
| trixie | `1.0.0+ppa~1` | `1.0.0+ppa~1` | có (bản cũ) |
| **bionic** | **`1.0.0+ubuntu~18.04`** | **`1.0.0+ubuntu~18.04`** | **thiếu** |
| **focal** | **`1.0.0+ubuntu~20.04`** | **`1.0.0+ubuntu~20.04`** | thiếu `m2` |
| **jammy** | **`1.0.0+ubuntu~22.04`** | **`1.0.0+ubuntu~22.04`** | **thiếu** |
| **noble** | **`1.0.0+ubuntu~24.04`** | **`1.0.0+ubuntu~24.04`** | **thiếu** |
| **oracular** | **`1.0.0+ubuntu~24.10`** | **`1.0.0+ubuntu~24.10`** | **thiếu** |
| **plucky** | **`1.0.0+ubuntu~25.04`** | **`1.0.0+ubuntu~25.04`** | **thiếu** |

Từ **4/10 lên 9/10** (buster là ngoại lệ không tránh được).

Toàn vẹn sau khi publish:

```
342 .deb  ↔  342 dòng Filename trong index
10/10 InRelease Good signature
30/30 cặp Packages ↔ Packages.gz khớp
```

---

## 5. Vì sao bullseye/bookworm/trixie giữ `1.0.0+ppa~1`

Đây là bản cũ đã có trong DB reprepro từ 2026-07-03. Chúng vẫn hoạt động
(`apt install lar` chạy được), chỉ là không được rebuild. Muốn chuyển sang
version mới thì phải xoá bản cũ khỏi DB trước — việc này chạm `db/reprepro`
và cần Sếp quyết, chưa làm.

---

## 6. Việc còn lại

| # | Việc | Ghi chú |
|---|---|---|
| 1 | `buster` không build được | Debian 10 EOL 2024-06-30, archive 404. Cân nhắc bỏ hẳn |
| 2 | bullseye/bookworm/trixie còn version cũ | Cần quyết định có rebuild không |
| 3 | README/TOOLS/Packages.md còn ghi package `management` | Sai từ trước, chưa sửa |
