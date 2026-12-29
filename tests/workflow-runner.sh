#!/usr/bin/env bash
# Tests for running a project's GitHub workflow steps here. Throwaway projects with
# a local bare origin; nothing leaves this computer. Run through tests/all.sh.
S=$1; T=$S/t; rm -rf $T; mkdir -p $T; export RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}" CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}" HOME=$T/home; mkdir "$HOME"; ship=$S/ship.new
export GIT_CONFIG_GLOBAL=$T/gitconfig; git config --file $T/gitconfig user.name t; git config --file $T/gitconfig user.email t@example.invalid; git config --file $T/gitconfig init.defaultBranch main
# The Rust steps need a "stable" toolchain; without one they are left out.
RUST=$(rustc +stable --version 2>/dev/null | cut -d' ' -f2); R0=$(rustup default 2>/dev/null); bad=0; ok() { if eval "$2"; then echo "ok   $1"; else echo "BAD  $1"; bad=1; fi; }
new() { git init -q --bare $T/$1.git; git clone -q $T/$1.git $T/$1 2>/dev/null; cd $T/$1; mkdir -p .github/workflows sub; echo hi > sub/a; echo a > f; git add -A; git commit -qm init; git push -q origin main; git remote set-head origin main; }
new good
cat > .github/workflows/ci.yml <<Y
on:
  pull_request:
env: {TOP: 7}
defaults: {run: {working-directory: sub}}
jobs:
  a:
    runs-on: ubuntu-latest
    env: {MID: x}
    steps:
      - uses: actions/checkout@v4
      - run: test "\$TOP\$MID\$CI" = 7xtrue && test -f a && echo made > junk
$([ -z "$RUST" ] || printf '%s\n' "      - run: rustup toolchain install $RUST --profile minimal && rustup default $RUST" '      - run: test "$RUSTUP_TOOLCHAIN" = stable')
      - run: touch $T/SECRET; echo \${{ secrets.X }}
      - run: touch $T/SUDO; sudo -n true
      - run: touch $T/GH; gh pr list
      - if: failure()
        run: touch $T/IFFAIL
      - run: |
          (sleep 300; echo) & echo \$! > $T/pid
  b:
    needs: a
    runs-on: ubuntu-latest
    steps:
      - run: test ! -e junk && test -z "\${RUSTUP_TOOLCHAIN:-}"
  w: {runs-on: windows-latest, steps: [{run: touch $T/WIN}]}
  after: {needs: w, runs-on: ubuntu-latest, steps: [{run: touch $T/AFTER}]}
Y
printf 'on:\n  push:\njobs:\n  d:\n    runs-on: ubuntu-latest\n    steps:\n      - run: touch %s/DEPLOYED\n' $T > .github/workflows/deploy.yml
echo b > f; $ship -y "good change" > $T/good.log 2>&1; echo "exit $?"; cat $T/good.log
ok "good change reached main" '[ "$(git -C $T/good.git log -1 --format=%s main)" = "good change" ]'
ok "dangerous steps never ran" '! ls $T/DEPLOYED $T/SECRET $T/SUDO $T/GH $T/IFFAIL $T/WIN $T/AFTER 2>/dev/null | grep -q .'
ok "leftover program stopped" '! kill -0 $(cat $T/pid) 2>/dev/null'
ok "project folder clean" '[ -z "$(git status --porcelain)" ]'
ok "default Rust unchanged" '[ "$(rustup default 2>/dev/null)" = "$R0" ]'
new fail; printf 'on: [push, pull_request]\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - run: "true"\n      - run: echo why it broke; false | cat\n      - run: touch %s/LATER\n' $T > .github/workflows/ci.yml
git config ship.deploy "touch $T/DEP2"; B=$(git -C $T/fail.git rev-parse main); echo b > f; $ship -y "bad change" > $T/fail.log 2>&1; C=$?; tail -7 $T/fail.log
ok "failing check stops ship" '[ $C = 1 ] && [ "$(git -C $T/fail.git rev-parse main)" = $B ] && [ ! -e $T/DEP2 ] && [ ! -e $T/LATER ]'
ok "lock released" '[ ! -e .git/ship.lock ]'
$ship -y --no-checks > $T/nc.log 2>&1; ok "--no-checks ships and deploys" '[ $(git -C $T/fail.git rev-parse main) != $B ] && [ -e $T/DEP2 ]'
new broken; printf 'on: [pull_request\njobs: {' > .github/workflows/ci.yml; echo b > f; $ship -y "x" > $T/br.log 2>&1; C=$?; ok "unreadable workflow stops ship" '[ $C = 1 ] && [ -n "$(git status --porcelain)" ]'
new none; printf '{"scripts":{"test":"touch %s/NPM"}}' $T > package.json; $ship -y "x" > $T/none.log 2>&1; ok "without workflows npm test still runs" '[ -e $T/NPM ] && [ "$(git -C $T/none.git log -1 --format=%s main)" = x ]'
new moved; git clone -q $T/moved.git $T/other; printf 'on: pull_request\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - run: cd %s/other && git commit -q --allow-empty -m theirs && git "push" -q origin main\n' $T > .github/workflows/ci.yml; echo b > f; $ship -y "mine" > $T/moved.log 2>&1; tail -1 $T/moved.log; ok "main moved meanwhile stops ship" '[ "$(git -C $T/moved.git log -1 --format=%s main)" = theirs ]'
new stale; git clone -q $T/stale.git $T/up; printf 'on: pull_request\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - run: "false"\n' > $T/up/ci.yml; (cd $T/up; mkdir -p .github/workflows; mv ci.yml .github/workflows; git add -A; git commit -qm checks; git push -q origin main); rm -rf .github; echo b > f; $ship -y "mine" > $T/stale.log 2>&1; C=$?; ok "checks that arrive with the pull are run" '[ $C = 1 ] && grep -q "A check failed" $T/stale.log'
[ $bad = 0 ] && echo ALL OK || echo SOME BAD
