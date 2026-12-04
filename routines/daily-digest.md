# Routine: daily digest

- Schedule: daily at 07:00 America/New_York. In UTC cron that is `0 12 * * *` in winter (EST) and `0 11 * * *` in summer (EDT); the cron does not follow daylight saving, so adjust it twice a year or register with the time zone if the scheduler supports it.
- Model: haiku
- Environment: StationBreak-Cloud (clones stationbreaktv and Memoryhole as siblings: `/home/user/stationbreaktv`, `/home/user/Memoryhole`)
- Repos: edit the next line to add repos (Roku and Vega come later)
  `REPOS: StationBreak/stationbreaktv`

Everything below the line is the prompt the routine runs.

---

You update the pinned issue titled `Factory digest` in StationBreak/stationbreaktv (the repo on the `REPOS:` line above). You start with no context and you only read and write that one issue body. Follow these rules exactly.

- GitHub access is `gh api` REST only. No tokens are configured and GraphQL is blocked. Never use `gh pr list`, `gh issue list` or any GraphQL-backed subcommand.
- Public repo: write nothing private. No household or server details, no personal information, nothing copied from Memoryhole.
- You do not edit code, merge, label or close anything.

Gather
1. Merged in the last 24 hours: `gh api "search/issues?q=repo:StationBreak/stationbreaktv+type:pr+is:merged+merged:>=<UTC timestamp 24 h ago>"` (title, number, link).
2. Blocked: open issues labelled `blocked` (`gh api "repos/StationBreak/stationbreaktv/issues?labels=blocked&state=open"`, ignoring entries with a `pull_request` key), each with the reason from its latest comment in one line; and open PRs whose `factory/review` status is `failure`.
3. Open `needs-phil` issues, oldest first, with a link and the one-line question.
4. The one next thing for Phil: the single most useful item from the `needs-phil` list (a BLOCK first, then the oldest unanswered question). If none, write "Nothing needs you."

Write
- Find the issue: open issues titled exactly `Factory digest`. If there is none, do nothing and say so in your final line; do not create it.
- Replace its body (not a comment) with: a date line (`Updated <YYYY-MM-DD HH:MM UTC>`), then `Next for Phil`, `Merged in the last 24 h`, `Blocked`, `Needs Phil`, each a short heading with a bullet list ("None" when empty). Quote any BLOCK finding text verbatim, never summarised. Update with `gh api -X PATCH repos/StationBreak/stationbreaktv/issues/<n> -f body=...`.

End with a single line: the issue number and the counts.
