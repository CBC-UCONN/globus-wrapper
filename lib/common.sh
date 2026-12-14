#!/usr/bin/env bash

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_FILE="${GLOBUS_TOOLS_CONFIG_DIR:-$HOME/.config/globus-tools}/config.env"

[[ -f "$CONFIG_FILE" ]] || { echo "Config not found: $CONFIG_FILE" >&2; exit 1; }
case "$(stat -c %a "$CONFIG_FILE")" in
  600|400) ;;
  *) echo "Refusing to use $CONFIG_FILE: permissions must be 600 or 400" >&2; exit 1 ;;
esac
[[ "$(stat -c %u "$CONFIG_FILE")" == "$(id -u)" ]] || { echo "Refusing to use $CONFIG_FILE: file must be owned by the current user" >&2; exit 1; }

unset GLOBUS_CLIENT_ID GLOBUS_CLIENT_SECRET GLOBUS_CLI_CLIENT_ID GLOBUS_CLI_CLIENT_SECRET GLOBUS_ENDPOINT_ID GLOBUS_MAPPED_COLLECTION_ID GLOBUS_DATA_ROOT GLOBUS_MAPPED_DATA_ROOT GLOBUS_IDENTITY_ID
set -a
# shellcheck disable=SC1090
source "$CONFIG_FILE"
set +a

if [[ -n "${GLOBUS_CLI_CLIENT_ID:-}" || -n "${GLOBUS_CLI_CLIENT_SECRET:-}" ]]; then
  echo "Rename GLOBUS_CLI_CLIENT_ID and GLOBUS_CLI_CLIENT_SECRET in $CONFIG_FILE to GLOBUS_CLIENT_ID and GLOBUS_CLIENT_SECRET" >&2
  exit 1
fi
unset GLOBUS_CLI_CLIENT_ID GLOBUS_CLI_CLIENT_SECRET
if [[ -n "${GLOBUS_CLIENT_ID:-}" || -n "${GLOBUS_CLIENT_SECRET:-}" ]]; then
  [[ -n "${GLOBUS_CLIENT_ID:-}" && -n "${GLOBUS_CLIENT_SECRET:-}" ]] || { echo "Set both GLOBUS_CLIENT_ID and GLOBUS_CLIENT_SECRET in $CONFIG_FILE, or omit both for interactive login" >&2; exit 1; }
  export GLOBUS_CLI_CLIENT_ID="$GLOBUS_CLIENT_ID"
  export GLOBUS_CLI_CLIENT_SECRET="$GLOBUS_CLIENT_SECRET"
fi

GLOBUS="${GLOBUS_BIN:-$REPO_DIR/.venv/bin/globus}"
PYTHON="${GLOBUS_PYTHON:-$REPO_DIR/.venv/bin/python}"
export GLOBUS PYTHON
[[ -x "$GLOBUS" ]] || { echo "Run 'make setup' in a checkout or 'make install' for an installation (no $GLOBUS)" >&2; exit 1; }
[[ -x "$PYTHON" ]] || { echo "Run 'make setup' in a checkout or 'make install' for an installation (no $PYTHON)" >&2; exit 1; }

: "${GLOBUS_ENDPOINT_ID:?missing in $CONFIG_FILE}"
: "${GLOBUS_MAPPED_COLLECTION_ID:?missing in $CONFIG_FILE}"
GLOBUS_DATA_ROOT="${GLOBUS_DATA_ROOT:-/}"
[[ "$GLOBUS_DATA_ROOT" == /* ]] || { echo "GLOBUS_DATA_ROOT must be an absolute path" >&2; exit 1; }
GLOBUS_MAPPED_DATA_ROOT="${GLOBUS_MAPPED_DATA_ROOT:-/}"
[[ "$GLOBUS_MAPPED_DATA_ROOT" == /* && "/${GLOBUS_MAPPED_DATA_ROOT#/}/" != *"/../"* && "/${GLOBUS_MAPPED_DATA_ROOT#/}/" != *"/./"* ]] || { echo "GLOBUS_MAPPED_DATA_ROOT must be an absolute collection path without . or .. segments" >&2; exit 1; }