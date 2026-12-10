#!/usr/bin/env bats

load test_helper

REMOTES="${TEST_DIR}/remotes"
BREW_PREFIX="${TEST_DIR}/homebrew"

setup() {
  # let the installer choose the default root, ~/.nodenv
  unset NODENV_ROOT
  mkdir -p "$HOME"
  # used if the installer can't detect the shell from its parent process
  export SHELL=/bin/bash

  # fetch from local repos instead of github, ignoring the user's git config
  export GIT_CONFIG_NOSYSTEM=1
  export GIT_CONFIG_GLOBAL="${TEST_DIR}/gitconfig"
  git config --global user.name test
  git config --global user.email test@example.com
  git config --global init.defaultBranch main
  git config --global "url.${REMOTES}/.insteadOf" https://github.com/nodenv/

  create_remote nodenv nodenv
  create_remote node-build nodenv-install
}

# Writes a fake nodenv that only supports `root` and `init <shell>`
create_nodenv() {
  mkdir -p "${1%/*}"
  cat >"$1" <<'SH'
#!/bin/sh
case "$1" in
root) echo "${NODENV_ROOT:-$HOME/.nodenv}" ;;
init) echo "configured $2" ;;
esac
SH
  chmod +x "$1"
}

# create_remote repo command
create_remote() {
  local work="${TEST_DIR}/work/$1"
  create_nodenv "$work/bin/$2"
  git init -q "$work"
  git init -q --bare "${REMOTES}/$1.git"
  git -C "$work" remote add origin "${REMOTES}/$1.git"
  publish "$1"
}

publish() {
  local work="${TEST_DIR}/work/$1"
  git -C "$work" add .
  git -C "$work" commit -q -m "update"
  git -C "$work" push -q origin HEAD:main
}

publish_update() {
  touch "${TEST_DIR}/work/$1/new-file"
  publish "$1"
}

# Writes a fake brew that logs its arguments and can "install" nodenv
create_brew() {
  mkdir -p "$BREW_PREFIX/bin"
  create_nodenv "$BREW_PREFIX/nodenv"
  cat >"$BREW_PREFIX/bin/brew" <<SH
#!/bin/sh
echo "brew \$*" >>"$BREW_PREFIX/log"
case "\$*" in
--prefix) echo "$BREW_PREFIX" ;;
"list nodenv") echo "$BREW_PREFIX/Cellar/nodenv/1.0.0/bin/nodenv" ;;
"install nodenv") cp "$BREW_PREFIX/nodenv" "$BREW_PREFIX/bin/nodenv" ;;
esac
SH
  chmod +x "$BREW_PREFIX/bin/brew"
  PATH="$BREW_PREFIX/bin:$PATH"
}

assert_brewed() {
  run grep -Fx "brew $*" "$BREW_PREFIX/log"
  assert_success
}

refute_brewed() {
  run grep -Fx "brew $*" "$BREW_PREFIX/log"
  assert_failure
}

@test "installs nodenv and node-build with git" {
  run nodenv-installer

  assert_success
  assert_line "Installing nodenv with git..."
  assert_line "Installing node-build with git..."
  assert_line "configured bash"
  assert_line "All done! After reloading your terminal window, nodenv should be good to go."
  assert [ -x "$HOME/.nodenv/bin/nodenv" ]
  assert [ -x "$HOME/.nodenv/plugins/node-build/bin/nodenv-install" ]
  assert [ -d "$HOME/.nodenv/cache" ]
  assert_equal "$(git -C "$HOME/.nodenv" rev-parse --abbrev-ref '@{upstream}')" origin/main
}

@test "updates existing git installations" {
  git clone -q https://github.com/nodenv/nodenv.git "$HOME/.nodenv"
  git clone -q https://github.com/nodenv/node-build.git "$HOME/.nodenv/plugins/node-build"
  publish_update nodenv
  publish_update node-build

  run nodenv-installer

  assert_success
  assert_line "nodenv already seems installed in \`$HOME/.nodenv/bin/nodenv'."
  assert_line "\`nodenv install' command already available in \`$HOME/.nodenv/plugins/node-build/bin/nodenv-install'."
  assert [ -e "$HOME/.nodenv/new-file" ]
  assert [ -e "$HOME/.nodenv/plugins/node-build/new-file" ]
}

@test "updates existing git installations that are on master" {
  local repo
  for repo in nodenv node-build; do
    git -C "${REMOTES}/$repo.git" branch master main
  done
  # only fetches master, like older versions of the installer
  git clone -q -b master --single-branch https://github.com/nodenv/nodenv.git "$HOME/.nodenv"
  git clone -q -b master --single-branch https://github.com/nodenv/node-build.git "$HOME/.nodenv/plugins/node-build"
  publish_update nodenv
  publish_update node-build

  run nodenv-installer

  assert_success
  assert [ -e "$HOME/.nodenv/new-file" ]
  assert [ -e "$HOME/.nodenv/plugins/node-build/new-file" ]
}

@test "adds node-build to an existing nodenv" {
  git clone -q https://github.com/nodenv/nodenv.git "$HOME/.nodenv"

  run nodenv-installer

  assert_success
  assert_line "nodenv already seems installed in \`$HOME/.nodenv/bin/nodenv'."
  assert_line "Installing node-build with git..."
  assert [ -x "$HOME/.nodenv/plugins/node-build/bin/nodenv-install" ]
}

@test "installs nodenv and node-build with homebrew" {
  create_brew

  run nodenv-installer

  assert_success
  assert_line "Installing nodenv with Homebrew..."
  assert_line "Installing node-build with Homebrew..."
  assert_line "configured bash"
  assert [ ! -e "$HOME/.nodenv/bin" ]
  assert_brewed install nodenv
  assert_brewed install node-build
}

@test "upgrades existing homebrew installations" {
  create_brew
  create_nodenv "$BREW_PREFIX/bin/nodenv"
  create_nodenv "$BREW_PREFIX/bin/nodenv-install"

  run nodenv-installer

  assert_success
  assert_line "nodenv already seems installed in \`$BREW_PREFIX/bin/nodenv'."
  assert_line "\`nodenv install' command already available in \`$BREW_PREFIX/bin/nodenv-install'."
  assert_brewed upgrade nodenv
  assert_brewed upgrade node-build
  refute_brewed install nodenv
}
