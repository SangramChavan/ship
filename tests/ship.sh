#!/usr/bin/env bash
# Tests for ship. Everything happens in throwaway repositories with fake gh,
# wrangler, npx and curl: nothing reaches GitHub or Cloudflare.
#   bash tests/ship.sh ship
set -uo pipefail
SHIP="$(cd "$(dirname "${1:-$0}")" && pwd)/$([[ -n "${1:-}" ]] && basename "$1" || echo ship)"
T="$(mktemp -d)" || exit 1; T="$(cd "$T" && pwd -P)"; trap 'rm -rf "$T"' EXIT
mkdir "$T/bin" "$T/home"
cat > "$T/bin/gh" <<'E'
#!/usr/bin/env bash
echo "gh $*" >> "$W/log"
case "$1 $2" in
  "auth token") [[ -z "${SIGNED_OUT:-}" ]] ;;
  "pr create") [[ -z "${RATE_AT_PR:-}" ]] || { echo "API rate limit exceeded"; exit 1; }; [[ ! -f "$W/pr" ]] || { echo "a pull request for branch x already exists:"; echo https://github.com/a/b/pull/1; exit 1; }; touch "$W/pr"; echo https://github.com/a/b/pull/1 ;;
  "pr view") echo "a harmless warning" >&2; if [[ -n "${MOVE:-}" && ! -e "$W/moved" ]]; then touch "$W/moved"; git push -q origin "$(git commit-tree -p origin/main -m other "origin/main^{tree}"):refs/heads/main"; fi
    git rev-parse HEAD; [[ -n "${LATE:-}" && "$(grep -c "pr view" "$W/log")" -le 3 ]] || printf '%b' "${ROWS:-}" ;;
  "pr merge") VIA_GH=1 git push -q origin HEAD:main ;;
  "api "*/commits/*) printf '%b' "${ROWS:-}" ;;
  "api "*) [[ "$2" == *check-runs/9* ]] && echo "The job was not started because recent account payments have failed"; exit 0 ;;
esac
E
cat > "$T/bin/wrangler" <<'E'
#!/usr/bin/env bash
echo "wrangler $*" >> "$W/log"
case "$*" in
  whoami*) [[ -z "${CF_OUT:-}" ]] || echo "You are not authenticated" ;;
  "d1 migrations list"*) echo "${MIG:-No migrations to apply!}" ;;
  *--dry-run*) [[ -z "${NOBUILD:-}" ]] || exit 1 ;;
  "deployments status"*) echo '{ "version_id": "old-1" }' ;;
  deploy*) [[ -z "${FAIL_ON:-}" || "$*" != *"$FAIL_ON"* ]] ;;
  "pages deployment list"*) echo "\"Source\": \"${PAGES_SRC-$(git rev-parse HEAD | cut -c1-7)}\"" ;;
esac
E
printf '#!/bin/sh\nexec wrangler "$@"\n' > "$T/bin/npx"
printf '#!/bin/sh\necho "curl $*" >> "$W/log"\nexit ${CURL:-0}\n' > "$T/bin/curl"
chmod +x "$T"/bin/*
export PATH="$T/bin:$PATH" SHIP_POLL_SECONDS=0 SHIP_CI_START_SECONDS=0 GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1 HOME="$T/home"
git config --file "$T/gitconfig" user.email t@example.test; git config --file "$T/gitconfig" user.name t
git config --file "$T/gitconfig" init.defaultBranch main

bad=0; OUT=""; RC=0
new() { # new <name>: a fresh project with one uncommitted change
  NAME="$1"; W="$T/$n"; export W
  mkdir -p "$W/github.com/a" && git init -q --bare "$W/github.com/a/b.git" && git clone -q "$W/github.com/a/b.git" "$W/p" 2>/dev/null && cd "$W/p" || exit 1
  echo 1 > a; git add a; git commit -qm init; git push -q origin HEAD:main; git remote set-head origin main; echo 2 > a; : > "$W/log"
}
ship() { # never outside the throwaway folder
  [[ "$(pwd -P)" == "$T"/* && "$(cd "$(git remote get-url origin)" && pwd -P)" == "$T"/* ]] || { echo "REFUSED: not a test repo"; exit 1; }
  OUT="$(bash "$SHIP" -y "$@" 2>&1)"; RC=$?
}
t() { if eval "$2"; then :; else bad=$((bad+1)); echo "✘ $NAME: $1"; sed 's/^/      /' <<<"$OUT"; fi; }
ok() { t "should succeed" '[[ $RC == 0 ]]'; }
stopped() { t "should stop" '[[ $RC != 0 ]]'; t "main must not move" '[[ "$(git ls-remote origin refs/heads/main | cut -f1)" == "$(git rev-list --max-parents=0 HEAD)" ]]'; }
says() { t "should say: $1" 'grep -qF -- "'"$1"'" <<<"$OUT"'; }
did() { t "should run: $1" 'grep -qF -- "'"$1"'" "$W/log"'; }
didnt() { t "must not run: $1" '! grep -qF -- "'"$1"'" "$W/log"'; }
merged() { ok; t "main has the change" 'git show origin/main:a | grep -qx 2'; }
commit_all() { echo 1 > a; git add -A; git commit -qm setup; git push -q origin HEAD:main; echo 2 > a; }
worker() { mkdir -p "$1"; echo "{ // w
 \"name\": \"$1\", \"main\": \"x.js\", \"routes\": [{\"pattern\": \"$1.test\"}], }" > "$1/wrangler.jsonc"; git config --add ship.cloudflare "$1/wrangler.jsonc"; }
flow() { mkdir -p .github/workflows; printf 'on: pull_request\njobs:\n  ci:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v4\n      - run: %s\n' "$1" > .github/workflows/ci.yml; }
JOB='https://github.com/a/b/actions/runs/5/job'


# One line, one scenario. Each runs on its own, a few at a time.
n=0; total=0
while IFS= read -r line; do
  [[ "$line" == new* ]] || continue
  # Workflow steps are not run in Git Bash.
  if [[ "${OSTYPE:-}" =~ ^(msys|cygwin) && "$line" =~ flow\ \"(true|false|test) ]]; then continue; fi
  total=$((total+1)); n=$total
  ( eval "$line"; [[ $bad == 0 ]] || touch "$T/failed.$n" ) > "$T/out.$n" 2>&1 < /dev/null &
  if (( total % ${SHIP_TEST_JOBS:-6} == 0 )); then wait; fi
done <<'SCENARIOS'
new "plain change"; ship msg; merged; says "nothing tested this change"; t "back on main, no leftovers" '[[ "$(git branch --format="%(refname:short)")" == main ]]'
new "dry run"; OUT="$(bash "$SHIP" -n msg 2>&1)"; RC=$?; ok; stopped_main="$(git rev-parse origin/main)"; t "nothing committed" '[[ "$(git rev-parse HEAD)" == "$stopped_main" ]]'
new "npm placeholder is no test"; echo '{"scripts":{"test":"echo \"Error: no test specified\" && exit 1"}}' > package.json; ship msg; merged
new "failing test, then rerun"; git config ship.check false; ship msg; stopped; git config ship.check true; ship; merged; t "back on main" '[[ "$(git branch --show-current)" == main ]]'
new "test runs before an own deploy command"; git config ship.check false; git config ship.deploy 'echo x > deployed'; ship msg; stopped; t "not deployed" '[[ ! -e deployed ]]'
new "python tests are found"; mkdir tests; touch pyproject.toml; OUT="$(bash "$SHIP" -n msg 2>&1)"; RC=$?; ok; says "-m pytest"
new "gh signed out"; SIGNED_OUT=1 ship msg; stopped; says "not signed in"
new "no push permission"; git remote set-url --push origin "$W/nowhere"; ship msg; stopped; says "cannot push"
new "one gh command for a normal run"; git config ship.check true; ship msg; merged; t "gh calls" '[[ "$(grep -c "^gh " "$W/log")" == 2 ]]'; did "gh auth token"; did "pr create"
new "rate limit at the PR"; git config ship.check true; RATE_AT_PR=1 ship msg; merged; didnt "pr merge"
new "rate limit, only GitHub could check"; flow "sudo true"; RATE_AT_PR=1 ship msg; stopped; says "no tests here"
new "main only accepts pull requests"; printf '#!/bin/sh\nwhile read -r _ _ r; do [ "$r" != refs/heads/%s ] || [ -n "$VIA_GH" ] || exit 1; done\n' main > "$W/github.com/a/b.git/hooks/pre-receive"; chmod +x "$W/github.com/a/b.git/hooks/pre-receive"; ship msg; merged; did "pr merge"
new "open pull request is reused"; git switch -qc feat; touch "$W/pr"; ship msg; merged; says "pull/1"
new "nothing can run here: waits for GitHub"; flow "sudo true"; ROWS="FAILURE|$JOB/1|ci\n" ship msg; stopped; says "checks failed"
new "passed here: does not wait"; flow "true"; ROWS="FAILURE|$JOB/1|ci\n" ship msg; merged; didnt "pr view"
new "nested project"; git init -q in; (cd in && git commit -q --allow-empty -m x); ship msg; stopped; says "Other git projects"
new "secret name .env"; mkdir -p sub; echo x > ".env"; ship msg; stopped; says ".env"
new "secret name .dev.vars.production"; mkdir -p sub; echo x > ".dev.vars.production"; ship msg; stopped; says ".dev.vars.production"
new "secret name my key.pem"; mkdir -p sub; echo x > "my key.pem"; ship msg; stopped; says "my key.pem"
new "secret name Auth.p8"; mkdir -p sub; echo x > "Auth.p8"; ship msg; stopped; says "Auth.p8"
new "secret name service-account.json"; mkdir -p sub; echo x > "service-account.json"; ship msg; stopped; says "service-account.json"
new "secret name up.jks"; mkdir -p sub; echo x > "up.jks"; ship msg; stopped; says "up.jks"
new "secret name sub/key.properties"; mkdir -p sub; echo x > "sub/key.properties"; ship msg; stopped; says "sub/key.properties"
new "secret text"; echo "k = 'AKIA""ABCDEFGHIJKLMNOP'" > conf.js; ship msg; stopped; says "conf.js"
new "secret in an earlier commit"; echo x > .env; git add .env; git commit -qm e; git rm -q .env; git commit -qm gone; ship msg; stopped; says "Earlier commits"
new "secret text in an earlier commit"; echo "AKIA""ABCDEFGHIJKLMNOP" > c.js; git add c.js; git commit -qm e; git rm -q c.js; git commit -qm gone; ship msg; stopped; says "c.js"
new "examples and allowed files pass"; echo x > .env.example; echo x > pub.pem; git config ship.allowSecret pub.pem; ship msg; merged
new "GitHub check passes"; ROWS="SUCCESS|$JOB/1|ci\n" ship --wait msg; merged; says "passed: ci"
new "GitHub check fails"; ROWS="FAILURE|$JOB/1|ci\n" ship --wait msg; stopped; says "checks failed"
new "other service fails"; ROWS="FAILURE|https://dash.cloudflare.com/x|Workers Builds\n" ship --wait msg; stopped
new "billing block, tests here"; git config ship.check true; ROWS="FAILURE|$JOB/9|ci\nSUCCESS|https://x|scan\n" ship --wait msg; merged; says "billing"
new "billing block, no tests here"; flow "sudo true"; ROWS="FAILURE|$JOB/9|ci\n" ship msg; stopped; says "no tests here"
new "billing block plus a real failure"; git config ship.check true; ROWS="FAILURE|$JOB/9|ci\nFAILURE|$JOB/1|lint\n" ship --wait msg; stopped
new "billing block uses the local deploy"; git config ship.localCheck true; git config ship.localDeploy "echo local-deploy"; ROWS="FAILURE|$JOB/9|ci\n" ship msg; merged; says "and deployed"
new "cancelled, replaced by a passing run"; ROWS="CANCELLED|$JOB/1|ci\nSUCCESS|$JOB/2|ci\n" ship --wait msg; merged
new "cancelled"; ROWS="CANCELLED|$JOB/1|ci\n" ship --wait msg; stopped
new "never finishes"; git config ship.checkTimeout 1; ROWS="PENDING|$JOB/1|ci\n" SHIP_POLL_SECONDS=1 ship --wait msg; stopped; says "Still waiting"
new "skip checks"; git config ship.check false; ROWS="FAILURE|$JOB/1|ci\n" ship --no-checks msg; merged; says "checks were skipped"
new "main moves while GitHub checks"; git config ship.deploy 'touch d'; MOVE=1 ship --wait msg; t "should stop" '[[ $RC != 0 && ! -e d ]]'; says "moved while"
new "main moves while checking here"; git config ship.check 'git push -q origin "$(git commit-tree -p origin/main -m other "origin/main^{tree}"):refs/heads/main"'; ship msg; t "should stop" '[[ $RC != 0 ]]'; didnt "pr create"
new "rerun deploys again after a failed local deploy"; git config ship.check true; git config ship.localDeploy false; ROWS="FAILURE|$JOB/9|ci\n" ship msg; t "deploy fails" '[[ $RC != 0 ]]'; git config ship.localDeploy "touch ../d"; ROWS="FAILURE|$JOB/9|ci\n" ship; ok; t "deployed" '[[ -e ../d ]]'
new "found configs are only listed"; mkdir w; echo 'name = "other-site"' > w/wrangler.toml; commit_all; ship msg; merged; says "w/wrangler.toml"; didnt "wrangler deploy"
new "two Workers"; worker one; worker two; git config ship.url https://one.test; ship msg; merged; says "one.test"; says "rollback old-1"; did "curl"; didnt "pr merge --squash"
new "signed out of Cloudflare"; worker one; CF_OUT=1 ship msg; stopped; didnt "pr create"
new "Worker does not build"; worker one; NOBUILD=1 ship msg; stopped; didnt "wrangler deploy -c"
new "site build fails"; worker one; git config ship.build false; ship msg; stopped; didnt "wrangler deploy"
new "second Worker fails"; worker one; worker two; FAIL_ON=two ship msg; stopped; says "Already live: one"; says "rollback old-1"
new "health check fails"; worker one; git config ship.url https://one.test; CURL=22 ship msg; stopped; says "IS live"; says "rollback old-1"
new "database behind"; mkdir w; printf 'name = "w"\n[[env.production.d1_databases]]\nbinding = "DB"\ndatabase_name = "db1"\nmigrations_dir = "m"\n' > w/wrangler.toml; mkdir -p w/m; touch w/m/1.sql; git config ship.cloudflare w/wrangler.toml@production; MIG="1.sql" ship msg; stopped; says "not applied"; did "--env production"; didnt "wrangler deploy"; ship; ok; did "d1 migrations list db1 --remote"; did "wrangler deploy -c"
new "unknown environment"; worker one; git config --unset-all ship.cloudflare; git config ship.cloudflare one/wrangler.jsonc@nope; ship msg; stopped; says "no environment"
new "Pages"; mkdir -p s; printf 'name = "site"\npages_build_output_dir = "."\n' > s/wrangler.toml; git config ship.cloudflare s/wrangler.toml; ship msg; merged; did "pages deploy --cwd"
new "Pages lands as a preview"; mkdir -p s; printf 'name = "site"\npages_build_output_dir = "."\n' > s/wrangler.toml; git config ship.cloudflare s/wrangler.toml; PAGES_SRC=0000000 ship msg; stopped; says "production branch"
new "live lock"; mkdir .git/ship.lock; echo $$ > .git/ship.lock/pid; ship msg; stopped; says "Another ship"
new "dead lock"; mkdir .git/ship.lock; echo 999999 > .git/ship.lock/pid; ship msg; merged; t "lock gone" '[[ ! -e .git/ship.lock ]]'
new "from a feature branch"; git switch -qc feat; ship msg; merged; t "stays on it" '[[ "$(git branch --show-current)" == feat ]]'
new "from a worktree"; git stash -q; git worktree add -q ../wt -b x; cd ../wt; echo 2 > a; ship msg; merged
new "deploy records are saved"; git config ship.deploy 'echo rec > rec'; ship msg; merged; t "record on main" 'git show origin/main:rec >/dev/null'
new "workflow steps pass here and on GitHub"; flow "test -f a"; ROWS="SUCCESS|$JOB/1|ci\n" ship --wait msg; merged; says "on this computer"; says "passed: ci"
new "workflow step fails here"; flow "false"; ship msg; stopped; says "A check failed"; didnt "pr create"
new "passes here, fails on GitHub"; flow "true"; ROWS="FAILURE|$JOB/1|ci\n" ship --wait msg; stopped; says "checks failed"
new "billing block, workflow steps pass here"; flow "true"; ROWS="FAILURE|$JOB/9|ci\n" ship --wait msg; merged; says "billing"
new "ship --check changes nothing"; flow "true"; commit_all; ship --check; ok; says "Checks passed"; didnt "pr create"; t "still uncommitted" '[[ -n "$(git status --porcelain)" ]]'
new "no-checks keeps the guard of a local deploy"; git config ship.localCheck false; git config ship.localDeploy "touch d"; ROWS="FAILURE|$JOB/9|ci\n" ship --no-checks msg; stopped; t "not deployed" '[[ ! -e d ]]'
new "limit at the PR uses the local check"; git config ship.localCheck false; git config ship.localDeploy "touch d"; RATE_AT_PR=1 ship msg; stopped
new "slow Actions start is still seen, even with --no-checks"; git config ship.localDeploy "touch ../d"; LATE=1 SHIP_CI_START_SECONDS=20 SHIP_POLL_SECONDS=1 ROWS="FAILURE|$JOB/9|ci\n" ship --no-checks msg; ok; t "deployed" '[[ -e ../d ]]'
new "found configs show where they point"; mkdir w; printf 'name = "other"\nroutes = ["other.test/*"]\n' > w/wrangler.toml; commit_all; ship msg; merged; says "other.test/*"
SCENARIOS
wait
cat "$T"/out.*
failed=$(find "$T" -maxdepth 1 -name 'failed.*' | wc -l | tr -d ' ')
echo "$total scenarios, $failed failed"; [[ $failed == 0 ]]
