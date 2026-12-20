# Luồng build tự động package trên PPA

Tài liệu này mô tả **chính xác** đường đi từ lúc Sếp sửa code một package tới
lúc người dùng `apt install` được bản mới. Mọi bước dưới đây đã được đối chiếu
với workflow thật trong repo, không phải mô tả lý thuyết.

Đo ngày 2026-12-14, cập nhật 2026-12-17.

---

## 1. Tóm tắt một dòng

```
sửa code repo con → CI repo con build + ký .deb → cập nhật con trỏ submodule
   trong ppa → CI ppa build đa distro → reprepro includedeb → ký index → push
```

Điểm dễ hiểu sai nhất: **có hai vòng CI, không phải một.** Repo con build
`.deb`, còn repo `ppa` nhận `.deb` rồi đưa vào APT repository. Hai vòng nối
nhau bằng **con trỏ submodule**, không phải bằng artifact upload.

---

## 2. Sơ đồ đầy đủ

```
┌─────────────────────────────────────────────────────────────────────────┐
│ VÒNG 1 — repo nguồn (diepxuan/management, ductn-lar, php-*, ...)        │
│                                                                         │
│  push lên main                                                          │
│      │                                                                  │
│      ▼                                                                  │
│  .github/workflows/main.yml                                             │
│      ├─ package-build        bash src/build.sh                          │
│      │     ├─ cd vào source tree                                        │
│      │     ├─ ghim version theo codename (1.0.0+debian~12)              │
│      │     ├─ dpkg-buildpackage --force-sign                            │
│      │     └─ đưa .deb vào <repo>/dists/                                │
│      │                                                                  │
│      └─ package-publish      gọi diepxuan/.github/.../debian-package-   │
│                               publish.yml@main (dùng chung)             │
│            └─ cập nhật con trỏ submodule src/diepxuan/<repo> trong ppa  │
│               bằng `git submodule update --remote`, rồi commit + push   │
└───────────────────────────────────┬─────────────────────────────────────┘
                                    │ commit vào ppa/main
                                    ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ VÒNG 2 — repo ppa                                                       │
│                                                                         │
│  .github/workflows/main.yml                                             │
│      ├─ detect-changes   đọc `git submodule status`, so `git diff`       │
│      │                                                                  │
│      └─ package-build    matrix, KHÔNG giới hạn song song               │
│            gọi diepxuan/.github/.../debian-package-ppa.yml@main         │
│            cho mỗi module × 10 distro × 1 arch = 10 job                 │
│                                                                         │
│            mỗi job (chỉ BUILD, không ghi db/):                          │
│              ├─ docker run <image>:<version> bash .../src/build.sh      │
│              │     (build lại .deb bên trong container của distro đó)   │
│              └─ upload artifact deb-<module>-<codename>                 │
│                                                                         │
│            rồi MỘT job `publish` cho mỗi module (needs: package-build): │
│              ├─ download toàn bộ artifact                               │
│              ├─ reprepro -V includedeb <codename> <file>.deb            │
│              │     (bỏ qua nếu version đã có / pool đã có file)         │
│              ├─ reprepro update    (kéo package Microsoft)              │
│              ├─ reprepro clearvanished / deleteunreferenced             │
│              └─ git add -A ; commit ; push (retry, fail rõ)             │
│                    ↑                                                    │
│                    └─ commit "Auto-commit add .deb files to APT repo"   │
└───────────────────────────────────┬─────────────────────────────────────┘
                                    │ GitHub Pages / web server
                                    ▼
                        https://ppa.diepxuan.com
                                    │
                                    ▼
                        apt update && apt install <package>
```

---

## 3. Vòng 1 — repo nguồn build và ký `.deb`

### 3.1 Trigger

`.github/workflows/main.yml` trong mỗi repo con:

```yaml
on:
  push:
    branches: [main]
    paths-ignore: ["**.md"]      # wrapper; management thêm "**/changelog"
  pull_request:
    branches: [main]
  release:
    types: [published]
  workflow_dispatch:
```

Chú ý: repo `management` có thêm `"**/changelog"` trong `paths-ignore`, nên
sửa `debian/changelog` ở đó **không** trigger build — version được ghim tự
động trong lúc build. Wrapper (`ductn-lar`, `ductn-m2`) chỉ ignore `**.md`.

