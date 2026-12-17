#!/usr/bin/env bats

load test_helper

# Clones a repo from a local stand-in for github.
# with_clone owner/repo dir "remote branches" [clone options]
with_clone() {
  local remote="$TEST_DIR/github/$1.git" work="$TEST_DIR/work/$1" dir="$2" branch
  local url="https://github.com/$1.git" branches="$3"
  shift 3

  export GIT_CONFIG_NOSYSTEM=1
  export GIT_CONFIG_GLOBAL="$TEST_DIR/gitconfig"
  mkdir -p "$TEST_DIR"
  git config --global user.name test
  git config --global user.email test@example.com
  git config --global "url.$TEST_DIR/github/.insteadOf" https://github.com/

  create_wrapper "$work/bin/nodenv" "$PWD/node_modules/.bin/nodenv"
  git init -q "$work"
  git -C "$work" add .
  git -C "$work" commit -q -m "initial commit"
  git init -q --bare "$remote"
  for branch in $branches; do
    git -C "$work" push -q "$remote" "HEAD:refs/heads/$branch"
  done
  git clone -q "$@" "$url" "$dir"
}

@test "reports bin in PATH - missing" {
  run nodenv-doctor

  assert_failure
  assert_line "Checking for \`nodenv' in PATH: not found"
  assert_line "  Please refer to https://github.com/nodenv/nodenv#installation"
}

@test "reports bin in PATH - missing, despite ~/.nodenv" {
  with_nodenv_in_home

  run nodenv-doctor

  assert_failure
  assert_line "Checking for \`nodenv' in PATH: not found"
  assert_line "  You seem to have nodenv installed in \`$HOME/.nodenv/bin',"
}

@test "reports bin in PATH - OK" {
  with_nodenv

  run nodenv-doctor

  assert_line "Checking for \`nodenv' in PATH: $PWD/node_modules/.bin/nodenv"
}

@test "reports bin in PATH - multiple" {
  with_nodenv
  with_nodenv_in_home
  with_home_nodenv_in_path

  run nodenv-doctor

  assert_failure
  assert_line "Checking for \`nodenv' in PATH: multiple"
}

@test "reports bin in PATH - OK, with a symlink to the same nodenv" {
  with_nodenv
  with_nodenv_symlink

  run nodenv-doctor

  assert_line "Checking for \`nodenv' in PATH: $TEST_DIR/bin/nodenv"
}

@test "reports shims in PATH - missing" {
  with_nodenv

  run nodenv-doctor

  assert_failure
  assert_line "Checking for nodenv shims in PATH: not found"
}

@test "reports shims in PATH - OK" {
  with_nodenv
  with_nodenv_shims

  run nodenv-doctor

  assert_line "Checking for nodenv shims in PATH: OK"
}

@test "reports nodenv-install - missing" {
  with_nodenv

  run nodenv-doctor

  assert_failure
  assert_line "Checking \`nodenv install' support: not found"
}

@test "reports nodenv-install - OK" {
  with_nodenv
  with_nodenv_plugin nodenv-install

  run nodenv-doctor

  assert_line -p "Checking \`nodenv install' support: $NODENV_ROOT/plugins/nodenv-install/bin/nodenv-install"
}

@test "reports nodenv-install - multiple" {
  with_nodenv
  with_nodenv_plugin nodenv-install
  with_nodenv_plugin other-plugin nodenv-install

  run nodenv-doctor

  assert_failure
  assert_line "Checking \`nodenv install' support: multiple"
}

@test "reports definition paths - in search order" {
  with_nodenv
  with_nodenv_plugin nodenv-install
  with_definitions "$NODENV_ROOT/plugins/nodenv-install/share/node-build" 1.0.0 2.0.0
  with_definitions "$NODENV_ROOT/plugins/node-build-foo/share/node-build" foo-1.0.0
  with_definitions "$TEST_DIR/custom" custom-1.0.0
  export NODE_BUILD_DEFINITIONS="$TEST_DIR/custom"

  run nodenv-doctor

  assert_line "Checking node-build definition paths: OK"
  assert_output --partial "
  $TEST_DIR/custom (1 definitions)
  $NODENV_ROOT/plugins/node-build-foo/share/node-build (1 definitions)
  $NODENV_ROOT/plugins/nodenv-install/share/node-build (2 definitions)
Counting"
}

@test "reports definition paths - NODE_BUILD_ROOT replaces node-build's own" {
  with_nodenv
  with_nodenv_plugin nodenv-install
  with_definitions "$TEST_DIR/root/share/node-build" 1.0.0
  export NODE_BUILD_ROOT="$TEST_DIR/root"

  run nodenv-doctor

  assert_line "Checking node-build definition paths: OK"
  assert_line "  $TEST_DIR/root/share/node-build (1 definitions)"
  refute_line --partial "$NODENV_ROOT/plugins/nodenv-install/share/node-build"
}

@test "reports definition paths - missing" {
  with_nodenv
  with_nodenv_shims
  with_nodenv_plugin nodenv-install
  with_definitions "$NODENV_ROOT/plugins/nodenv-install/share/node-build"
  with_nodes 10.2.3
  export NODE_BUILD_DEFINITIONS="$TEST_DIR/gone"

  run nodenv-doctor

  assert_failure
  assert_line "Checking node-build definition paths: warning"
  assert_line "  $TEST_DIR/gone (not found)"
  assert_line "  $NODENV_ROOT/plugins/nodenv-install/share/node-build (0 definitions)"
}

