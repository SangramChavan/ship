#!/usr/bin/env bash
# Tests for GitHub's limits, with a fake gh. Run through tests/all.sh.
S=$1; T=$S/t2; rm -rf $T; mkdir -p $T/bin $T/github.com $T/home; export HOME=$T/home; ship=$S/ship.new; export SHIP_POLL_SECONDS=0 T
export GIT_CONFIG_GLOBAL=$T/gitconfig; for k in "user.name t" "user.email t@example.invalid" "init.defaultBranch main"; do git config --file $T/gitconfig $k; done
cat > $T/bin/gh <<'G'
#!/bin/bash
echo "$*" >> $T/gh.log; m=$(cat $T/mode); [ "$1 $2" = "auth token" ] && exit 0; [ $m != authlimit ] || { echo "API rate limit exceeded"; exit 1; }
case "$1 $2" in
 "auth status") [ $m != authlimit ] || { echo "API rate limit exceeded"; exit 1; } ;;
 "run list") echo "5 completed" ;;
 "run view") [ $m = billing ] && echo "The job was not started because recent account payments have failed or your spending limit needs to be increased" || echo "X tests failed" ;;
 "pr list") [ $m != ratelimit ] || { echo "API rate limit exceeded"; exit 1; }; [ $m != broken ] || { echo "HTTP 500"; exit 1; } ;;
 "repo view") echo ADMIN ;;
 "pr view"|"api "*) case "$2" in *annotations*) echo "The job was not started because recent account payments have failed";; *) [ "$1" = api ] || git rev-parse HEAD; [ $m = billing ] && echo "FAILURE|https://github.com/x/y/actions/runs/5/job/9|a" || echo "SUCCESS|https://github.com/x/y/actions/runs/5/job/9|a";; esac ;;
 "pr create") [ $m != ratelimit ] || { echo "API rate limit exceeded"; exit 1; }; [ $m != broken ] || { echo "HTTP 500"; exit 1; }; echo "https://github.com/x/y/pull/1" ;;
 "pr merge") git push -q origin HEAD:main ;;
esac
G
chmod +x $T/bin/gh; export PATH=$T/bin:$PATH; bad=0; ok() { if eval "$2"; then echo "ok   $1"; else echo "BAD  $1"; bad=1; tail -15 $T/log; fi; }
new() { : > $T/gh.log; rm -f $T/dep $T/chk $T/ci; echo $2 > $T/mode; git init -q --bare $T/github.com/$1.git; git clone -q $T/github.com/$1.git $T/$1 2>/dev/null; cd $T/$1; mkdir -p .github/workflows; echo a > f; printf 'on: pull_request\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - run: echo ran >> %s/ci; ! grep -q bad f\n' $T > .github/workflows/ci.yml; git add -A; git commit -qm init; git push -q origin main; git remote set-head origin main; git config ship.localDeploy "test \$(git rev-parse HEAD) = \$(git rev-parse origin/main) && echo d >> $T/dep"; }
main() { git -C $T/github.com/$1.git log -1 --no-merges --format=%s main; }
new bill billing; git config ship.localCheck "echo c >> $T/chk"; echo b > f; $ship -y one > $T/log 2>&1; ok "billing limit: checks, merges by PR, deploys here" '[ "$(main bill)" = one ] && [ -e $T/ci ] && [ -e $T/chk ] && [ -e $T/dep ] && grep -q "pr create" $T/gh.log'
new bill2 billing; echo b > f; $ship -y one > $T/log 2>&1; ok "billing limit without localCheck: checks count as tested" '[ -e $T/dep ]'
rm $T/dep; $ship -y > $T/log 2>&1; ok "rerun with nothing new deploys again" '[ -e $T/dep ]'
new normal fine; echo b > f; $ship -y one > $T/log 2>&1; ok "no limit: merged, GitHub deploys, not this computer" '[ "$(main normal)" = one ] && [ ! -e $T/dep ] && [ -e $T/ci ]'
new rate ratelimit; echo b > f; $ship -y one > $T/log 2>&1; ok "rate limit: direct to main, deploys here" '[ "$(main rate)" = one ] && [ -e $T/dep ] && ! grep -q "pr merge" $T/gh.log'
new auth authlimit; echo b > f; $ship -y one > $T/log 2>&1; ok "rate limit at login: same" '[ "$(main auth)" = one ] && [ -e $T/dep ]'
new err broken; echo b > f; $ship -y one > $T/log 2>&1; ok "other GitHub error stops" '[ "$(main err)" = init ] && [ ! -e $T/dep ]'
new red billing; echo bad > f; $ship -y one > $T/log 2>&1; ok "failing check: no PR, merge or deploy" '[ "$(main red)" = init ] && [ ! -e $T/dep ] && ! grep -q "pr create" $T/gh.log'
new nod billing; echo b > f; $ship -y --no-deploy one > $T/log 2>&1; ok "--no-deploy never deploys" '[ "$(main nod)" = one ] && [ ! -e $T/dep ]'
[ $bad = 0 ] && echo ALL OK || echo SOME BAD