### 3.2 `package-build`

```bash
working-directory: src
run: bash build.sh
```

`src/build.sh` của wrapper làm tuần tự:

| Bước | Việc | Ghi chú |
|---|---|---|
| 1 | `run_as_sudo` helper | Docker là root → bỏ qua sudo; runner là `runner` → dùng sudo |
| 2 | Dò `DISTRIB`/`RELEASE`/`CODENAME` | từ `/etc/os-release` |
| 3 | Map codename runner → codename PPA | `ubuntu-latest` = 26.04 `resolute` chưa có trong PPA → map về `plucky` |
| 4 | Cài `devscripts`, `debhelper`, ... | phải **trước** bước dùng `dch` |
| 5 | EOL fallback | Debian EOL → `archive.debian.org`; Ubuntu EOL → `old-releases.ubuntu.com` |
| 6 | `dch --newversion <base>+<distrib>~<release>` | ghim version theo codename |
| 7 | Import + gia hạn GPG key | key gốc hết hạn 2025-03-12, phải `expire 0` |
| 8 | `dpkg-buildpackage --force-sign` | build binary + source, ký `.dsc` |
| 9 | Dời artifact vào `<repo>/dists/` | đường dẫn workflow vòng 2 đọc |

### 3.3 Vì sao version phải ghim theo codename

reprepro dùng khoá `(package, version, codename)`. Nếu version không đổi giữa
các lần build, nó bỏ qua:

```
Skipping inclusion of 'ductn-lar' '1.0.0+ppa~1' in 'jammy|main|amd64',
as it has already '1.0.0+ppa~1'.
```

Đây chính là lỗi khiến `ductn-lar`/`ductn-m2` chỉ lên được 4/10 codename. Nay
version luôn mang distro: `1.0.0+debian~12`, `1.0.0+ubuntu~24.04`, ...

Thứ tự version cũng quan trọng: `1.0.0+ppa~1` **lớn hơn** `1.0.0+debian~12`
theo `dpkg --compare-versions`, nên bản mới bị từ chối. Muốn thay bản cũ kiểu
này phải xoá khỏi DB trước — xem `.github/workflows/reprepro-remove.yml`.

### 3.4 `package-publish` — nối hai vòng

```yaml
uses: diepxuan/.github/.github/workflows/debian-package-publish.yml@main
```

Workflow này **không upload `.deb`**. Nó chỉ:

1. Clone `diepxuan/ppa`
2. `git submodule update --remote src/diepxuan/<repo>` — dời con trỏ submodule
   sang commit mới nhất của repo con
3. Commit + push nếu con trỏ đổi

Nếu submodule chưa tồn tại trong `src/diepxuan/`, job fail:

```
Submodule src/diepxuan/ductn-lar not found
##[error]Process completed with exit code 1.
```

Đó là lý do khi tách một package mới, phải thêm submodule vào `ppa` **trước**
khi CI repo con có thể publish.

---

## 4. Vòng 2 — repo `ppa` publish lên APT

### 4.1 `detect-changes`

Đọc danh sách submodule, lọc `src/diepxuan/*`, rồi so `git diff`:

```bash
SUBMODULES=$(git submodule status | awk '{print $2}' \
  | grep '^src/diepxuan/' | sed 's|^src/diepxuan/||' | sed 's|/$||' \
  | jq -R -s -c 'split("\n") | map(select(length > 0))')

CHANGES=$(git diff --name-only origin/${BASE_REF}...HEAD ...)
```

Hai điểm cần biết.

**a) `workflow_dispatch` build tất cả.** Nhánh này `exit 0` sớm, đặt
`packages=$SUBMODULES` (toàn bộ 7 module), bỏ qua bước so diff.

**b) Trước đây detect-changes luôn fallback về "build tất cả".** Đo trên run
`49305248065`:

```
Changes detected:            ← rỗng
Will build: ["diepxuan-archive-keyring","ductn-lar","ductn-m2","management",
             "php-pdo_sqlsrv","php-runkit7","php-sqlsrv"]
```

