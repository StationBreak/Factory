<!-- generated from StationBreak/Factory@25e73f7cd42dcb9a62da0a983ea3c81eb7d11de1; edit it in Factory, not here -->
# Review rubric

What good looks like. Every reviewer applies this, plus the repo's `CLAUDE.md`. Each finding is BLOCK, CONCERN or minor.

- Correctness: the change does what the issue says and breaks no caller. A wrong result or data loss is BLOCK.
- Tests: risky logic (untrusted input, auth, crypto, money, schedules, on-disk writes) has a test that fails without the change. Missing is BLOCK; thin is CONCERN.
- Smallest complete change: it solves the whole issue and nothing else. Unrelated edits or half-done parts are CONCERN.
- Reuse before writing: platform and library APIs first, then existing helpers. A second copy of existing logic is CONCERN.
- No dead code: unused functions, flags and commented-out code are CONCERN.
- Clear names and short comments that say why, not what. minor unless misleading.
- No secrets, keys, tokens, private hostnames or personal details in code, docs, tests or commit text. Any is BLOCK.
- Matches the repo's `CLAUDE.md` and its ADRs. A broken rule is BLOCK when it is a hard rule, else CONCERN.
- Held paths (listed in `.claude/factory.config`) are not changed without the owner's approval. BLOCK.
- Commits are signed off (DCO) and the PR body follows the report format in `workflow.md`: its sections only, under about 1,000 characters, every claim backed by proof. CONCERN.

A review ends with exactly one line: `VERDICT: BLOCK | CONCERN | OK`.
