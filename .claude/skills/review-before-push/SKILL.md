---
name: review-before-push
description: Get an independent review of the branch and record it so the pre-push gate passes. Use before every push.
---
<!-- generated from StationBreak/Factory@9d8507ebe1fe1226eec29cdd42ada522c3eb6e1f; edit it in Factory, not here -->

# Review before push

The pre-push gate needs a review record for the exact change you push. Never review your own work. A subagent cannot dispatch a reviewer: a builder run by the team-lead routine does only steps 1 and 2 and reports; it never does steps 3 to 7 (no diff for review, no `factory-review record`, no push). The team lead then follows `routines/team-lead.md` (fresh clone, trusted `factory-review`), not the steps below.

1. Commit everything. Run `scripts/factory-check "$(.claude/factory/bin/factory-review base)" HEAD` and fix failures first.
2. Compute the range: `base="$(.claude/factory/bin/factory-review base)"`; `.claude/factory/bin/factory-review patch-id "$base" HEAD` is the change's identity.
3. Write the diff to a file and keep its path: `d="$(mktemp)"; git diff "$base" HEAD >"$d"`. Keep the issue text (title, body, acceptance criteria) in a second file.
4. Dispatch a fresh reviewer with an explicit `model`, never your own instance, giving it only `"$d"` and the issue text. For a diff not written by the Factory team (an outside contributor), use only `pr-reviewer`. For your own team's diffs, prefer `pr-reviewer` or a read-only guardian (`security`, `architecture`, `data`, `infra`, only when their triggers in `workflow.md` apply). A builder agent (`crew:coder`, ...) may review only as a fresh instance and only own-team diffs.
5. Read its last line `VERDICT: ...`. If BLOCK, stop: relay it to Phil verbatim first. Only Phil clears it; record his override with `--override "<why>"` (step 6). If CONCERN, fix the in-scope findings or file them as issues, commit, and review again (a new patch-id needs a new review). Minor findings go to a follow-up issue.
6. Record it: `.claude/factory/bin/factory-review record --verdict <OK|CONCERN|BLOCK> --reviewer <agent name>`. Add `--phil-approved "<Phil's typed words>"` only when held paths changed.
7. Push. Never `--no-verify`.
