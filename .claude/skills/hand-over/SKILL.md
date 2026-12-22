---
name: hand-over
description: Write or pick up a hand-over (hand-off) note between sessions. Use when stopping with work unfinished, when a landing is still waiting on CI, when asked to hand over, hand off or write up where things stand, and when starting from someone else's hand-over note.
---

# Hand over, and pick up

A session's memory ends with the session. The note is what the next one starts from, so it has to
say what is true, how to check it, and what was learned.

## Where it goes

Hand-over notes are not in this repository (AGENTS.md, Plans and the roadmap). Save the note with
the owner's other notes, in the `inglenook-private/docs` folder of the workspace that holds the
checkout, as `handoff-<what>-<day>-<month>.md`, for example `handoff-meals-22-dec.md`. Never
commit one, and never paste one into a pull request.

If you can't reach that folder, give Michael the note's text and say where it should go.

## Writing one

Open with one line: when it was written, in UTC, by which session, and this sentence: "Check every
state below before acting on it: it was true when written."

Then these sections, in this order. Leave one out only if it would be empty.

1. **Where things stand.** Each branch, pull request and CI run by name or number, with its state.
   Say who or what is watching anything still running, or that nothing is.
2. **To finish.** Numbered steps, each with the command to run. Start with the command that shows
   whether the state above is still true.
3. **After it lands.** What to delete, which worktrees to remove, which roadmap item to update.
   Deleting branches is Michael's to confirm.
4. **What was checked.** The commands that were run and their results, with numbers. Then what
   was not run, as plainly.
5. **Michael's decisions still open.** Each as a question he can answer in a line, with what was
   done meanwhile.
6. **Untried on a device or a real service.** Everything that has only run in a simulator or a
   test. Each line becomes a phone check.
7. **Not built.** What the plan had that this session left.
8. **Things that tripped this session.** What cost time and how to avoid it.

Rules for the note:

- A state is a fact with a way to check it, not a summary. "CI is green" is not one; "run
  51100233280, attempt 7, four of five jobs green" is.
- No real family data, as anywhere else (rule 7).
- Write for a reader with none of your context. Follow the Humanise rules in AGENTS.md.

## What tripped you belongs somewhere it will be read

Before finishing, take each line of section 8 and put it where the next session meets it without
reading your note:

- A mistake a test or a CI step could catch: write the check, or say in section 5 that one is wanted.
- A fact about one part of the code: a file in `.claude/rules/`, scoped to those paths.
- A fact about landing: `.claude/skills/land/SKILL.md`.
- A rule for every agent: propose it to Michael. Don't add to AGENTS.md's rules yourself.

If it has tripped a session before, say so. Twice is evidence for the next retro.

## Picking one up

1. Read the whole note first. Everything in it is a claim about the past.
2. Run the checks in "To finish" before anything else, and `git fetch`. If a state has changed,
   believe what you see.
3. Ask Michael the open decisions that block you. Don't guess them.
4. When the work the note covers has landed, say so at the top of the note, with the date.
