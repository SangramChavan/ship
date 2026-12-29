## "Ship" in chat
When my whole message is "ship" (any case), run my own command `~/.local/bin/ship`, not
Claude Code's `/ship`. That word is my go-ahead to commit, merge and deploy this
session's project, production included.
1. In that project's folder run `ship -n "<message>"`, writing the commit message
   yourself. If it is unclear which project, ask.
2. Everything uncommitted gets shipped. If the preview lists changes this session did
   not make, show them and ask first.
3. Otherwise run `ship -y "<message>"` in the background, without asking again.
4. If it stops, tell me why. Fix what is simple and safe, then run it again. Never use
   `--no-checks`, set `ship.allowSecret`, or change what deploys without asking me.
5. Report in a few lines: merged, deployed, checks run or not run, rollback command.
