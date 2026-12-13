#!/usr/bin/env bash
# Repository-owned test harness for the extracted behavior contract.

PASS=0
FAIL=0

# Every suite installs its own fixture HOME. Ignore caller XDG roots unless a
# test explicitly sets one, so no provider path can escape that fixture.
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
# Descendant shells must keep the caller's startup files from replacing the
# private PATH and XDG roots. Cases can still supply a startup file explicitly.
unset BASH_ENV ENV

_pass() {
  PASS=$((PASS + 1))
  printf '  PASS: %s\n' "$1"
}

_fail() {
  FAIL=$((FAIL + 1))
  printf '  FAIL: %s\n' "$1" >&2
}

_assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    _pass "$desc"
  else
    _fail "$desc (expected '$expected', got '$actual')"
  fi
}

_assert_contains() {
  local desc="$1" expected="$2" actual="$3"
  if [[ "$actual" == *"$expected"* ]]; then
    _pass "$desc"
  else
    _fail "$desc (expected to contain '$expected', got '$actual')"
  fi
}

_assert_not_contains() {
  local desc="$1" unexpected="$2" actual="$3"
  if [[ "$actual" != *"$unexpected"* ]]; then
    _pass "$desc"
  else
    _fail "$desc (should not contain '$unexpected')"
  fi
}

_assert_exit() {
  local desc="$1" expected="$2" actual="$3"
  if [[ "$expected" -eq "$actual" ]]; then
    _pass "$desc"
  else
    _fail "$desc (expected exit $expected, got $actual)"
  fi
}

_assert_file_exists() {
  local desc="$1" path="$2"
  if [[ -f "$path" ]]; then
    _pass "$desc"
  else
    _fail "$desc (file not found: $path)"
  fi
}

_assert_file_missing() {
  local desc="$1" path="$2"
  if [[ ! -f "$path" ]]; then
    _pass "$desc"
  else
    _fail "$desc (file should not exist: $path)"
  fi
}

_assert_path_missing() {
  local desc="$1" path="$2"
  if [[ ! -e "$path" && ! -L "$path" ]]; then
    _pass "$desc"
  else
    _fail "$desc (path should not exist: $path)"
  fi
}

_assert_file_content() {
  local desc="$1" expected="$2" path="$3" actual
  if [[ ! -f "$path" ]]; then
    _fail "$desc (file not found: $path)"
    return
  fi
  actual=$(cat "$path")
  _assert_eq "$desc" "$expected" "$actual"
}

# All suite directories are descendants of one validated root. Keeping the
# deletion target narrow matters because several migration fixtures manipulate
# symlinks and intentionally exercise failure paths.
_GSTACK_REGISTER_TEST_ROOT=$(mktemp -d \
  "${TMPDIR:-/tmp}/gstack-register-test.XXXXXXXX") || {
    printf 'gstack-register test: could not create temporary root\n' >&2
    exit 1
  }
case "$_GSTACK_REGISTER_TEST_ROOT" in
  "${TMPDIR:-/tmp}"/gstack-register-test.*) ;;
  *)
    printf 'gstack-register test: unsafe temporary root: %s\n' \
      "$_GSTACK_REGISTER_TEST_ROOT" >&2
    exit 1
    ;;
esac
[[ -d "$_GSTACK_REGISTER_TEST_ROOT" ]] || {
  printf 'gstack-register test: temporary root is missing: %s\n' \
    "$_GSTACK_REGISTER_TEST_ROOT" >&2
  exit 1
}

_gstack_register_test_cleanup() {
  local status=$?
  trap - EXIT
  rm -rf -- "$_GSTACK_REGISTER_TEST_ROOT"
  exit "$status"
}
trap _gstack_register_test_cleanup EXIT

case "$_GSTACK_REGISTER_TEST_ROOT" in
  *:*)
    printf '%s\n' 'gstack-register test: TMPDIR must not contain a colon (:) for mock PATH entries' >&2
    exit 2
    ;;
esac

# Fixture Git commands inherit configuration ahead of their working dir and
# local repo config. Clear caller selectors before creating any fixtures.
unset GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_DIR GIT_GRAFT_FILE
unset GIT_INDEX_FILE GIT_NAMESPACE GIT_NO_REPLACE_OBJECTS GIT_OBJECT_DIRECTORY
unset GIT_PREFIX GIT_QUARANTINE_PATH GIT_REPLACE_REF_BASE GIT_SHALLOW_FILE
unset GIT_TEMPLATE_DIR GIT_WORK_TREE GIT_IMPLICIT_WORK_TREE
unset GIT_CONFIG GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS GIT_CONFIG_SYSTEM
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$_GSTACK_REGISTER_TEST_ROOT/gitconfig"

_tmpdir() {
  local path
  path=$(mktemp -d "$_GSTACK_REGISTER_TEST_ROOT/suite.XXXXXXXX") || {
    printf 'gstack-register test: could not create suite directory\n' >&2
    return 1
  }
  case "$path" in
    "$_GSTACK_REGISTER_TEST_ROOT"/*) ;;
    *)
      printf 'gstack-register test: unsafe suite directory: %s\n' "$path" >&2
      return 1
      ;;
  esac
  printf '%s\n' "$path"
}

_mock_bin() {
  _tmpdir
}

# Registration fixtures need real Unix tools and the matrix-selected Bash,
# while every agent on their PATH must come from a fixture.
_fixture_tools() {
  local tool_dir tool tool_path
  tool_dir=$(_tmpdir) || return 1
  ln -s "$BASH" "$tool_dir/bash" || return 1
  for tool in awk basename cat chmod cksum cp cut date dirname grep head ln ls \
    mkdir mktemp mv readlink rm rmdir sed sleep sort stat tail touch tr wc cmp; do
    if ! tool_path=$(type -P "$tool"); then
      # Minimal CI images may omit diffutils. Production falls back to cksum.
      [[ "$tool" == cmp ]] && continue
      printf 'gstack-register test: missing fixture utility: %s\n' "$tool" >&2
      return 1
    fi
    # A relative PATH entry is relative to discovery, even after symlinking.
    [[ "$tool_path" == /* ]] || tool_path="$PWD/$tool_path"
    ln -s "$tool_path" "$tool_dir/$tool" || return 1
  done
  printf '%s\n' "$tool_dir"
}

_test_summary() {
  printf '\n================================\n'
  printf 'Results: %s passed, %s failed\n' "$PASS" "$FAIL"
  printf '================================\n'
  [[ "$FAIL" -eq 0 ]] && exit 0
  exit 1
}
