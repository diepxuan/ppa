# GIT-SIZE - Phương án giảm dung lượng repo PPA

**Đo ngày:** 2026-12-12
**Vấn đề:** repo `ppa` nặng **1015 MB**, trong đó `.git` **862 MB** và working tree
**154 MB**. Clone mới tốn **4 phút 31 giây** và **781 MB** (đo trước publish 5.8.8;
repo đã phình thêm từ đó).

Tài liệu này ghi lại các phương án đã **đo thật**, không phải lý thuyết. Mọi
con số đều tái lập được bằng lệnh ở §6.

---

## 1. Nguyên nhân — 91,9% là file `.deb`

Đo phân bố blob theo path trong toàn bộ lịch sử:

| Path | Blob trong lịch sử | Ghi chú |
|---|---:|---|
| `pool/` | **2039 MB** (1078 blob) | 330 `.deb` hiện tại + phiên bản cũ |
| `db/` | 351 MB (867 blob) | reprepro ghi lại mỗi lần export |
| `lists/` | 100 MB (242 blob) | index Microsoft cache |
| `dists/` | 11 MB (1600 blob) | index APT |
| `src/`, `docs/`, `conf/` | < 1 MB | nguồn và tài liệu |

Tại HEAD (trạng thái hiện tại), repo chỉ có **173,4 MB** (đo `du -sb`), trong đó
`pool/` là **159,3 MB (91,9%)**.

Đơn vị: số trong tài liệu này theo **MB thập phân** (`du -sb`). `du -sh` in ra
**MiB** nên nhỏ hơn ~5% — cùng một thư mục `pool/` sẽ là `149M` với `du -sh`
và `159,3 MB` với `du -sb`. Không phải hai số khác nhau, chỉ khác đơn vị.

Kết luận: `pool/` chứa `.deb` — chính là thứ Sếp nói không cần pull.

Điểm quan trọng: `.deb` **đã được serve qua HTTPS** tại
https://ppa.diepxuan.com. Đã kiểm chứng `200 OK` cho cả `dists/noble/InRelease`
và `key.gpg`. Nghĩa là git **không cần** giữ `.deb` để phục vụ người dùng —
reprepro xuất bản `dists/` và `pool/` ra web server, git chỉ là nơi lưu bản gốc.

---

## 2. Các phương án đã đo

| Phương án | `.git` | Working tree | Tổng | Lịch sử đủ | Ghi chú |
|---|---:|---:|---:|---|---|
| Clone đầy đủ | 782 MB | 148 MB | **925 MB** | có | baseline (trước 5.8.8) |
| `--depth=1` | 161 MB | 173 MB | 334 MB | **không** | chỉ 1 commit |
| `--filter=blob:none` | 162 MB | 173 MB | 335 MB | có | vẫn checkout hết |
| `blob:none` + sparse bỏ `pool/` | **2,7 MB** | 4,9 MB | **7,6 MB** | có | |
| **`blob:none` + sparse bỏ `pool/db/dists/lists`** | **123 KB** | 26 KB | **149 KB** | **có** | **đề xuất** |
| `--depth=1` + `blob:none` + sparse | 281 KB | 253 KB | 534 KB | 1 commit | nhẹ nhất, nhưng mất lịch sử |

Đo bằng `du -sb` (MB thập phân), làm tròn. Mỗi dòng là một clone riêng, đo sau khi checkout.
Ba dòng đầu đo trên `1c67916`; bản đề xuất đo lại trên `c227478`.

### Vì sao không chọn những phương án khác

- **`--depth=1`**: mất 389/390 commit. Không xem được lịch sử publish, không
  `git diff` với commit cũ, không `git blame`. Với repo tài liệu như PPA thì
  đây là mất mát lớn hơn lợi ích.
- **Chỉ `blob:none`**: vẫn checkout `pool/` nên working tree vẫn 173 MB, tổng
  335 MB. Giảm 64% nhưng chưa đủ.
- **Chỉ sparse (bỏ `pool/`)**: `.git` vẫn 2,7 MB vì `db/` giữ 339 MB blob
  trong lịch sử. Tổng 7,6 MB — tốt, nhưng bản đề xuất còn tốt hơn 6 lần.
- **`--depth=1` + `blob:none` + sparse (534 KB)**: nhanh nhất, nhưng đổi lại
  mất toàn bộ lịch sử. Chỉ dùng khi chỉ cần đọc file mới nhất.

