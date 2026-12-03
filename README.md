# Factory

Factory is the shared agent workflow and tooling for StationBreak repositories: a small set of bash tools (bash, git and coreutils only) for syncing workflow files, running a review, and gating pushes with a pre-push hook.

To adopt it, run `factory-sync` from the root of a repository. It copies the Factory files into the repo and records which Factory revision they came from, so later runs know what changed.

Updates arrive as pull requests: when Factory changes, `factory-sync` proposes the difference as a PR against the adopting repo, so nothing changes under you without review. Run the tests with `bash tests/run.sh`.
