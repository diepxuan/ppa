#!/usr/bin/env bash
set -euo pipefail

REPOSITORY_ONLY=false
for arg in "$@"; do
    case "$arg" in
        --repository-only)
            REPOSITORY_ONLY=true
            ;;
        --help|-h)
            cat <<'USAGE'
Usage: install.sh [--repository-only]

Options:
  --repository-only  Configure the DiepXuan PPA repository only. Do not install ductn.
  --help, -h         Show this help message.
USAGE
            exit 0
            ;;
        *)
            echo "Error: unknown argument: $arg" >&2
            exit 1
            ;;
    esac
done

run_as_sudo() {
    if [[ $EUID -eq 0 ]]; then
        "$@"
        return
    fi

    if command -v sudo >/dev/null 2>&1; then
        sudo "$@"
        return
    fi

    echo "Error: this command requires root privileges or sudo: $*" >&2
    exit 1
}

ensure_gnupg() {
    if command -v gpg >/dev/null 2>&1; then
        return
    fi

    if [[ -f /etc/debian_version ]]; then
        echo "Installing required dependency: gnupg"
        run_as_sudo apt-get update
        run_as_sudo apt-get install -y gnupg
    fi

    if ! command -v gpg >/dev/null 2>&1; then
        echo "Error: required command not found: gpg" >&2
        echo "Install gnupg and run this installer again." >&2
        exit 1
    fi
}

# apt-get update có thể gặp index lệch cache CDN ngay sau khi publish
# ("File has unexpected size ... Mirror sync in progress?"). Thử lại vài lần
# thay vì làm hỏng cả cài đặt.
apt_update_with_retry() {
    local attempt
    for attempt in 1 2 3; do
        if run_as_sudo apt-get update; then
            return 0
        fi
        if [[ "$attempt" -lt 3 ]]; then
            echo "apt-get update lỗi (có thể do cache CDN lệch), thử lại $((attempt + 1))/3..."
            sleep 5
        fi
    done
    echo "Error: apt-get update failed after 3 attempts." >&2
    return 1
}

detect_codename() {
    local codename=""

    if [[ "${OSTYPE:-}" == darwin* ]] && command -v sw_vers >/dev/null 2>&1; then
        codename=$(sw_vers -productVersion | awk -F '.' '{print $1":"$2}')
    fi

    if [[ -f /etc/os-release ]]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        codename=${VERSION_CODENAME:-${UBUNTU_CODENAME:-$codename}}
    fi

    if [[ -f /etc/lsb-release ]]; then
        # shellcheck disable=SC1091
        . /etc/lsb-release
        codename=${DISTRIB_CODENAME:-$codename}
    fi

    if [[ -z "$codename" ]]; then
        echo "Error: unable to detect distribution codename." >&2
        exit 1
    fi

    # Runner Ubuntu-latest đã sang 26.04 "resolute", PPA chỉ tới plucky.
    # Đồng bộ với mapping trong build.sh các package.
    if [[ "$codename" == "resolute" ]]; then
        echo "Warning: this distribution is $codename; using the PPA plucky suite." >&2
        codename="plucky"
    fi

    printf '%s\n' "$codename"
}

try_download_file() {
    local url="$1"
    local output="$2"

    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$url" -o "$output"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$output" "$url"
    else
        echo "Error: neither curl nor wget is available." >&2
        exit 1
    fi
}

download_file() {
    if ! try_download_file "$1" "$2"; then
        echo "Error: failed to download $1" >&2
        exit 1
    fi
}

fingerprint_of() {
    local key_file="$1"
    gpg --show-keys --with-colons --fingerprint "$key_file" 2>/dev/null \
        | awk -F: '$1 == "fpr" {print $10; exit}'
}

sha256_of() {
    local file="$1"
    sha256sum "$file" | awk '{print $1}'
}

# Tìm metadata của package keyring trong file Packages đã tải.
# In ra "Filename<TAB>SHA256".
package_metadata() {
    local index_file="$1"

    awk -v target="diepxuan-archive-keyring" '
        $1 == "Package:" && $2 == target { found = 1; next }
        found && $1 == "Filename:" { filename = $2 }
        found && $1 == "SHA256:" { sha = $2 }
        found && /^$/ { exit }
        END {
            if (filename != "" && sha != "") {
                printf "%s\t%s\n", filename, sha
            }
        }
    ' "$index_file"
}