Có **hai** lỗi chồng nhau, đã sửa cả hai:

**B1 — `origin/$BASE_REF...HEAD` rỗng khi push lên `main`.** Lúc đó
`HEAD == origin/main`, nên diff ba chấm rỗng, và chuỗi `||` không cứu được vì
lệnh đầu exit 0. Nay chỉ dùng diff ba chấm khi `BASE_REF` có giá trị và kết
quả không rỗng, còn lại so `HEAD~1...HEAD`:

```bash
CHANGES=""
if [[ -n "$BASE_REF" ]]; then
  CHANGES=$(git diff --name-only "origin/${BASE_REF}...HEAD" 2>/dev/null || true)
fi
if [[ -z "$CHANGES" ]]; then
  CHANGES=$(git diff --name-only "HEAD~1...HEAD" 2>/dev/null || true)
fi
```

**B2 — pattern grep không khớp.** Commit chỉ dời con trỏ submodule trả về
`src/diepxuan/<module>` **không có dấu `/` cuối**, trong khi điều kiện lọc là
`grep -q "^src/diepxuan/$submodule/"`. Nay dùng:

```bash
grep -qE "^src/diepxuan/$submodule(/|$)"
```

Đã test cả ba trường hợp:

```
src/diepxuan/management     → khớp   (commit con trỏ)
src/diepxuan/management/foo → khớp   (đổi file bên trong submodule)
src/diepxuan/management2    → KHÔNG khớp (không bị nhầm)
```

Mức độ kiểm chứng của hai sửa đổi trên: **đã test bằng mô phỏng local**
(chạy đúng đoạn shell trên repo này, cho cả 3 trường hợp, và cả nhánh
`CHANGES` rỗng vẫn fallback an toàn về build-tất-cả). **Chưa có run CI thật
nào đi qua nhánh này**, vì thay đổi nằm ở `.github/workflows/main.yml` — mà
file đó nằm trong `paths-ignore` của chính nó. Lần CI thật đầu tiên sẽ là lần
publish kế tiếp (push vào submodule hoặc `workflow_dispatch`).

Điều cần theo dõi ở lần đó: `detect-changes` phải in `Will build` với **một**
module thay vì cả 7. Nếu vẫn ra 7, quay lại xem nhánh `HEAD~1...HEAD` có bị
rỗng không (shallow clone sẽ làm nó rỗng — checkout đã dùng `fetch-depth: 0`
nên không gặp).

### 4.2 `package-build` — matrix

```yaml
strategy:
  fail-fast: false
  # KHÔNG đặt max-parallel. Build song song được vì nó không ghi db/;
  # việc ghi db/ đã dồn vào job `publish` bên trong workflow dùng chung.
matrix:
  package: ${{ fromJson(needs.detect-changes.outputs.packages) }}
uses: diepxuan/.github/.github/workflows/debian-package-ppa.yml@main
with:
  module: ${{ matrix.package }}
```

Vì sao từng có `max-parallel: 1`: `db/packages.db` là **một file Berkeley DB
nhị phân dùng chung cho cả 10 codename**. Khi mỗi job distro tự
`reprepro includedeb` rồi commit, hai job bất kỳ sửa cùng một file nhị phân;
job sau bị từ chối push, `git pull --rebase` conflict, và `git push || true`
nuốt lỗi nên package mất mà job vẫn xanh.

Nay build tách khỏi ghi: chỉ job `publish` (một job cho mỗi module, và bước
`includedeb` chạy tuần tự trong job đó) chạm `db/`. Chi tiết và bốn lỗi thật
đã gặp khi bỏ giới hạn: xem [MAX-PARALLEL.md](MAX-PARALLEL.md).

Bên trong workflow dùng chung, với mỗi module sinh ra **10 job**, mỗi job một
distro:

| os | base_image | codename |
|---|---|---|
| debian-10 | `debian:10` | buster |
| debian-11 | `debian:11` | bullseye |
| debian-12 | `debian:12` | bookworm |
| debian-13 | `debian:13` | trixie |
| ubuntu-18.04 | `ubuntu:18.04` | bionic |
| ubuntu-20.04 | `ubuntu:20.04` | focal |
| ubuntu-22.04 | `ubuntu:22.04` | jammy |
| ubuntu-24.04 | `ubuntu:24.04` | noble |
| ubuntu-24.10 | `ubuntu:24.10` | oracular |
| ubuntu-25.04 | `ubuntu:25.04` | plucky |

