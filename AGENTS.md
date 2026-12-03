# PenPad repository workflow

Follow the [SJP Wiki commit and PR policy](https://github.com/SJoon99/WIKI/blob/main/concepts/git-commit-pr-default-policy.md).

- Use one purpose per PR and only the changes needed for that purpose.
- Use English Conventional Commit titles that state the purpose of the final diff. Keep the PR title aligned with the main commit.
- Use `<type>[(<scope>)][!]: <short intent>` with `feat`, `fix`, `refactor`, `docs`, `chore`, `test`, `ci`, `build`, or `perf`.
- Add one English sentence to the commit body when the title leaves the reason unclear. Create each commit with `git commit -s`.
- Write the PR purpose and reason in one or two English sentences.
- Start from the latest `origin/main` in a clean worktree. Push a branch for the change and open a PR targeting `main`.
- Review the diff and verify DCO and applicable CI. Merge a ready PR by default. Follow an explicit request to leave it open.
- Before tagging a release, verify the merge commit on `main`.
