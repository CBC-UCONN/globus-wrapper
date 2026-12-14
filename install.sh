#!/usr/bin/env bash
set -euo pipefail

SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKING_DIR="$PWD"
PREFIX="${GLOBUS_TOOLS_PREFIX:-.globus-tools}"
BIN_DIR="${GLOBUS_TOOLS_BIN_DIR:-}"
PYTHON="${PYTHON:-python3}"
UNINSTALL=0

usage() {
  cat <<'EOF'
Usage: ./install.sh [--prefix DIRECTORY] [--bin-dir DIRECTORY] [--python PYTHON]
       ./install.sh --uninstall [--prefix DIRECTORY] [--bin-dir DIRECTORY]

The default prefix is <working-directory>/.globus-tools.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prefix) [[ $# -ge 2 ]] || { usage >&2; exit 1; }; PREFIX="$2"; shift 2 ;;
    --bin-dir) [[ $# -ge 2 ]] || { usage >&2; exit 1; }; BIN_DIR="$2"; shift 2 ;;
    --python) [[ $# -ge 2 ]] || { usage >&2; exit 1; }; PYTHON="$2"; shift 2 ;;
    --uninstall) UNINSTALL=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

[[ -n "$PREFIX" ]] || { echo "An installation prefix is required; use --prefix DIRECTORY" >&2; usage >&2; exit 1; }
[[ "$PREFIX" = /* ]] || PREFIX="$WORKING_DIR/$PREFIX"
BIN_DIR="${BIN_DIR:-$PREFIX/bin}"
[[ "$BIN_DIR" = /* ]] || BIN_DIR="$WORKING_DIR/$BIN_DIR"

if [[ "$UNINSTALL" -eq 1 ]]; then
  mkdir -p "$BIN_DIR"
  rm -f -- "$BIN_DIR/globus-tools"
  for script in "$SOURCE_DIR"/bin/*.sh; do
    [[ -e "$script" ]] || continue
    name="$(basename "$script" .sh)"
    rm -f -- "$BIN_DIR/$name" "$BIN_DIR/globus-tools-$name" "$BIN_DIR/globus-wrapper-$name"
  done
  rm -rf -- "$PREFIX"
  echo "Removed Globus Tools from $PREFIX and command wrappers from $BIN_DIR" >&2
  exit 0
fi

[[ -x "$PYTHON" || -n "$(command -v "$PYTHON" 2>/dev/null || true)" ]] || { echo "Python interpreter not found: $PYTHON" >&2; exit 1; }

if [[ "$PREFIX" == "$SOURCE_DIR" ]]; then
  echo "Refusing to install over the source directory: $PREFIX" >&2
  exit 1
fi

rm -rf -- "$PREFIX"
mkdir -p "$PREFIX" "$BIN_DIR"

PREFIX_REL=""
case "$PREFIX" in
  "$SOURCE_DIR"/*) PREFIX_REL="${PREFIX#"$SOURCE_DIR"/}" ;;
esac

TAR_EXCLUDES=(--exclude=.git --exclude=.venv --exclude='*.env' --exclude='*__pycache__*')
[[ -n "$PREFIX_REL" ]] && TAR_EXCLUDES+=(--exclude="$PREFIX_REL" --exclude="${PREFIX_REL}/*")

tar -C "$SOURCE_DIR" "${TAR_EXCLUDES[@]}" -cf - . | tar -C "$PREFIX" -xf -

"$PYTHON" -m venv "$PREFIX/.venv"
"$PREFIX/.venv/bin/python" -m pip install --upgrade pip
"$PREFIX/.venv/bin/python" -m pip install -r "$PREFIX/requirements.txt"

for script in "$PREFIX/bin"/*.sh; do
  [[ -e "$script" ]] || continue
  name="$(basename "$script" .sh)"
  rm -f -- "$BIN_DIR/globus-tools-$name" "$BIN_DIR/globus-wrapper-$name"
done

quote_word() { printf '%q' "$1"; }

for script in "$PREFIX/bin"/*.sh; do
  [[ -e "$script" ]] || continue
  name="$(basename "$script" .sh)"
  [[ "$name" == yaml-value ]] && continue
  wrapper="$BIN_DIR/$name"
  {
    printf '#!/usr/bin/env bash\nset -euo pipefail\n'
    printf 'exec '
    quote_word "$PREFIX/bin/$name.sh"
    printf ' "$@"\n'
  } > "$wrapper"
  chmod 755 "$wrapper"
done

cat >&2 <<EOF
Installed Globus Tools
Prefix: $PREFIX
Commands: $BIN_DIR/<command>
EOF