**Không còn `max-parallel`.** Trước đây nó là bắt buộc vì reprepro là
single-writer: hai job `includedeb` đồng thời sẽ hỏng `db/`. Nay build không
còn chạm `db/` — chỉ job `publish` ghi, và `publish` chạy một lần cho mỗi
module với vòng `includedeb` tuần tự bên trong. Vì vậy 10 distro build song
song an toàn.

### 4.3 Các bước — job BUILD (song song)

```bash
# 1. build lại .deb bên trong container của đúng distro
docker run --rm --platform=linux/amd64 \
  -e MODULE=<module> -e GPG_KEY="$GPG_KEY" \
  -v $(pwd):/src \
  <base_image> bash -c "bash /src/<module>/src/build.sh"

# 2. đẩy .deb ra artifact — KHÔNG chạm db/
#    actions/upload-artifact@v4
#      name: deb-<module>-<codename>
#      path: src/diepxuan/<module>/dists/*.deb
```

### 4.4 Các bước — job `publish` (một job cho mỗi module, `if: always()`)

```bash
# 1. tải toàn bộ artifact của module này
# 2. includedeb tuần tự; bỏ qua nếu (package, version) đã có, hoặc pool đã có
#    file cùng tên với nội dung khác
reprepro -V includedeb <codename> <file>.deb

# 3. chỉ khi CÓ bản mới thêm: kéo package Microsoft
reprepro --ignore=forbiddenchar --noskipold update
reprepro clearvanished
reprepro deleteunreferenced

# 4. commit + push, có retry; thất bại thì job đỏ (không có '|| true')
git add -A
git commit -m "Auto-commit add .deb files to APT repository"
git push
```

Điểm quan trọng: `src/build.sh` phải ghi artifact ra `<repo>/dists/` (không
phải `src/dists/`) và `.gitignore` phải dùng `dists/` chứ không phải
`src/dists/`. Bước upload artifact đọc đúng đường dẫn đó
(`src/diepxuan/<module>/dists/*.deb`); ghi nhầm chỗ thì artifact rỗng và
`if-no-files-found: error` sẽ làm job đỏ ngay.

Bản cũ có `git stash` trước `includedeb`; nó đã bị bỏ cùng với việc tách
build khỏi publish — và trước đây chính `git stash` là thứ xoá `.deb` khi
nó nằm trong thư mục bị `.gitignore`.

### 4.5 Chữ ký index

`conf/distributions` khai `SignWith: 7E0EC917A5074BD3`. Mỗi lần export,
reprepro ký lại `dists/<codename>/InRelease`. Vì vậy job cần `GPG_KEY` (khoá
riêng) trong secret — thiếu key thì:

```
Could not find any key matching '7E0EC917A5074BD3'!
ERROR: Could not finish exporting 'bookworm'!
```

Lỗi này **không** làm hỏng index cũ (reprepro giữ trạng thái trước), nhưng
thay đổi mới sẽ không xuất hiện.

---

## 5. Tầng Microsoft — `reprepro update`

PPA không tự build `msodbcsql18`, `unixodbc`, `odbcinst`. Nó kéo từ
`packages.microsoft.com` qua `conf/updates`:

```
Name: bookworm-microsoft
Method: https://packages.microsoft.com/debian/12/prod
Suite: bookworm
Architectures: amd64
Components: main
VerifyRelease: EB3E94ADBE1229CF|EE4D7792F748182B   # hai key Microsoft
FilterList: deinstall updates-ms
```

`conf/updates-ms` giới hạn package được lấy. `reprepro update` cache index vào
`lists/`, rồi copy `.deb` vào `pool/`.

Chỉ **5/10 codename** bật `Update` (bullseye, bookworm, noble, oracular,
plucky); 5 codename còn lại bị comment.

---

## 6. Các workflow phụ