# Xác minh InRelease bằng keyring lấy từ .deb rồi đối chiếu SHA256 của index
# với digest ghi trong Release (phần được ký). Không tin index chỉ vì HTTPS.
verify_index() {
    local inrelease="$1"
    local keyring="$2"
    local index_file="$3"
    local index_relpath="$4"
    local tmp_dir="$5"
    local gnupg_home release_file expected actual

    gnupg_home=$(mktemp -d)
    if ! GNUPGHOME="$gnupg_home" gpg --batch --no-default-keyring \
        --keyring "$keyring" --verify "$inrelease" >/dev/null 2>&1; then
        echo "Error: InRelease signature verification failed." >&2
        rm -rf "$gnupg_home"
        return 1
    fi

    release_file="$tmp_dir/Release"
    if ! GNUPGHOME="$gnupg_home" gpg --batch --no-default-keyring \
        --keyring "$keyring" --output "$release_file" --decrypt "$inrelease" >/dev/null 2>&1; then
        echo "Error: cannot read signed Release." >&2
        rm -rf "$gnupg_home"
        return 1
    fi
    rm -rf "$gnupg_home"

    expected=$(awk -v p="$index_relpath" '
        /^SHA256:/ { s = 1; next }
        /^[^ ]/ { s = 0 }
        s && $3 == p { print $1 }
    ' "$release_file")
    actual=$(sha256_of "$index_file")

    if [[ -z "$expected" || "$actual" != "$expected" ]]; then
        echo "Error: $index_relpath hash mismatch against signed Release." >&2
        echo "Expected: ${expected:-unknown}" >&2
        echo "Actual:   $actual" >&2
        return 1
    fi

    echo "Verified InRelease signature and index digest."
    return 0
}

# CDN (Cloudflare) cache Packages.gz 4 giờ, lâu hơn InRelease (600s) và
# thay đổi theo từng lần publish. Trong cửa sổ đó, InRelease mới có digest
# mới nhưng index còn bản cũ → hash mismatch. Thêm query param để buộc CDN
# MISS, lấy bản từ origin; chỉ áp cho http(s), giữ nguyên URL file:// cho
# test local.
cache_buster_url() {
    local url="$1"
    if [[ "$url" == http://* || "$url" == https://* ]]; then
        if [[ "$url" == *"?"* ]]; then
            printf '%s&cb=%s%s\n' "$url" "$RANDOM" "$RANDOM"
        else
            printf '%s?cb=%s%s\n' "$url" "$RANDOM" "$RANDOM"
        fi
    else
        printf '%s\n' "$url"
    fi
}

# Cài keyring bằng package diepxuan-archive-keyring.
#
# Package là chủ sở hữu keyring (một file tĩnh trong .deb với binding cố
# định). Script KHÔNG tự ghi keyring nữa: trước đây install.sh và package
# cùng ghi /usr/share/keyrings/diepxuan.gpg, nên hai bên đè nhau.
#
# Bootstrap khi máy chưa có PPA trong sources.list:
#   1. Tải InRelease + Packages của đúng codename/arch qua HTTPS.
#   2. Lấy .deb từ index, đối chiếu SHA256.
#   3. Lấy keyring trong .deb, so fingerprint với hằng số hardcode.
#   4. Xác minh chữ ký InRelease bằng chính keyring đó, rồi đối chiếu SHA256
#      của Packages với digest trong Release đã ký.
# Nhờ bước 3-4, kể cả kênh HTTPS bị chặn cũng không cài được .deb giả: keyring
# phải đúng fingerprint đã ghim, và mọi index/.deb đều truy về chữ ký PPA.
# Sau đó cài package bằng apt (dependency được resolve), keyring do package
# quản lý (dpkg -S báo diepxuan-archive-keyring) và apt tin được PPA.
install_archive_keyring() {
    local arch base_url index_dir packages_rel packages_file inrelease
    local metadata filename expected_sha deb_path tmp_dir keyring_file fingerprint installed_version

    arch=$(dpkg --print-architecture 2>/dev/null || echo amd64)
    base_url="$REPO_URL/dists/$CODENAME"
    index_dir="$base_url/main/binary-$arch"

    tmp_dir=$(mktemp -d)
    cleanup() {
        rm -rf "$tmp_dir"
    }
    trap cleanup RETURN

    echo "Verifying $REPO_URL for $CODENAME/$arch..."
    inrelease="$tmp_dir/InRelease"

    local attempt verified=false
    for attempt in 1 2 3; do
        if [[ "$attempt" -gt 1 ]]; then
            echo "Retry $attempt/3: tải lại InRelease + index (bỏ qua cache CDN)..."
            rm -rf "$tmp_dir/extract"
        fi

        download_file "$(cache_buster_url "$base_url/InRelease")" "$inrelease"

        if try_download_file "$(cache_buster_url "$index_dir/Packages.gz")" "$tmp_dir/Packages.gz" 2>/dev/null; then
            gzip -dc "$tmp_dir/Packages.gz" > "$tmp_dir/Packages"
            packages_rel="main/binary-$arch/Packages.gz"
            packages_file="$tmp_dir/Packages.gz"
        elif try_download_file "$(cache_buster_url "$index_dir/Packages")" "$tmp_dir/Packages" 2>/dev/null; then
            packages_rel="main/binary-$arch/Packages"
            packages_file="$tmp_dir/Packages"
        else
            echo "Error: cannot download package index from $index_dir" >&2
            exit 1
        fi

        metadata=$(package_metadata "$tmp_dir/Packages")
        if [[ -z "$metadata" ]]; then
            echo "Error: diepxuan-archive-keyring not found for $CODENAME/$arch" >&2
            echo "This codename may not be published yet." >&2
            exit 1
        fi
        filename=${metadata%%$'\t'*}
        expected_sha=${metadata##*$'\t'}

        deb_path="$tmp_dir/diepxuan-archive-keyring.deb"
        if ! try_download_file "$(cache_buster_url "$REPO_URL/$filename")" "$deb_path" 2>/dev/null; then
            echo "Error: cannot download $filename (index và PPA có thể đang lệch cache)." >&2
            continue
        fi
        if [[ "$(sha256_of "$deb_path")" != "$expected_sha" ]]; then
            echo "Error: SHA256 mismatch for $filename (index/deb lệch cache)." >&2
            continue
        fi

        mkdir -p "$tmp_dir/extract"
        if ! dpkg-deb -x "$deb_path" "$tmp_dir/extract" >/dev/null 2>&1; then
            echo "Error: cannot extract $filename." >&2
            exit 1
        fi
        keyring_file="$tmp_dir/extract/usr/share/keyrings/diepxuan.gpg"
        if [[ ! -f "$keyring_file" ]]; then
            echo "Error: $filename does not contain the keyring." >&2
            exit 1
        fi

        fingerprint=$(fingerprint_of "$keyring_file")
        if [[ "$fingerprint" != "$EXPECTED_KEY_FINGERPRINT" ]]; then
            echo "Error: keyring fingerprint mismatch in package." >&2
            echo "Expected: $EXPECTED_KEY_FINGERPRINT" >&2
            echo "Actual:   ${fingerprint:-unknown}" >&2
            exit 1
        fi

        if verify_index "$inrelease" "$keyring_file" "$packages_file" "$packages_rel" "$tmp_dir"; then
            verified=true
            break
        fi
    done

    if [[ "$verified" != "true" ]]; then
        echo "Error: không xác minh được index sau 3 lần thử." >&2
        echo "PPA có thể đang publish dở, hoặc CDN cache lệch — thử lại sau ít phút." >&2
        exit 1
    fi

    # Dùng apt (không phải `dpkg -i`) để dependency của package được resolve.
    # Bản 1.0.3 đã publish còn Depends lsb-release/curl/gnupg; `dpkg -i` để
    # package ở trạng thái unconfigured, postinst không chạy, apt sau đó báo
    # lỗi dependency. Với bản 1.0.4 trở đi thì package không còn Depends ngoài
    # ${misc:Depends}, nhưng người dùng có thể vẫn nhận bản cũ từ index.
    #
    # Nếu package đã cài đúng bản nhưng keyring trên máy khác nội dung (do
    # install.sh cũ ghi đè, hoặc keyring cũ), ép cài lại để dpkg trả file về
    # bản của package.
    installed_version=""
    if command -v dpkg-query >/dev/null 2>&1; then
        installed_version=$(dpkg-query -W -f='${Version}' diepxuan-archive-keyring 2>/dev/null || true)
    fi

    echo "Installing diepxuan-archive-keyring..."
    if [[ -n "$installed_version" ]]; then
        run_as_sudo apt-get install -y --reinstall "$deb_path"
    else
        run_as_sudo apt-get install -y "$deb_path"
    fi

    if ! command -v dpkg-query >/dev/null 2>&1 \
        || ! dpkg-query -W -f='${Status}' diepxuan-archive-keyring 2>/dev/null | grep -q "install ok installed"; then
        echo "Error: diepxuan-archive-keyring was not installed." >&2
        exit 1
    fi

    if [[ -f "$KEYRING_PATH" ]]; then
        fingerprint=$(fingerprint_of "$KEYRING_PATH")
        if [[ "$fingerprint" != "$EXPECTED_KEY_FINGERPRINT" ]]; then
            echo "Error: installed keyring fingerprint mismatch." >&2
            echo "Expected: $EXPECTED_KEY_FINGERPRINT" >&2
            echo "Actual:   ${fingerprint:-unknown}" >&2
            exit 1
        fi
        echo "Keyring installed by diepxuan-archive-keyring: $KEYRING_PATH"
    else
        echo "Error: $KEYRING_PATH missing after installing diepxuan-archive-keyring." >&2
        exit 1
    fi
}

REPO_URL=${REPO_URL:-"https://ppa.diepxuan.com"}
REPO_URL=${REPO_URL%/}
KEYRING_PATH=${KEYRING_PATH:-"/usr/share/keyrings/diepxuan.gpg"}
SOURCES_LIST_PATH=${SOURCES_LIST_PATH:-"/etc/apt/sources.list.d/diepxuan.list"}
EXPECTED_KEY_FINGERPRINT=${EXPECTED_KEY_FINGERPRINT:-"C8BD5D6C638E8A11938929267E0EC917A5074BD3"}
CODENAME=${CODENAME:-$(detect_codename)}

ensure_gnupg

install_archive_keyring

repo_line="deb [signed-by=$KEYRING_PATH] $REPO_URL $CODENAME main"
echo "Configuring repository: $repo_line"
printf '%s\n' "$repo_line" | run_as_sudo tee "$SOURCES_LIST_PATH" >/dev/null

apt_update_with_retry

if [[ "$REPOSITORY_ONLY" == "false" ]]; then
    run_as_sudo apt install ductn -y --purge --auto-remove
else
    echo "Repository setup complete. Install ductn manually with: sudo apt install ductn"
fi
