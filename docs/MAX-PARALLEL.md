# MAX-PARALLEL — phương án mở song song mà không hỏng database

**Ngày:** 2026-12-17
**Câu hỏi:** mở `max-parallel` để CI nhanh hơn, nhưng phải xử lý việc nhiều job
cùng ghi `db/`.

Trả lời ngắn: **không cần giới hạn số job chạy song song. Chỉ cần serialize
bước ghi cuối cùng** (commit + push) và cho phép retry đúng cách. Việc build
hoàn toàn độc lập nên chạy song song được thoải mái.

---

## 1. Vì sao song song hiện tại hỏng

### 1.1 Cơ chế

Mỗi job trong matrix đều kết thúc bằng:

```bash
git add db/ conf/ pool/ dists/ lists/
git commit -m "Auto-commit add .deb files to APT repository"
git push
```

`db/` chứa **Berkeley DB nhị phân**:

```
$ file db/packages.db
Berkeley DB (Btree, version 9, native byte-order)
```

`db/packages.db` là **một file duy nhất** ghi toàn bộ package của mọi
codename. Nghĩa là 10 job của 10 distro cùng sửa **cùng một file**.

### 1.2 Chuỗi sự kiện khi 2 job chạy song song

```
job A: commit A ──► push  ✔ (remote = base + A)
job B: commit B ──► push  ✘ rejected (non-fast-forward)
        │
        └─► fallback hiện tại:
              git stash
              git pull --rebase
              git stash pop
              git push || true
```

Bước `pull --rebase` phải replay commit B lên trên A. Cả A và B đều sửa
`db/packages.db` — file nhị phân, git không merge được. **Conflict chắc chắn.**

Đã tái lập bằng thực nghiệm:

```
$ git rebase job1        # cả hai sửa db/packages.db
hint: Resolve all conflicts manually...
Could not apply 8a69d0d... j2
```

Và vì câu cuối là `git push || true`, job **vẫn báo xanh** dù commit B bị mất.

### 1.3 Hệ quả thật

Package của job B **không lên PPA**, nhưng Actions hiển thị ✔. Không có cảnh
báo nào. Đây là kiểu hỏng tệ nhất: im lặng và sai.

---

## 2. Phương án

### 2.1 Nguyên tắc

Tách **build** khỏi **ghi**:

| Pha | Song song được? | Vì sao |
|---|---|---|
| Build `.deb` trong container | **Có** — độc lập hoàn toàn | mỗi job một distro, một thư mục riêng |
| `reprepro includedeb` | **Có, nhưng trên bản sao riêng** | xem §2.2 |
| Commit + push `db/` | **Không** — phải serialize | một file nhị phân dùng chung |

Vấn đề: `reprepro includedeb` sửa `db/` **ngay tại chỗ**, nên không thể chỉ
serialize bước push.

### 2.2 Cách làm: tách thành hai job

```
job 1..N  (matrix, SONG SONG)
  ├─ build .deb
  └─ upload artifact: <module>-<codename>.deb

job publish  (SINGLE, needs: [build], max-parallel ngầm = 1)
  ├─ download TẤT CẢ artifact
  └─ loop: reprepro includedeb từng file
     → chỉ một process ghi db/ tại một thời điểm
     → một lần commit + push duy nhất
```

Đây là điểm mấu chốt: **chỉ job `publish` chạm `db/`**, nên không có tranh
chấp. Các job build không cần `contents: write`.

### 2.3 Lúc thiết kế thì không định dùng `concurrency`

Ban đầu em định chỉ serialize **bước ghi** bằng cách tách job, và không dùng
`concurrency` của GitHub, vì:

- `cancel-in-progress: true` → **huỷ** job đang chờ, mất kết quả
- `cancel-in-progress: false` → job chờ **cả job trước**, kể cả phần build
  (chậm, mất hết lợi ích song song)