| File | Vai trò | Trigger |
|---|---|---|
| `.github/workflows/main.yml` | Điều phối build đa distro | push/PR `main`, `workflow_dispatch` |
| `.github/workflows/gpgsetup.yml` | Gia hạn key (không export `key.gpg`) | chỉ `workflow_dispatch` |
| `.github/workflows/docs-check.yml` | Bảng version khớp index | push/PR đổi `docs/`, `scripts/`, `dists/` |
| `.github/workflows/reprepro-remove.yml` | Xoá package khỏi codename | chỉ `workflow_dispatch`, `dry_run` mặc định `true` |

### 6.1 `docs-check.yml`

Chặn tài liệu lệch thực tế:

```bash
python3 scripts/gen-package-versions.py --check
```

Script đọc `dists/*/main/binary-amd64/Packages` và so với bảng trong
`docs/Packages.md`. Lệch thì fail, kèm hướng dẫn chạy `--write`.

### 6.2a `php-ext` — một nguồn cho 3 repo PHP

`diepxuan/php-ext` là nguồn chung của nhóm php. Workflow của nó (job
`package-sync`) chép hai chiều:

- push vào `php-ext` `main` → push sang `php-runkit7`, `php-sqlsrv`, `php-pdo_sqlsrv`
- push ở repo con → merge `php-ext/main` về rồi push lại `php-ext`

Kiểm chứng: sau khi merge vào `php-ext` (run `50278349887`), cả 3 repo con có
đúng commit đó; `src/php-ext` và 3 submodule php trong repo này được bump bằng
một commit `chore: sync php-ext submodule: ...`.

Điều kiện chạy phải là `push` trên `main`. Trước đây không có điều kiện nên
PR cũng chạy `package-sync` và force-push sang 3 repo con (run `25239075578`,
event=pull_request).

### 6.2 `reprepro-remove.yml`

Dùng khi cần xoá một bản khỏi index (ví dụ bản cũ có version cao hơn bản mới).

```bash
gh workflow run "reprepro remove package" \
  -f packages="ductn-lar,ductn-m2" \
  -f codenames="bullseye,bookworm,trixie" \
  -f dry_run=true      # luôn chạy thử trước
```

`dry_run=true` chỉ in trạng thái hiện tại bằng `reprepro ls`, không sửa gì.
Chạy thật thì `remove` từng codename, `export`, `deleteunreferenced`, rồi
commit và push.

---

## 7. Các bẫy đã gặp thật, và cách tránh

Bảng dưới là những lỗi đã làm hỏng CI thật, ghi lại để không lặp.

