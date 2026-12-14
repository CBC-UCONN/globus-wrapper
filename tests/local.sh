#!/usr/bin/env bash
set -euo pipefail
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEMP_DIR"' EXIT
mkdir "$TEMP_DIR/config" "$TEMP_DIR/data"
export GLOBUS_TOOLS_CONFIG_DIR="$TEMP_DIR/config"
export GLOBUS_BIN="$REPO_DIR/tests/mock-globus.sh"
export MOCK_STATE="$TEMP_DIR/state"
export MOCK_ROLE_STATE="$TEMP_DIR/role-state"
export MOCK_GROUP_STATE="$TEMP_DIR/group-state"
export PYTHONPATH="$REPO_DIR/tests/mock_modules${PYTHONPATH:+:$PYTHONPATH}"
printf 'GLOBUS_ENDPOINT_ID=00000000-0000-0000-0000-000000000001\nGLOBUS_MAPPED_COLLECTION_ID=test\n' > "$TEMP_DIR/config/config.env"
chmod 600 "$TEMP_DIR/config/config.env"
export MOCK_AUTH_MODE=interactive
export GLOBUS_CLI_CLIENT_ID=inherited GLOBUS_CLI_CLIENT_SECRET=inherited
export GLOBUS_CLIENT_ID=inherited GLOBUS_CLIENT_SECRET=inherited
export GLOBUS_DATA_ROOT=/inherited
cat > "$TEMP_DIR/mock-python" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$1" == -m && "$2" == venv ]]; then
  mkdir -p "$3/bin"
  cp -- "$0" "$3/bin/python"
else
  [[ "$1" == -m && "$2" == pip && "$3" == install ]]