### Vì sao bản đề xuất vẫn giữ đủ lịch sử

`--filter=blob:none` không tải **nội dung** blob, nhưng vẫn tải toàn bộ
**lịch sử commit, tree, ref**. Vì vậy:

```
390 commit          ✔ đầy đủ
git log             ✔ đầy đủ
git log -- pool     ✔ đầy đủ (xem được commit nào đụng .deb)
git diff <cũ>       ✔ đầy đủ
git show HEAD:file  ✔ tự động tải blob khi cần (lazy fetch)
```

Blob chỉ được tải **khi thật sự đọc nội dung file**. Đã đo: `git show
HEAD:pool/.../php8.3-pdo-sqlsrv_5.13.1+ubuntu~22.04_amd64.deb` mất **1,05 s**,
`.git` tăng từ 123 KB lên 792 KB.

---

## 3. Phương án đề xuất

### 3.1 Cho máy mới (clone mới)

```bash
git clone --filter=blob:none --sparse https://github.com/diepxuan/ppa.git ppa
cd ppa
git sparse-checkout set --no-cone '/*' '!pool/' '!db/' '!dists/' '!lists/'
```

Kết quả đo (trên `c227478`): `.git` **123 KB**, working tree **26 KB**, tổng
**149 KB**, **390/390 commit**, `git fsck` sạch, 35 file. Thời gian: **~1,5 giây**
(so với 4m31s của clone đầy đủ).

Sau lệnh này máy có: `README.md`, `AGENTS.md`, `TOOLS.md`, `SOUL.md`,
`IDENTITY.md`, `USER.md`, `docs/`, `conf/`, `install.sh`, `key.gpg`,
`keyrings/`, `src/`, `.github/`. Đủ để đọc, sửa tài liệu, sửa `install.sh`,
sửa `conf/distributions`.

### 3.2 Khi thật sự cần `.deb` (hiếm)

Ba cách, chọn theo nhu cầu:

```bash
# Cách 1 — tải một .deb cụ thể qua git (lazy fetch, ~1s mỗi file)
git show HEAD:pool/main/d/ductn/ductn_5.8.8+ubuntu~24.04_amd64.deb > /tmp/ductn.deb

# Cách 2 — tải qua HTTPS, không cần git (khuyến nghị cho .deb)
curl -fSLO https://ppa.diepxuan.com/pool/main/d/ductn/ductn_5.8.8+ubuntu~24.04_amd64.deb

# Cách 3 — lấy lại toàn bộ pool/ (tải ~150 MB, một lần)
git sparse-checkout add pool/
```

Đã đo cách 3: mất **60 s**, `.git` 147 MB, worktree 149 MB. Làm được, nhưng
chỉ nên làm khi cần kiểm tra toàn bộ artifact.

### 3.3 Cho repo hiện có tại `/data/ppa`

Repo hiện tại **không thể** chuyển tại chỗ thành partial clone: `git fetch
--filter` không xóa blob đã có, phải `git gc --prune` mà vẫn không gọn vì
blob còn được ref bởi lịch sử. Cách đúng là **làm lại clone**, nhưng phải giữ
commit chưa push.

Trước khi làm, kiểm tra:

```bash
cd /data/ppa
git status --porcelain          # phải trống
git log --oneline origin/main..HEAD   # commit chưa push — phải giữ
```

Nếu có commit chưa push (hiện tại: `eab639c docs: add project architecture...`),
xuất nó ra trước:

```bash
git format-patch origin/main..HEAD -o /tmp/ppa-unpushed/
```

Rồi thay repo:

```bash
cd /data
mv ppa ppa-old
git clone --filter=blob:none --sparse https://github.com/diepxuan/ppa.git ppa
cd ppa
git sparse-checkout set --no-cone '/*' '!pool/' '!db/' '!dists/' '!lists/'
git checkout main
git am /tmp/ppa-unpushed/*.patch     # áp lại commit chưa push
```

Kiểm tra xong mới xóa `ppa-old` (~1015 MB). Đây là thao tác xóa — **cần Sếp
xác nhận trước khi chạy**.

### 3.4 Lưu ý: `no-cone` pattern

Pattern sparse phải dùng dạng:

```bash
'/*' '!pool/' '!db/' '!dists/' '!lists/'
```