| # | Triệu chứng | Nguyên nhân | Cách tránh |
|---|---|---|---|
| 1 | `dch: command not found` | bước version chạy trước bước cài `devscripts` | cài dependency trước |
| 2 | `sudo: command not found` | container đã là root, không có sudo | dùng helper `run_as_sudo` |
| 3 | `Permission denied` trên apt lock | bỏ sudo sai — runner là user `runner` | (cùng helper trên) |
| 4 | `Cannot find debian/changelog` | chưa `cd` vào source tree | `cd "$source_dir"` trước `dch` |
| 5 | `key is not signature-capable` | key ký hết hạn 2025-03-12 | `gpg --edit-key ... expire 0` |
| 6 | `cannot access .../dists/` | `.deb` bị `git stash` xoá, hoặc ghi sai chỗ | ghi ra `<repo>/dists/`, `.gitignore` đúng |
| 7 | `Unable to locate package build-essential` | distro EOL, archive không còn `Release` | fallback `old-releases`/`archive.debian.org` |
| 8 | 7/10 distro fail cùng lúc | probe EOL dùng `curl` mà container không có → đổi nhầm distro còn sống | probe bằng output của chính `apt-get update` |
| 9 | `is not signed` | archive.debian.org ký bằng key đã nghỉ | thêm `Acquire::AllowInsecureRepositories=true` |
| 10 | `Package 'qemu-user-static' has no installation candidate` | gói bị bỏ từ Ubuntu 24.04 | dùng `docker/setup-qemu-action`, chỉ khi arch khác amd64 |
| 11 | `dh: error: debhelper compat level specified both in debian/compat and via build-dependency on debhelper-compat` | php-* vừa có `debian/compat` vừa khai `debhelper-compat` | chỉ khai một chỗ; đã xoá file `debian/compat` |
| 12 | `E: The repository '... bullseye Release' does not have a Release file` không xuất hiện, nhưng `E: Failed to fetch ... 404` ở bước install | bullseye vẫn 200 cho `dists/.../Release`, chỉ `.deb` 404 | chuyển archive theo **codename** (`buster\|bullseye`), không chờ `apt-get update` báo lỗi |
| 13 | `build-essential : Depends: libc6-dev but it is not going to be installed` trên buster sau khi đã chuyển archive | suite security của buster tên `buster/updates`, không phải `buster-security`; xoá nhầm là mất `libc6-dev` bản mới | tên suite theo codename: buster→`buster/updates`, bullseye→`bullseye-security` |
| 14 | `sed: -e expression #N, char 2: unterminated 's' command` | `run_as_sudo` dùng `$@` không quote → biểu thức sed có dấu cách bị tách arg | quote `"$@"` |
| 15 | `gzip: stdin: not in gzip format` khi tải nguồn php | GitHub API hết hạn mức (60/giờ/IP dùng chung) → `stability` rỗng → tải trang 404 | kiểm `gzip -t`, fallback `git clone` đúng thư mục `<name>-<release>` |
| 16 | `ERROR: Could not find a version that satisfies websockets>=12` | `websockets>=12` cần Python ≥3.8; buster có 3.7, bionic 3.6 | thêm `python_version >= "3.8"` marker vào requirements |
| 17 | php 10/10 distro fail từ một commit | `debian/compat` thêm ngày 2026-05-02, không ai thấy vì index vẫn phục vụ bản cũ | kiểm tra job count; đừng chỉ xem index |
| 18 | `package-sync` force-push sang repo con khi PR | job không có điều kiện event | `if: github.event_name == 'push' && github.ref == 'refs/heads/main'` |
| 19 | Sync php bump submodule package khác | `git submodule update --remote` toàn bộ + `git add src/` | chỉ update 4 submodule php |
| 20 | `! [rejected] main -> main (non-fast-forward)` rồi `CONFLICT in db/packages.db`, publish đỏ và **package mất** | job publish checkout theo SHA trigger; main tiến lên trong lúc chạy; code cũ `git rebase` trên file nhị phân | mỗi lần thử publish lấy `main` mới nhất rồi chạy lại reprepro (idempotent), không rebase |
| 21 | Publish `cancelled` giữa đường, `.deb` không vào index | publish auto-commit lên main → tự kích hoạt run mới → cùng concurrency group + `cancel-in-progress: true` | `paths-ignore` cho db/, dists/, pool/, incoming/, key.gpg; `cancel-in-progress: false` |
| 22 | 4/7 publish `cancelled` dù `cancel-in-progress: false` | GitHub chỉ giữ 1 running + 1 pending mỗi concurrency group; 7 module dùng chung group → job thứ 3 cancel job pending | `concurrency.group` có `${{ inputs.module }}` |
| 23 | `dh_dwz: dwz ... returned exit code 1` (buster/bionic) | dwz 0.12 cũ không xử lý binary PyInstaller | `override_dh_dwz: @true` |
| 24 | `pecl download sqlsrv-` / `parsePackageName(): ""` | `pecl search` output không ổn định và rỗng | lấy version qua https://pecl.php.net/rest/r/<module>/latest.txt trước |
| 25 | `TypeError: 'type' object is not subscriptable` (bionic) | Python 3.6 không có PEP 585; build.sh thiếu `tuple[...]`/`set[...]` | rewrite bằng tokenize, xoá `from __future__ import annotations`, sửa cả `X[...] \| None` |
| 26 | `UnicodeDecodeError: 'ascii' codec can't decode byte 0xe1` (bionic) | pip 3.6 đọc requirements.txt bằng locale codec, comment tiếng Việt | giữ requirements.txt thuần ASCII |
| 27 | sury 200 cho Release nhưng mọi .deb 404 (bullseye) | sury bỏ pool Debian 11, vẫn để dists | probe Filename của gói PHP (php-common) thay vì Release; gunzip Packages.gz |

