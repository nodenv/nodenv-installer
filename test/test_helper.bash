load ../node_modules/bats-support/load
load ../node_modules/bats-assert/load

# guard against executing this block twice due to bats internals
if [ -z "$TEST_DIR" ]; then
  TEST_DIR="${BATS_TMPDIR}/nodenv"
  TEST_DIR="$(mktemp -d "${TEST_DIR}.XXX" 2>/dev/null || echo "$TEST_DIR")"
  # nodenv-doctor prints resolved paths, and macOS's temp dir is a symlink
  TEST_DIR="$(cd "$TEST_DIR" && pwd -P)"
  export TEST_DIR

  for nodenv_var in $(env 2>/dev/null | grep '^NODENV_' | cut -d= -f1); do
    unset "$nodenv_var"
  done
  unset nodenv_var

  export HOME="${TEST_DIR}/home"
  export NODENV_ROOT="${TEST_DIR}/root"
  PATH=/usr/bin:/bin:/usr/sbin:/sbin
  PATH="${BATS_TEST_DIRNAME}/../bin:$PATH"
  export PATH
fi

teardown() {
  rm -rf "${TEST_DIR:?}"
}

# Creates a command that runs another one. Unlike a symlink, nodenv-doctor
# counts it as a separate installation.
create_wrapper() {
  mkdir -p "${1%/*}"
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$2" >"$1"
  chmod +x "$1"
}

with_nodenv_in_home() {
  create_wrapper "$HOME/.nodenv/bin/nodenv" "$PWD/node_modules/.bin/nodenv"
}

with_home_nodenv_in_path() {
  PATH="$HOME/.nodenv/bin:$PATH"
}

with_nodenv_symlink() {
  mkdir -p "$TEST_DIR/bin"
  ln -s "$PWD/node_modules/.bin/nodenv" "$TEST_DIR/bin/nodenv"
  PATH="$TEST_DIR/bin:$PATH"
}

with_nodenv() {
  PATH="$PWD/node_modules/.bin:$PATH"
}

with_nodenv_shims() {
  local shims_path="$NODENV_ROOT/shims"
  mkdir -p "$shims_path"
  PATH="$shims_path:$PATH"
}

with_nodenv_plugin() {
  local name=$1
  local bin=${2:-$1}
  # using grep b/c it supports '--version'
  create_wrapper "$NODENV_ROOT/plugins/$name/bin/$bin" "$(command -v grep)"
}

with_nodes() {
  local path="$NODENV_ROOT/versions"
  for node in "$@"; do
    mkdir -p "$path/$node/bin"
  done
}
