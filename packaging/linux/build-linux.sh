#!/usr/bin/env bash
set -euo pipefail

FORMAT="all"
VERSION=""
SKIP_CYTHON=0
SKIP_TERMINAL=0
SKIP_SYSLOG=0
SKIP_GOCORE=0
SKIP_SMOKE=0

usage() {
    cat <<'EOF'
Usage: packaging/linux/build-linux.sh [options]

Options:
  --format <deb|rpm|all>   Package format to build (default: all available)
  --version <ver>          Override version from pyproject.toml
  --skip-cython            Skip Cython acceleration build
  --skip-terminal          Skip Rust cams-terminal build
  --skip-syslog            Skip C++ cams-syslog-collector build
  --skip-gocore            Skip Go cams-automation build
  --skip-smoke             Skip PyInstaller smoke tests
  -h, --help               Show this help
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --format)
            FORMAT="${2:-}"
            shift 2
            ;;
        --version)
            VERSION="${2:-}"
            shift 2
            ;;
        --skip-cython) SKIP_CYTHON=1; shift ;;
        --skip-terminal) SKIP_TERMINAL=1; shift ;;
        --skip-syslog) SKIP_SYSLOG=1; shift ;;
        --skip-gocore) SKIP_GOCORE=1; shift ;;
        --skip-smoke) SKIP_SMOKE=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

case "$FORMAT" in
    deb|rpm|all) ;;
    *) echo "Invalid --format: $FORMAT (expected deb, rpm, or all)" >&2; exit 2 ;;
esac

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

if ! command -v uv >/dev/null 2>&1; then
    echo "ERROR: uv is required. Install it from https://docs.astral.sh/uv/." >&2
    exit 1
fi

echo "Synchronizing Python build environment..."
uv sync --extra packaging --extra speed --python 3.12 --locked

echo "Validating project structure..."
uv run --python 3.12 python scripts/validate_structure.py

if [ -z "$VERSION" ]; then
    VERSION="$(uv run --python 3.12 python -c "import tomllib; print(tomllib.load(open('pyproject.toml','rb'))['project']['version'])")"
fi
VERSION="${VERSION#v}"
echo "Building CAMS Linux package version: $VERSION (format: $FORMAT)"

mkdir -p "$REPO_ROOT/bin"

if [ "$SKIP_GOCORE" -eq 0 ] && command -v go >/dev/null 2>&1; then
    echo "Building CAMS Automation Engine (Go)..."
    (
        cd "$REPO_ROOT/gocore"
        go test ./...
        go build -trimpath -ldflags "-s -w -X main.version=$VERSION" \
            -o "$REPO_ROOT/bin/cams-automation" ./cmd/gocore
    )
elif [ "$SKIP_GOCORE" -eq 0 ]; then
    echo "WARNING: Go not found; packaging without cams-automation." >&2
fi

if [ "$SKIP_SYSLOG" -eq 0 ] && command -v cmake >/dev/null 2>&1; then
    echo "Building native Syslog collector (C++)..."
    if ! bash "$REPO_ROOT/native/syslog_collector/build.sh"; then
        echo "WARNING: Native Syslog collector failed to build; continuing without it." >&2
    fi
elif [ "$SKIP_SYSLOG" -eq 0 ]; then
    echo "WARNING: CMake not found; packaging without cams-syslog-collector." >&2
fi

if [ "$SKIP_TERMINAL" -eq 0 ] && command -v cargo >/dev/null 2>&1; then
    echo "Building CAMS Terminal companion (Rust)..."
    if ! cargo build --release --manifest-path "$REPO_ROOT/vendor/alacritty/Cargo.toml" --bin cams-terminal; then
        echo "WARNING: cams-terminal failed to build; continuing without it." >&2
    fi
elif [ "$SKIP_TERMINAL" -eq 0 ]; then
    echo "WARNING: Cargo not found; packaging without cams-terminal." >&2
fi

if [ "$SKIP_CYTHON" -eq 0 ]; then
    echo "Building optional Cython acceleration..."
    if ! uv run --python 3.12 python setup_cython.py build_ext --inplace --force; then
        echo "WARNING: Cython acceleration failed; packaging Python fallback." >&2
    fi
fi

echo "Building PyInstaller Linux one-folder bundle..."
uv run --python 3.12 pyinstaller --noconfirm --clean \
    --distpath "$REPO_ROOT/dist/linux" \
    --workpath "$REPO_ROOT/build/linux" \
    "$REPO_ROOT/packaging/linux/cams.spec"

DIST_DIR="$REPO_ROOT/dist/linux/CAMS"

if [ "$SKIP_SMOKE" -eq 0 ]; then
    echo "Running packaged executable smoke tests..."
    "$DIST_DIR/CAMS" --packaging-smoke-test
    QT_QPA_PLATFORM=offscreen "$DIST_DIR/CAMS" --packaging-qml-smoke-test
fi

PKG_OUT="$REPO_ROOT/dist/packages"
mkdir -p "$PKG_OUT"

