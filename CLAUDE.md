@AGENTS.md

## Claude Code

`AGENTS.md` holds every rule, for every agent. This file only makes sure Claude Code loads it:
by default it reads `AGENTS.md` only when no `CLAUDE.md` sits in this folder or a folder above it,
and a workspace that holds several projects may have one. Put nothing else here. A rule for one
part of the code goes in `.claude/rules/`, and a rule for everyone goes in `AGENTS.md`.