Hai bẫy đáng nhớ nhất:

**Bẫy 8** — em đã sửa sai một lần. Probe dò EOL bằng `curl`, container
`ubuntu:24.04` không có `curl`, nên probe trả rỗng và script đổi **nhầm**
`noble`, `jammy`, `focal`, `bionic`, `plucky` sang `old-releases`, làm hỏng
7/10 job. Bài học: probe phải phân biệt "không biết" với "chắc chắn 404".

**Bẫy 9** — `AllowUnauthenticated` **không đủ**. Nó chỉ ảnh hưởng bước
`install`, còn `apt-get update` vẫn từ chối Release không ký, để lại list rỗng
và báo lỗi gây hiểu nhầm `libc6-dev is not going to be installed`. Phải có
**cả ba** option:

```
Acquire::Check-Valid-Until=false
Acquire::AllowInsecureRepositories=true
APT::Get::AllowUnauthenticated=true
```

---

## 8. Thêm một package mới vào PPA

Thứ tự bắt buộc:

```bash
# 1. Tạo repo con với cấu trúc:
#    src/build.sh          (build + ghim version + ký)
#    src/debian/           (control, rules, changelog, ...)
#    .github/workflows/main.yml   (build + package-publish)

# 2. Thêm submodule vào ppa — PHẢI trước bước 3, nếu không publish sẽ fail
cd /data/ppa
git submodule add git@github.com:diepxuan/<repo>.git src/diepxuan/<repo>
git commit -m "feat: add <repo> submodule" && git push

# 3. Push repo con — CI tự chạy 2 vòng
```

`detect-changes` tự nhận submodule mới vì nó đọc từ `git submodule status`,
không có danh sách cứng.

---

## 9. Kiểm chứng sau mỗi lần publish

```bash
cd /data/ppa

# Bảng version có khớp index không
python3 scripts/gen-package-versions.py --check

# Pool ↔ index có nhất quán không
cat dists/*/main/binary-*/Packages | grep '^Filename: ' \
  | sed 's/^Filename: //' | sort -u > /tmp/idx.txt
find pool -name '*.deb' | sort > /tmp/pool.txt
diff /tmp/idx.txt /tmp/pool.txt && echo "OK: pool khớp index"

# Chữ ký 10 codename
for d in dists/*/; do gpg --verify "$d/InRelease"; done

# Database reprepro thấy gì
reprepro -b . ls <package>
```

Kỳ vọng sau một lần publish thành công: `pool` và index cùng số file, 10/10
`Good signature`, `reprepro ls` hiện đúng version cho từng codename.

---

## 10. Điều không làm

- Không sửa tay `pool/`, `dists/`, `db/`. Sinh lại bằng reprepro.
- Không thêm job nào khác chạm `db/` ngoài `publish`. Nếu buộc phải, thêm
  `concurrency` với group cố định để serialize — xem MAX-PARALLEL.md §5.2.
- Không commit private key. `key.gpg`, `Release.gpg`, `keyrings/*.gpg` là
  public key — commit bình thường.
- Không export key công khai từ secret CI: keyring thuộc package
  `diepxuan-archive-keyring` (file tĩnh) và `key.gpg` của repo này; export
  mỗi lần build làm binding churn và sqv Debian 13 từ chối InRelease cũ.
- `install.sh` cài keyring qua package, không tự ghi `/usr/share/keyrings`;
  file `sources.list` do `install.sh` sở hữu, package không ship/xoá.
- Không chạy `reprepro-remove` với `dry_run=false` mà chưa xem dry-run trước.
- Không probe EOL bằng một URL duy nhất rồi kết luận — xem bẫy 8 và 9.

---

## 11. Liên quan

- `docs/ARCHITECTURE.md` — kiến trúc repo, chain of trust, tầng Updates
- `docs/PACKAGE-SOURCES.md` — package nào build từ repo nào
- `docs/LAR-M2-SPLIT.md` — ví dụ đầy đủ về tách một package
- `docs/GIT-SIZE.md` — phương án giảm dung lượng repo
- `docs/TROUBLESHOOTING.md` — lỗi phía người dùng (APT/GPG)