fi
EOF
chmod +x "$TEMP_DIR/mock-python"
"$REPO_DIR/install.sh" --prefix "$TEMP_DIR/install" --python "$TEMP_DIR/mock-python"
for script in "$REPO_DIR"/bin/*.sh; do
  cmp "$script" "$TEMP_DIR/install/bin/$(basename "$script" .sh)"
  test ! -e "$TEMP_DIR/install/bin/$(basename "$script")"
done
for helper in "$REPO_DIR"/lib/*.sh "$REPO_DIR"/lib/*.py; do
  cmp "$helper" "$TEMP_DIR/install/lib/$(basename "$helper")"
done
test ! -e "$TEMP_DIR/install/tests"
test ! -e "$TEMP_DIR/install/Makefile"
test ! -e "$TEMP_DIR/install/requirements.txt"
[[ "$("$TEMP_DIR/install/bin/list-groups")" == 'Research Project Collaborators' ]]
"$REPO_DIR/install.sh" --prefix "$TEMP_DIR/custom-install" --bin-dir "$TEMP_DIR/custom-bin" --python "$TEMP_DIR/mock-python"
cmp "$REPO_DIR/bin/list-groups.sh" "$TEMP_DIR/custom-install/bin/list-groups"
[[ "$("$TEMP_DIR/custom-bin/list-groups")" == 'Research Project Collaborators' ]]
"$REPO_DIR/install.sh" --uninstall --prefix "$TEMP_DIR/custom-install" --bin-dir "$TEMP_DIR/custom-bin"
test ! -e "$TEMP_DIR/custom-install"
test ! -e "$TEMP_DIR/custom-bin/list-groups"
bash -c 'source "$1/lib/common.sh"; [[ "$GLOBUS_DATA_ROOT" == / ]]' _ "$REPO_DIR"
MOCK_EXPECT_MAPPED=1 bash "$REPO_DIR/bin/list-collections.sh" > "$TEMP_DIR/list-output"
printf 'GLOBUS_DATA_ROOT=\n' >> "$TEMP_DIR/config/config.env"
bash -c 'source "$1/lib/common.sh"; [[ "$GLOBUS_DATA_ROOT" == / ]]' _ "$REPO_DIR"
printf 'GLOBUS_DATA_ROOT=relative\n' >> "$TEMP_DIR/config/config.env"
if bash "$REPO_DIR/bin/list-collections.sh" > "$TEMP_DIR/list-output" 2> "$TEMP_DIR/list-error"; then
  echo 'FAIL: relative data root was accepted' >&2
  exit 1
fi
grep -q 'GLOBUS_DATA_ROOT must be an absolute path' "$TEMP_DIR/list-error"
printf 'GLOBUS_DATA_ROOT=%q\n' "$TEMP_DIR/data" >> "$TEMP_DIR/config/config.env"
MOCK_EXPECT_MAPPED=1 MOCK_FULL_LIST=1 bash "$REPO_DIR/bin/list-collections.sh" > "$TEMP_DIR/list-output"
[[ $(wc -l < "$TEMP_DIR/list-output") -eq 26 ]]
grep -Fxq $'0\t\tCollection 0' "$TEMP_DIR/list-output"
grep -Fxq $'later-id\texample, research\tLater collection' "$TEMP_DIR/list-output"
[[ "$(MOCK_EXPECT_MAPPED=1 MOCK_FULL_LIST=1 bash "$REPO_DIR/bin/find-collections.sh" example)" == later-id ]]
if MOCK_REPEAT_MARKER=1 bash "$REPO_DIR/bin/list-collections.sh" > "$TEMP_DIR/list-output" 2> "$TEMP_DIR/list-error"; then
  echo 'FAIL: repeated marker was accepted' >&2
  exit 1
fi
grep -q 'missing or repeated page marker' "$TEMP_DIR/list-error"
if bash "$REPO_DIR/bin/list-collections.sh" unexpected > "$TEMP_DIR/list-output" 2> "$TEMP_DIR/list-error"; then
  echo 'FAIL: unexpected argument was accepted' >&2
  exit 1
fi
grep -q 'Usage:' "$TEMP_DIR/list-error"
"$REPO_DIR/bin/delete-group.sh" group-id
[[ $(<"$MOCK_GROUP_STATE") == group-id ]]
rm -- "$MOCK_GROUP_STATE"
for invalid in '' --help; do
  if "$REPO_DIR/bin/delete-group.sh" "$invalid" 2> "$TEMP_DIR/group-error"; then
    echo 'FAIL: invalid group ID was accepted' >&2
    exit 1
  fi
  grep -q 'Usage:' "$TEMP_DIR/group-error"
done
if "$REPO_DIR/bin/delete-group.sh" group-id extra 2> "$TEMP_DIR/group-error"; then
  echo 'FAIL: extra group deletion argument was accepted' >&2
  exit 1
fi
grep -q 'Usage:' "$TEMP_DIR/group-error"
if MOCK_GROUP_DELETE_FAIL=1 "$REPO_DIR/bin/delete-group.sh" group-id; then
  echo 'FAIL: group deletion failure was ignored' >&2
  exit 1
fi
test ! -e "$MOCK_GROUP_STATE"
mkdir "$TEMP_DIR/data/example"
cp "$REPO_DIR/tests/fixtures/project_metadata.yml" "$TEMP_DIR/data/example/"
MOCK_EXPECT_PATH=/example MOCK_EXPECT_NAME='Example project' "$REPO_DIR/bin/create-collection.sh" example 'Example project'
[[ "$("$REPO_DIR/bin/find-collections.sh" example)" == mock-id ]]
for role in administrator access_manager activity_manager activity_monitor; do
  MOCK_EXPECT_ROLE="$role" "$REPO_DIR/bin/add-collection-role.sh" 00000000-0000-0000-0000-000000000002 person@example.test "$role"
  test -s "$MOCK_ROLE_STATE"
  rm -- "$MOCK_ROLE_STATE"
done
if "$REPO_DIR/bin/add-collection-role.sh" 00000000-0000-0000-0000-000000000002 person@example.test --allow-sharing 2> "$TEMP_DIR/sharing-error"; then
  echo 'FAIL: invalid role was accepted' >&2
  exit 1
fi
grep -q 'Invalid collection role' "$TEMP_DIR/sharing-error"
test ! -e "$MOCK_ROLE_STATE"
if MOCK_WRONG_ENDPOINT=1 "$REPO_DIR/bin/add-collection-role.sh" 00000000-0000-0000-0000-000000000002 person@example.test administrator 2> "$TEMP_DIR/endpoint-error"; then
  echo 'FAIL: collection outside the configured endpoint was accepted' >&2
  exit 1
fi
test ! -e "$MOCK_ROLE_STATE"
if MOCK_MISSING_AUTH=1 "$REPO_DIR/bin/add-collection-role.sh" 00000000-0000-0000-0000-000000000002 person@example.test administrator 2> "$TEMP_DIR/auth-error"; then
  echo 'FAIL: missing Auth login was accepted' >&2
  exit 1
fi
grep -q 'session update --scope urn:globus:auth:scope:auth.globus.org:view_identities' "$TEMP_DIR/auth-error"
if grep -q 'Traceback' "$TEMP_DIR/auth-error"; then
  echo 'FAIL: missing Auth login produced a traceback' >&2
  exit 1
fi
"$REPO_DIR/bin/delete-collection.sh" mock-id
[[ -z "$("$REPO_DIR/bin/find-collections.sh" example)" ]]
printf 'GLOBUS_MAPPED_DATA_ROOT=/home/FCAM/kcobb/\n' >> "$TEMP_DIR/config/config.env"
MOCK_EXPECT_PATH=/home/FCAM/kcobb/example "$REPO_DIR/bin/create-collection.sh" example 'Example project'
"$REPO_DIR/bin/delete-collection.sh" mock-id
printf 'GLOBUS_MAPPED_DATA_ROOT=relative\n' >> "$TEMP_DIR/config/config.env"
if "$REPO_DIR/bin/create-collection.sh" example 'Example project'; then
  echo 'FAIL: relative mapped data root was accepted' >&2
  exit 1
fi
printf 'GLOBUS_MAPPED_DATA_ROOT=/\n' >> "$TEMP_DIR/config/config.env"
printf 'GLOBUS_IDENTITY_ID=linked-identity\n' >> "$TEMP_DIR/config/config.env"
MOCK_EXPECT_PATH=/example MOCK_EXPECT_IDENTITY=linked-identity "$REPO_DIR/bin/create-collection.sh" example 'Example project'
"$REPO_DIR/bin/delete-collection.sh" mock-id
printf 'GLOBUS_IDENTITY_ID=\n' >> "$TEMP_DIR/config/config.env"
[[ "$(MOCK_FULL_LIST=1 "$REPO_DIR/bin/find-collections.sh" example)" == later-id ]]
if MOCK_REPEAT_MARKER=1 "$REPO_DIR/bin/find-collections.sh" example; then
  echo 'FAIL: repeated marker was accepted' >&2
  exit 1
fi
chmod 644 "$TEMP_DIR/config/config.env"
if "$REPO_DIR/bin/find-collections.sh" example; then
  echo 'FAIL: insecure config was accepted' >&2
  exit 1
fi
chmod 600 "$TEMP_DIR/config/config.env"
if "$REPO_DIR/tests/smoke.sh"; then
  echo 'FAIL: smoke test ran without confirmation' >&2
  exit 1
fi
make -C "$REPO_DIR" test
[[ ! -e "$MOCK_STATE" ]]
printf 'GLOBUS_CLI_CLIENT_ID=legacy\n' >> "$TEMP_DIR/config/config.env"
if "$REPO_DIR/bin/find-collections.sh" example; then
  echo 'FAIL: legacy client credentials were accepted' >&2
  exit 1
fi
printf 'GLOBUS_CLI_CLIENT_ID=\n' >> "$TEMP_DIR/config/config.env"
printf 'GLOBUS_CLIENT_ID=test-client\n' >> "$TEMP_DIR/config/config.env"
if "$REPO_DIR/bin/find-collections.sh" example; then
  echo 'FAIL: incomplete client credentials were accepted' >&2
  exit 1
fi
printf 'GLOBUS_CLIENT_SECRET=test-secret\n' >> "$TEMP_DIR/config/config.env"
export MOCK_AUTH_MODE=client
"$REPO_DIR/bin/find-collections.sh" example
echo 'Local tests passed'