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

@test "reports nodes - zero" {
  with_nodenv

  run nodenv-doctor

  assert_line "Counting installed Node versions: none"
}

@test "reports nodes - zero, suggests nodenv install" {
  with_nodenv
  with_nodenv_plugin nodenv-install

  run nodenv-doctor

  assert_line "Counting installed Node versions: none"
  assert_line -p "You can install Node versions like so: nodenv install"
}

@test "reports nodes - zero, without nodenv install doesn't suggest it" {
  with_nodenv

  run nodenv-doctor

  assert_line "Counting installed Node versions: none"
  refute_line -p "You can install Node versions like so"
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

# Creates an empty hook
with_hook() {
  mkdir -p "${1%/*}"
  touch "$1"
}

@test "reports plugins - OK, with the same hook name for different commands" {
  with_nodenv
  with_hook "$TEST_DIR/hooks/exec/foo.bash"
  with_hook "$TEST_DIR/hooks/which/foo.bash"

  NODENV_HOOK_PATH="$TEST_DIR/hooks" run nodenv-doctor

  assert_line "Auditing installed plugins: OK"
}

@test "reports plugins - OK, run as nodenv doctor" {
  with_nodenv
  with_hook "$NODENV_ROOT/plugins/nodenv-foo/etc/nodenv.d/exec/foo.bash"

  run nodenv doctor

  assert_line "Auditing installed plugins: OK"
}

@test "reports plugins - duplicate hooks" {
  with_nodenv
  with_hook "$NODENV_ROOT/plugins/nodenv-foo/etc/nodenv.d/exec/foo.bash"
  with_hook "$TEST_DIR/brew/etc/nodenv.d/exec/foo.bash"
  with_hook "$TEST_DIR/brew/etc/nodenv.d/exec/bar.bash"

  NODENV_HOOK_PATH="$TEST_DIR/brew/etc/nodenv.d" run nodenv-doctor

  assert_failure
  assert_line "Auditing installed plugins: warning"
  assert_line "  The exec hook \`foo.bash' was found more than once, so it runs more than once."
  assert_line "    $TEST_DIR/brew/etc/nodenv.d/exec/foo.bash"
  assert_line "    $NODENV_ROOT/plugins/nodenv-foo/etc/nodenv.d/exec/foo.bash"
  refute_line --partial "bar.bash"
}

@test "reports plugins - duplicate hooks for node-build" {
  with_nodenv
  with_hook "$TEST_DIR/a/install/foo.bash"
  with_hook "$TEST_DIR/b/install/foo.bash"

  NODENV_HOOK_PATH="$TEST_DIR/a:$TEST_DIR/b" run nodenv-doctor

  assert_failure
  assert_line "  The install hook \`foo.bash' was found more than once, so it runs more than once."
}

@test "reports plugins - duplicate doctor hooks" {
  with_nodenv
  with_hook "$TEST_DIR/a/doctor/foo.bash"
  with_hook "$TEST_DIR/b/doctor/foo.bash"

  NODENV_HOOK_PATH="$TEST_DIR/a:$TEST_DIR/b" run nodenv-doctor

  assert_failure
  assert_line "  The doctor hook \`foo.bash' was found more than once, so it runs more than once."
}

@test "reports clean setup" {
  with_nodenv
  with_nodenv_shims
  with_nodenv_plugin nodenv-install
  with_nodes 10.2.3

  run nodenv-doctor

  assert_success
  assert_output - -e <<-OUT
Checking for \`nodenv' in PATH: $PWD/node_modules/.bin/nodenv
Checking for nodenv shims in PATH: OK
Checking \`nodenv install' support: $NODENV_ROOT/plugins/nodenv-install/bin/nodenv-install \(.*\)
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
  assert_line "  git -C \"$HOME/.nodenv\" checkout --track origin/main"
}

@test "reports clones using master - plugin" {
  with_nodenv
  with_clone nodenv/nodenv-foo "$NODENV_ROOT/plugins/nodenv-foo" "main master" -b master --single-branch
  with_clone nodenv/nodenv-bar "$NODENV_ROOT/plugins/nodenv-bar" "main master" -b main

  run nodenv-doctor

  assert_line "Checking for git clones that use \`master': found"
  assert_line "  git -C \"$NODENV_ROOT/plugins/nodenv-foo\" checkout --track origin/main"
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

@test "suggested commands fix master when a local main already exists" {
  with_nodenv
  with_clone nodenv/nodenv-foo "$NODENV_ROOT/plugins/nodenv-foo" "main master" -b main
  git -C "$NODENV_ROOT/plugins/nodenv-foo" checkout -q master

  run nodenv-doctor
  assert_line "  git -C \"$NODENV_ROOT/plugins/nodenv-foo\" checkout main"

  eval "$(grep '^  git -C' <<<"$output")"

  run nodenv-doctor
  assert_line "Checking for git clones that use \`master': OK"
}

# Creates a doctor hook with the given body
with_doctor_hook() {
  mkdir -p "${1%/*}"
  printf '%s\n' "$2" >"$1"
}

@test "doctor hooks - skipped when there aren't any" {
  with_nodenv

  run nodenv-doctor

  refute_line --partial "doctor hooks"
}

@test "doctor hooks - OK" {
  with_nodenv
  with_nodenv_shims
  with_nodenv_plugin nodenv-install
  with_nodes 10.2.3
  with_doctor_hook "$TEST_DIR/hooks/doctor/ok.bash" "true"

  NODENV_HOOK_PATH="$TEST_DIR/hooks" run nodenv-doctor

  assert_success
  assert_line "Running plugins' doctor hooks:"
  assert_line "  ok: OK"
}

@test "doctor hooks - show output from a hook that succeeds" {
  with_nodenv
  with_nodenv_shims
  with_nodenv_plugin nodenv-install
  with_nodes 10.2.3
  with_doctor_hook "$TEST_DIR/hooks/doctor/info.bash" "echo 'using 2 vars files'"

  NODENV_HOOK_PATH="$TEST_DIR/hooks" run nodenv-doctor

  assert_success
  assert_line "  info: OK"
  assert_line "    using 2 vars files"
}

@test "doctor hooks - report a plugin's problems" {
  with_nodenv
  with_nodenv_shims
  with_nodenv_plugin nodenv-install
  with_nodes 10.2.3
  local plugin="$NODENV_ROOT/plugins/nodenv-foo"
  mkdir -p "$plugin/bin"
  printf '#!/bin/sh\necho "foo is misconfigured"\nexit 1\n' >"$plugin/bin/nodenv-foo"
  chmod +x "$plugin/bin/nodenv-foo"
  with_doctor_hook "$plugin/etc/nodenv.d/doctor/foo.bash" "nodenv-foo --check"

  run nodenv-doctor

  # a failing hook isn't a doctor warning
  assert_success
  assert_line "  foo: failed (exit status 1)"
  assert_line "    foo is misconfigured"
}

@test "doctor hooks - report a failure without output" {
  with_nodenv
  with_doctor_hook "$TEST_DIR/hooks/doctor/silent.bash" "exit 3"

  NODENV_HOOK_PATH="$TEST_DIR/hooks" run nodenv-doctor

  assert_line "  silent: failed (exit status 3)"
  # the hook's exit doesn't end doctor
  assert_line "Checking for git clones that use \`master': OK"
}

@test "doctor hooks - run once when run as nodenv doctor" {
  with_nodenv
  with_doctor_hook "$NODENV_ROOT/plugins/nodenv-foo/etc/nodenv.d/doctor/foo.bash" "echo ran"

  run nodenv doctor

  assert_equal "$(grep -c '^  foo: ' <<<"$output")" 1
}

@test "doctor hooks - run with nodenv's commands and NODENV_ROOT" {
  with_nodenv
  # shellcheck disable=SC2016 # expands in the hook
  with_doctor_hook "$TEST_DIR/hooks/doctor/env.bash" '[ "$(nodenv-root)" = "$NODENV_ROOT" ] || { echo "wrong env"; false; }'

  NODENV_HOOK_PATH="$TEST_DIR/hooks" run nodenv-doctor

  assert_line "  env: OK"
}