build_deb() {
    if ! command -v dpkg-deb >/dev/null 2>&1; then
        echo "ERROR: dpkg-deb is required to build .deb packages." >&2
        return 1
    fi
    echo "Building .deb package..."
    local stage="$REPO_ROOT/build/deb/cams_${VERSION}_amd64"
    rm -rf "$stage"
    mkdir -p \
        "$stage/DEBIAN" \
        "$stage/opt/cams" \
        "$stage/usr/bin" \
        "$stage/usr/share/applications" \
        "$stage/usr/share/icons/hicolor/scalable/apps" \
        "$stage/usr/share/icons/hicolor/256x256/apps"

    cp -a "$DIST_DIR/." "$stage/opt/cams/"

    cat > "$stage/usr/bin/cams" <<'EOF'
#!/usr/bin/env sh
set -eu
data_home=${XDG_DATA_HOME:-$HOME/.local/share}
export CAMS_DATA_DIR="${CAMS_DATA_DIR:-$data_home/cams/data}"
mkdir -p "$CAMS_DATA_DIR"
export PATH="/opt/cams/_internal/bin:$PATH"
exec /opt/cams/CAMS "$@"
EOF
    chmod 0755 "$stage/usr/bin/cams"

    if [ -x "$stage/opt/cams/_internal/bin/cams-automation" ]; then
        ln -sfn /opt/cams/_internal/bin/cams-automation "$stage/usr/bin/cams-automation"
        ln -sfn /opt/cams/_internal/bin/cams-automation "$stage/usr/bin/gocore"
    fi
    if [ -x "$stage/opt/cams/_internal/bin/cams-terminal" ]; then
        ln -sfn /opt/cams/_internal/bin/cams-terminal "$stage/usr/bin/cams-terminal"
    fi

    install -m 0644 "$REPO_ROOT/packaging/linux/cams.desktop" "$stage/usr/share/applications/cams.desktop"
    install -m 0644 "$REPO_ROOT/UI/resources/brand/logo.svg" "$stage/usr/share/icons/hicolor/scalable/apps/cams.svg"
    install -m 0644 "$REPO_ROOT/UI/resources/brand/logo.png" "$stage/usr/share/icons/hicolor/256x256/apps/cams.png"

    local installed_size
    installed_size="$(du -sk "$stage/opt" "$stage/usr" | awk '{sum += $1} END {print sum}')"

    cat > "$stage/DEBIAN/control" <<EOF
Package: cams
Version: ${VERSION}
Section: net
Priority: optional
Architecture: amd64
Installed-Size: ${installed_size}
Maintainer: NetCamsTeam <https://github.com/viet15t12/CAMS>
Homepage: https://github.com/viet15t12/CAMS
Depends: libc6, libx11-6, libx11-xcb1, libxext6, libxcb1, libxkbcommon0, libxkbcommon-x11-0, libwayland-client0, libwayland-cursor0, libxcb-cursor0, libxcb-icccm4, libxcb-image0, libxcb-keysyms1, libxcb-render-util0, libxcb-shape0, libgl1, libegl1
Description: Centralized network device management and automation
 CAMS is a PyQt6/QML desktop application for centralized network device
 management, configuration workflows, Syslog monitoring, and automation.
EOF

    cat > "$stage/DEBIAN/postinst" <<'EOF'
#!/usr/bin/env sh
set -e
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi
EOF
    chmod 0755 "$stage/DEBIAN/postinst"
    cp "$stage/DEBIAN/postinst" "$stage/DEBIAN/postrm"
    chmod 0755 "$stage/DEBIAN/postrm"

    local deb_out="$PKG_OUT/cams-${VERSION}-linux-amd64.deb"
    dpkg-deb --root-owner-group --build "$stage" "$deb_out"
    echo "Created: $deb_out"
}

build_rpm() {
    if ! command -v rpmbuild >/dev/null 2>&1; then
        echo "ERROR: rpmbuild is required to build .rpm packages." >&2
        return 1
    fi
    echo "Building .rpm package..."
    local rpm_top="$REPO_ROOT/build/rpm"
    rm -rf "$rpm_top"
    mkdir -p "$rpm_top"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}

    # RPM version cannot contain hyphens; convert - to ~
    local rpm_ver="${VERSION//-/\~}"
    rpmbuild -bb \
        --define "_topdir $rpm_top" \
        --define "cams_version $rpm_ver" \
        --define "cams_dist_dir $DIST_DIR" \
        --define "cams_source_dir $REPO_ROOT" \
        "$REPO_ROOT/packaging/linux/cams.rpm.spec"

    local built_rpm
    built_rpm="$(find "$rpm_top/RPMS" -name '*.rpm' | head -n 1)"
    if [ -z "$built_rpm" ]; then
        echo "ERROR: rpmbuild produced no .rpm file." >&2
        return 1
    fi
    local rpm_out="$PKG_OUT/cams-${VERSION}-linux-x86_64.rpm"
    cp -f "$built_rpm" "$rpm_out"
    echo "Created: $rpm_out"
}

if [ "$FORMAT" = "deb" ] || { [ "$FORMAT" = "all" ] && command -v dpkg-deb >/dev/null 2>&1; }; then
    build_deb
fi

if [ "$FORMAT" = "rpm" ] || { [ "$FORMAT" = "all" ] && command -v rpmbuild >/dev/null 2>&1; }; then
    build_rpm
fi

(
    cd "$PKG_OUT"
    shopt -s nullglob
    files=(*.deb *.rpm)
    if [ "${#files[@]}" -gt 0 ]; then
        sha256sum "${files[@]}" > SHA256SUMS.txt
        echo "Generated $PKG_OUT/SHA256SUMS.txt"
    fi
)
