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
  unset NODE_BUILD_DEFINITIONS NODE_BUILD_ROOT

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

# Creates a definitions directory with the given definition files
with_definitions() {
  local dir=$1
  shift
  mkdir -p "$dir"
  for def in "$@"; do
    touch "$dir/$def"
  done
}

# Installs a fake node-build through a stand-in for Homebrew, with each extra
# argument installed as another formula that provides definitions
with_homebrew_node_build() {
  local brew="$TEST_DIR/homebrew" formula
  for formula in node-build "$@"; do
    with_definitions "$brew/Cellar/$formula/1.0/share/node-build" "$formula-1.0.0"
    mkdir -p "$brew/opt"
    ln -s "../Cellar/$formula/1.0" "$brew/opt/$formula"
  done
  create_wrapper "$brew/Cellar/node-build/1.0/bin/nodenv-install" "$(command -v grep)"
  mkdir -p "$brew/bin"
  ln -s ../Cellar/node-build/1.0/bin/nodenv-install "$brew/bin/nodenv-install"
  PATH="$brew/bin:$PATH"
}