Nhưng khi chạy thật thì lộ ra `concurrency` vẫn cần, ở **tầng job `publish`**
chứ không phải tầng workflow: `diepxuan/ppa` gọi workflow này **một lần cho
mỗi module**, nên 7 job `publish` vẫn chạy đồng thời kể cả khi mỗi lần gọi đã
chỉ có một job ghi. Chi tiết và cách đặt group: xem §5.3.

`cancel-in-progress: false` ở đó chấp nhận được chính vì nó chỉ bắt các job
`publish` xếp hàng — phần build song song không bị chờ.

### 2.4 Vẫn cần retry, nhưng phải fail khi thất bại

Kể cả khi chỉ còn một job publish, push vẫn có thể thua vì commit auto-commit
khác chen vào. Cần:

```bash
# code thật trong debian-package-ppa.yml (rút gọn)
git add -A
git commit -m "Auto-commit add .deb files to APT repository"

for attempt in 1 2 3 4 5 6; do
  if git push; then exit 0; fi
  git fetch origin main
  git reset --hard HEAD          # bỏ thay đổi chưa stage trước khi rebase
  git rebase origin/main || { git rebase --abort; exit 1; }
  sleep $((attempt * 5))
done
echo "::error::Push thất bại sau 5 lần thử."
exit 1
```

