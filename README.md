# ship

One command that takes the work in your folder to production:

```bash
ship "what changed"
```

It commits, pulls the latest main, runs your checks, opens a pull request, deploys,
checks the live site and merges. If a step fails, everything after it stops. It works
in any git project and is a single Bash script.

[![Tests](https://github.com/SangramChavan/ship/actions/workflows/test.yml/badge.svg)](https://github.com/SangramChavan/ship/actions/workflows/test.yml)

> **ship deploys for real.** Look first with `ship -n "what changed"`: it shows
> everything that would happen and changes nothing.

## Install

```bash
git clone https://github.com/SangramChavan/ship.git ~/.local/share/ship
~/.local/share/ship/install.sh
```

Update with `git -C ~/.local/share/ship pull` (in Git Bash, run `install.sh` again
afterwards).

### Requirements

| Tool | Needed for |
|---|---|
| git, Bash 3.2 or later | everything |
| [gh](https://cli.github.com), signed in | pull requests on GitHub |
| ruby | running your GitHub workflow steps on your computer |
| node | Node projects and Cloudflare |
| curl | checking the live site |

| System | Works |
|---|---|
| macOS, Linux | everything |
| Windows with WSL | same as Linux |
| Windows with Git Bash | everything except running GitHub workflow steps on your computer |

## Use

| Command | What it does |
|---|---|
| `ship "message"` | the whole run, after asking you once |
| `ship -n "message"` | preview, changes nothing |
| `ship -y "message"` | does not ask |
| `ship --check` | only runs the project's checks |
| `ship --wait "message"` | also waits for GitHub's own checks |
| `ship --no-deploy "message"` | everything but the deploy |
| `ship --no-checks "message"` | skips the checks, for emergencies |

`ship --help` explains every step.

## What it protects you from

- **Secrets:** stops on key files and common token formats, also in commits that were
  not pushed yet. It cannot recognize every secret.
- **Nested projects and worktrees** being committed by accident.
- **Untested code:** runs your project's checks before anything is pushed. If they pass
  it does not wait for GitHub's own result, unless you use `--wait`.
- **Overwriting others:** never force-pushes, and stops if main moved meanwhile.
- **GitHub limits:** uses `gh` once per normal run. If GitHub's API or Actions limit is
  used up, it carries on from your computer.

It never rolls back and never applies database migrations by itself.

## Settings

Most projects need none. Set them per project with `git config <name> "<value>"`. They
stay on your computer and are not copied when you clone.

| Setting | Meaning |
|---|---|
| `ship.check` | test command (otherwise found from the project type) |
| `ship.deploy` | deploy command, for any host |
| `ship.cloudflare` | wrangler config to deploy, such as `wrangler.jsonc` or `wrangler.jsonc@production` |
| `ship.build` | build command before a Cloudflare deploy |
| `ship.url` | address that must answer after a deploy |
| `ship.checkTimeout` | seconds to wait for GitHub's checks (1200) |
| `ship.allowSecret` | path the secret scan may ignore |
| `ship.localCheck`, `ship.localDeploy` | used when GitHub normally deploys but hits a limit |

Without `ship.deploy` or `ship.cloudflare`, it runs `scripts/deploy.sh --production` if
that script has the flag, else the `deploy` script in `package.json`, else it only merges.

### Cloudflare

```bash
git config ship.cloudflare "wrangler.jsonc"
git config ship.url "https://example.com"
```

Before anything goes live, ship checks your login, stops on database migrations that
were not applied, and test-builds every Worker. Afterwards it prints the rollback
command. Wrangler configs you did not list are shown but never deployed.

### Other hosts

- **Vercel, Netlify, your own server:** put the command in `ship.deploy`.
- **GitLab, Bitbucket and others:** ship pushes to main directly, without a pull request.

## Say "ship" in Claude Code

```bash
~/.local/share/ship/install.sh --claude
```

This adds [a short rule](claude-rule.md) to `~/.claude/CLAUDE.md`. After that, typing just
`ship` in a chat previews the run, writes the commit message and ships, **production
included**. Read the rule before you add it.

## Tests

```bash
bash tests/all.sh
```

They use throwaway projects and fake `gh`, `wrangler` and `curl`, so nothing leaves your
computer.

## License

[MIT](LICENSE)