Không dùng `!pool/*` — `no-cone` coi `pool/` là exclude cả thư mục. Đã kiểm
chứng: pattern sai cho ra 35 file (thiếu `dists/`, `lists/`, `db/`), pattern
đúng cho ra đủ file mong đợi.

Đã so sánh tập file của bản clone nhẹ với `git ls-tree -r HEAD` của repo gốc:

```
HEAD có 516 file = 330 pool + 120 dists + 15 lists + 6 db + 45 còn lại
45 còn lại gồm 8 gitlink submodule + 37 file thật
remote chưa có 2 tài liệu (ARCHITECTURE.md, PROGRESS-2026-12-12.md) vừa tạo
→ 37 - 2 = 35 file, đúng bằng số file bản clone nhẹ materialize
```

Khớp 100%, không thiếu không thừa.

---

## 4. Nếu còn muốn giảm nữa — can thiệp gốc

Bản đề xuất đã đạt 149 KB, gần như không thể tốt hơn mà vẫn giữ lịch sử. Nếu
muốn giảm cả **phía server** (repo trên GitHub vẫn 782 MB khi clone đầy đủ),
cần thay đổi chiến lược lưu trữ — **cần Sếp quyết định**, không tự làm:

| Cách | Tác động |
|---|---|
| Đưa `pool/` sang GitHub Releases hoặc S3, git chỉ giữ `dists/` + `db/` | Repo còn ~30 MB. Nhưng đổi quy trình publish, phải sửa workflow |
| `git filter-repo --path pool --invert-paths` xóa `.deb` khỏi lịch sử | Repo còn ~50 MB. **Viết lại toàn bộ lịch sử** — mọi clone cũ hỏng, mọi PR cũ mất ref |
| Giữ nguyên, chỉ dùng sparse như §3 | Không đổi server. Ai clone đầy đủ vẫn 782 MB |

Khuyến nghị của em: **không** viết lại lịch sử. Lý do: repo này là bản ghi
publish của PPA. Xóa `.deb` khỏi lịch sử nghĩa là mất khả năng truy vết "bản
nào đã phát hành cho codename nào, ngày nào" — đúng thứ vừa dùng để làm báo
cáo tiến độ §3. Cái giá đó lớn hơn 782 MB.

Nếu sau này `.git` vượt ~2 GB mới nên cân nhắc lại.

---

## 5. Bảng quyết định nhanh

| Tôi cần... | Dùng |
|---|---|
| Đọc/sửa tài liệu, `install.sh`, `conf/` | §3.1 — 149 KB |
| Xem lịch sử publish | §3.1 — đã có đủ 390 commit |
| Kiểm tra một `.deb` cụ thể | `curl` từ ppa.diepxuan.com |
| Kiểm tra tính nhất quán toàn bộ pool | §3.2 cách 3 (`sparse-checkout add pool/`) |
| CI build, publish | **clone đầy đủ** — cần `db/` và `pool/` để reprepro chạy |
| Server phục vụ apt | **clone đầy đủ** — reprepro cần `pool/` tại chỗ |

Hai dòng cuối quan trọng: máy nào chạy reprepro hoặc phục vụ `ppa.diepxuan.com`
thì **không được** dùng bản sparse. Bản nhẹ chỉ cho máy đọc và sửa.

---

## 6. Lệnh tái lập

```bash
# Baseline
git clone --no-checkout https://github.com/diepxuan/ppa.git full
du -sh full/.git                      # 781M, ~4m31s

# Bản đề xuất
git clone --no-checkout --filter=blob:none --sparse https://github.com/diepxuan/ppa.git light
cd light
git sparse-checkout set --no-cone '/*' '!pool/' '!db/' '!dists/' '!lists/'
git checkout main
du -sh .git                           # 123K
du -sh --exclude=.git .               # 26K
git rev-list --count HEAD             # 390
git fsck                              # không lỗi

# Blob phân bố trong lịch sử
git rev-list --objects --all \
  | git cat-file --batch-check='%(objecttype) %(objectsize) %(rest)' \
  | awk '$1=="blob"{split($3,a,"/"); s[a[1]]+=$2} END{for(i in s) print i, s[i]/1048576 " MB"}'
```

Kỳ vọng: `pool` 1949 MB, `db` 339 MB, `lists` 88 MB, `dists` 11 MB.