Hai điểm rút ra khi chạy thật: phải `git add -A` (không liệt kê thư mục, vì
reprepro còn sửa `dists/*/InRelease` — bỏ sót thì rebase chết với "You have
unstaged changes"), và trước khi rebase phải `git reset --hard HEAD` để dọn
phần chưa stage (nó giữ nguyên commit vừa tạo).

Khác biệt so với hiện tại: **không có `|| true`** ở cuối. Thất bại phải đỏ.

---

## 3. Những gì giữ nguyên

- `max-parallel` ở tầng distro trong reusable workflow: có thể **bỏ hẳn**
  (mặc định GitHub là 256) vì build đã tách khỏi ghi.
- `max-parallel` ở tầng module trong `ppa/.github/workflows/main.yml`: bỏ
  được, vì mỗi module là một lần gọi workflow riêng, và mỗi lần chỉ có một
  job publish.
- Ma trận 10 distro, đường dẫn artifact, cách ký GPG, `reprepro update` cho
  Microsoft: không đổi.

---

## 4. Rủi ro còn lại

| Rủi ro | Mức | Giảm thiểu |
|---|---|---|
| Hai run PPA chồng nhau (push liên tiếp) | Trung bình | `concurrency` ở `main.yml` đã `cancel-in-progress: true` |
| Commit auto-commit của bot khác chen vào | Thấp | retry loop + fail rõ |
| `reprepro deleteunreferenced` xoá nhầm file vừa thêm bởi run khác | Thấp | chỉ chạy trong job publish duy nhất |
| Artifact upload/download tốn thời gian | Thấp | .deb nhỏ (1–15 MB), tổng ~150 MB/lần |

---

## 5. Kết quả sau khi triển khai — đã chạy thật

Triển khai xong và chạy `workflow_dispatch` (run `49992396590`):

**7/7 job `publish` success** — `archive-keyring`, `ductn-lar`, `ductn-m2`,
`management`, `php-pdo_sqlsrv`, `php-runkit7`, `php-sqlsrv`.

Song song hoạt động: bỏ `max-parallel` ở cả hai tầng, job count nhảy
12 → 24 → 48 thay vì chạy lần lượt.

Toàn vẹn sau run: `346 .deb ↔ 346 Filename`, `missing=0`, 10/10 chữ ký tốt.

Run tổng vẫn báo `failure` — đúng, vì các distro EOL (buster, bullseye,
oracular) fail build. Nhưng publish cho những distro thành công vẫn chạy nhờ
`if: always()`, thay vì bị skip như lần đầu.

### 5.1 Sáu lỗi lộ ra trong quá trình test

Bảng dưới là những gì chỉ thấy khi chạy thật, không đoán trước được.

| # | Triệu chứng | Nguyên nhân | Sửa |
|---|---|---|---|
| 1 | `publish` bị **skipped** | `needs` yêu cầu mọi matrix job thành công | thêm `if: always()` |
| 2 | `cannot be included as ...`, `size expected 1660, got 1662` | rebuild cùng version sinh `.deb` khác byte | skip khi version đã có |
| 3 | `Rebase conflict` trên `db/` | job nào cũng commit vì `reprepro update` luôn sửa `db/` | chỉ commit khi có bản mới thật |
| 4 | `403 Forbidden` Microsoft repo | runner 26.04 có source Microsoft không phát hành | bỏ source đó trước `apt update` |
| 5 | `Rebase conflict` khi 7 module cùng chạy | bỏ `max-parallel` tầng module → 7 `publish` đồng thời | `concurrency` tầng job, group cố định |
| 6 | run PR báo `failure` dù `detect-changes` success | `packages=[]` không phải chuỗi rỗng → matrix rỗng vẫn được gọi | ghi chuỗi rỗng, và guard thêm `!= '[]'` |

Lỗi #6 chỉ lộ ra khi mở PR cho chính thay đổi này: `pull_request` cũng
trigger `main.yml`. Khi `detect-changes` không thấy package nào, nó ghi
`packages=[]`; chuỗi `"[]"` không rỗng nên điều kiện `!= ''` vẫn đúng, và
`package-build` được gọi với matrix rỗng → GitHub báo run `failure` dù job duy
nhất `success`. Lỗi này có từ trước (cùng dấu hiệu ở run `49199482217`).

### 5.2 Lỗi #3 là quan trọng nhất

`reprepro update` (tầng Microsoft) **luôn** làm đổi `db/references`,
`db/lastseen`, kể cả khi không có package mới. Hệ quả: mọi job publish đều
tạo một commit `Auto-commit add .deb files` — nội dung rỗng, nhưng vẫn tính.

Với 7 job song song, bảy commit rỗng này tranh nhau push vào cùng một file
nhị phân → rebase conflict. Ba lần chạy đầu đều chết ở đây.

Fix: đếm số bản **thật sự included**, chỉ chạy `reprepro update` và commit khi
con số đó > 0. Khi không có bản mới, job kết thúc sớm với `changed=false`.

### 5.3 Serialize các `publish` của nhiều module

Bỏ `max-parallel` tầng module làm **7 job `publish` chạy đồng thời** — mỗi
module một job, và cả 7 vẫn tranh nhau ghi `db/packages.db`. Đây là lỗi em
gặp ở run `49979390712` (`Rebase conflict`), và nó chỉ lộ ra sau khi đã bỏ
`max-parallel`.

Sửa bằng `concurrency` ở **tầng job** với group cố định (không có biến),
đặt trong `debian-package-ppa.yml`:

```yaml
concurrency:
  group: ppa-publish-${{ github.repository }}
  cancel-in-progress: false
```

Group không phụ thuộc module hay lần gọi workflow, nên mọi `publish` trong
cùng repo xếp hàng, kể cả khi chúng đến từ 7 lần gọi workflow khác nhau.
`cancel-in-progress: false` vì job đang chờ **phải chạy**, chỉ là chạy sau.

Kiểm chứng trên run `49981945775`: chỉ 1 `publish` chạy một thời điểm
(publish_done tăng 1, 2, 3... chứ không bật lên 7), và job `publish` đầu
tiên xong trước khi job sau bắt đầu.

> **Lưu ý còn lại:** `main.yml` có `concurrency` với `cancel-in-progress: true`.
> Nếu hai lần chạy PPA chồng nhau, run sau **huỷ** run trước — đúng ý (lấy
> trạng thái mới nhất), nhưng nghĩa là lần chạy trước có thể bị cắt giữa
> đường. Chưa gặp trong test.
