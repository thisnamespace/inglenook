---
name: land
description: Land several finished branches through one pull request. Use when more than one branch is ready, when CI checks are queued or cancelled for want of a macOS runner, or when asked to combine pull requests.
---

# Land branches through one pull request

GitHub gives this repository few macOS runners. Each pull request starts its own CI run, and a job
that waits about 15 minutes for a runner is cancelled and shown as failed. Three pull requests at
once is enough to do it. So work on a branch for each piece, test on the Mac, and send the day's
finished branches to main together.

## Working

1. One piece of work, one branch from `origin/main`: `feat/...`, `fix/...`. Never branch from
   another feature branch.
2. Commit there and push the branch. **Don't open a pull request for it.** A pushed branch with no
   pull request starts no CI run.
3. Before a branch counts as finished, on the Mac: `scripts/local-checks.sh` with the UI test sets
   the change touches, for example `scripts/local-checks.sh audit flows` (AGENTS.md, Before you
   push). It runs `swift test`, both builds and the privacy checks, then those sets.
   `scripts/ui-tests.sh` waits its turn: only one run goes at a time on this Mac, because two
   at once stop each other's app. Don't start UI tests with `xcodebuild` directly. A test killed
   part-way can leave its events in the simulator's calendar; a clash test that then lists extra
   events is seeing those, and passes again after the hour turns.
4. If another session is working in this checkout, use a worktree: `git worktree add ../inglenook-worktrees/<name> -b <branch> origin/main`.
   Worktrees go in `inglenook-worktrees`, beside the checkout, never as its siblings.

## Landing

1. `git fetch`, then look at what is open: `gh pr list` and `gh run list --limit 15`. If a landing
   pull request is already open, add to it (step 3) rather than opening a second.
2. `git checkout -b land/<day>-<month> origin/main`, for example `land/22-dec`.
3. Merge each finished branch with `git merge --no-ff <branch>`, so its commits stay in the
   history. Resolve conflicts by keeping both sides' work; `Vault.swift` fields are the usual
   place. `README.md` merges by union (`.gitattributes`): both sides' lines are kept and no
   conflict is raised, so read the README's diff after each merge for a row or bullet that is
   now there twice.
4. Push it and open **one** pull request to main. List each branch it carries and what wasn't
   run. GitHub CI runs the core tests on Linux; Xcode Cloud builds the iPhone app and runs the
   Privacy test plan, and reports as a check of its own.
5. Test the combined branch, not only its parts, and record it: `scripts/local-checks.sh --pr
   <number> audit` plus the flow sets the branches touch, which writes what ran into the
   description. Fix on the landing branch, and run it again after a push that changes code.
   Tell Michael, and wait for his yes: he reviews before anything merges. Then `gh pr merge --auto --merge`, and carry on with the next piece of work.
6. Close any pull request the landing one replaces, with a comment naming it. Closing cancels its
   queued run and frees the runner. Cancel leftovers with `gh run cancel <id>`.
7. After it merges, list the branches it carried and their worktrees, and ask Michael before
   deleting them, local and remote. Use `git branch -d`, which refuses a branch that isn't merged.

## When a check fails

Look before fixing. `gh api repos/thisnamespace/inglenook/actions/jobs/<id> --jq '.conclusion, .runner_name'`:

- `cancelled` with no runner name: it never ran. `gh run rerun <run> --failed`. Don't change code.
- A pull request that passed but hasn't merged is usually behind main: merge `origin/main` into
  the landing branch and push.
- A real failure has a log. Fix it on the landing branch.

## Don't

- Don't open a pull request per branch while others are in the queue.
- Don't turn on auto-merge before Michael has said to land it.
- Don't land a branch another session is still changing. Ask, or leave it for the next landing.
- Don't squash: Michael wants the commit history kept.
- Don't push to a landing branch someone else opened without fetching it first.