@test "reports definition paths - Homebrew definitions not searched" {
  with_nodenv
  with_nodenv_shims
  with_homebrew_node_build node-build-foo
  with_nodes 10.2.3

  run nodenv-doctor

  assert_failure
  assert_line "Checking node-build definition paths: warning"
  assert_line "  $TEST_DIR/homebrew/Cellar/node-build/1.0/share/node-build (1 definitions)"
  assert_line "    $TEST_DIR/homebrew/opt/node-build-foo/share/node-build"
  # shellcheck disable=SC2016 # literal $ on purpose
  assert_line "  export NODE_BUILD_DEFINITIONS=\"$TEST_DIR/homebrew/opt/node-build-foo/share/node-build"'${NODE_BUILD_DEFINITIONS:+:$NODE_BUILD_DEFINITIONS}"'
  refute_line --partial "opt/node-build/share"
}

@test "reports definition paths - Homebrew definitions included, and the suggestion fixes it" {
  with_nodenv
  with_nodenv_shims
  with_homebrew_node_build node-build-foo node-build-bar
  with_nodes 10.2.3

  run nodenv-doctor
  assert_failure

  eval "$(grep '^  export NODE_BUILD_DEFINITIONS=' <<<"$output")"

  run nodenv-doctor
  assert_success
  assert_line "Checking node-build definition paths: OK"
  assert_line "  $TEST_DIR/homebrew/Cellar/node-build-bar/1.0/share/node-build (1 definitions)"
  assert_line "  $TEST_DIR/homebrew/Cellar/node-build-foo/1.0/share/node-build (1 definitions)"
}

@test "reports definition paths - skipped without a single nodenv-install" {
  with_nodenv

  run nodenv-doctor

  refute_line --partial "definition paths"
}

@test "reports nodes - zero" {
  with_nodenv

  run nodenv-doctor

  assert_line "Counting installed Node versions: none"
}

@test "reports nodes - some" {
  with_nodenv
  with_nodes 10.2.3 12.5.6

  run nodenv-doctor

  assert_line "Counting installed Node versions: 2 versions"
}

@test "reports plugins - OK" {
  with_nodenv

  run nodenv-doctor

  assert_line "Auditing installed plugins: OK"
}

@test "reports clean setup" {
  with_nodenv
  with_nodenv_shims
  with_nodenv_plugin nodenv-install
  with_definitions "$NODENV_ROOT/plugins/nodenv-install/share/node-build" 1.0.0
  with_nodes 10.2.3

  run nodenv-doctor

  assert_success
  assert_output - -e <<-OUT
Checking for \`nodenv' in PATH: $PWD/node_modules/.bin/nodenv
Checking for nodenv shims in PATH: OK
Checking \`nodenv install' support: $NODENV_ROOT/plugins/nodenv-install/bin/nodenv-install \(.*\)
Checking node-build definition paths: OK
  $NODENV_ROOT/plugins/nodenv-install/share/node-build \(1 definitions\)
Counting installed Node versions: 1 versions
Auditing installed plugins: OK
Checking for git clones that use \`master': OK
OUT
}

@test "reports clones using master - OK, on main" {
  with_nodenv
  with_clone nodenv/nodenv-foo "$NODENV_ROOT/plugins/nodenv-foo" "main master" -b main

  run nodenv-doctor

  assert_line "Checking for git clones that use \`master': OK"
}

@test "reports clones using master - nodenv" {
  with_clone nodenv/nodenv "$HOME/.nodenv" "main master" -b master --single-branch
  with_home_nodenv_in_path

  run nodenv-doctor

  assert_line "Checking for git clones that use \`master': found"
  assert_line "  git -C \"$HOME/.nodenv\" checkout main"
}

@test "reports clones using master - plugin" {
  with_nodenv
  with_clone nodenv/nodenv-foo "$NODENV_ROOT/plugins/nodenv-foo" "main master" -b master --single-branch
  with_clone nodenv/nodenv-bar "$NODENV_ROOT/plugins/nodenv-bar" "main master" -b main

  run nodenv-doctor

  assert_line "Checking for git clones that use \`master': found"
  assert_line "  git -C \"$NODENV_ROOT/plugins/nodenv-foo\" checkout main"
  refute_line --partial nodenv-bar
}

@test "reports clones using master - third-party plugin with main" {
  with_nodenv
  with_clone someone/foo "$NODENV_ROOT/plugins/foo" "main master" -b master

  run nodenv-doctor

  assert_line "Checking for git clones that use \`master': found"
}

@test "reports clones using master - OK, third-party plugin without main" {
  with_nodenv
  with_clone someone/foo "$NODENV_ROOT/plugins/foo" master -b master

  run nodenv-doctor

  assert_line "Checking for git clones that use \`master': OK"
}

@test "reports clones using master - OK, plugin that isn't a clone" {
  with_nodenv
  with_clone nodenv/nodenv "$NODENV_ROOT" "main master" -b master
  with_nodenv_plugin nodenv-foo

  run nodenv-doctor

  assert_line "Checking for git clones that use \`master': OK"
}

@test "using master doesn't fail, and the suggested commands fix it" {
  with_nodenv
  with_nodenv_shims
  with_nodenv_plugin nodenv-install
  with_definitions "$NODENV_ROOT/plugins/nodenv-install/share/node-build"
  with_nodes 10.2.3
  with_clone nodenv/nodenv-foo "$NODENV_ROOT/plugins/nodenv foo" "main master" -b master --single-branch

  run nodenv-doctor
  assert_success
  assert_line "Checking for git clones that use \`master': found"

  eval "$(grep '^  git -C' <<<"$output")"

  run nodenv-doctor
  assert_success
  assert_line "Checking for git clones that use \`master': OK"
}
