# s-comm

s-comm is a fork of FluffyChat. Read [S-COMM.md](S-COMM.md) before starting work:
it has the conventions, the plans and the reasons behind them.

- s-comm's own code goes in `lib/s_comm/`. FluffyChat's files only get small hooks
  marked `// s-comm:`, so upstream merges stay easy.
- Never prepare PRs or issues for upstream FluffyChat.
- No iOS or macOS work.
- **Unstable builds** (S-COMM.md, "Unstable builds"): when your PR is a notable
  change that nobody tested on an Android phone, add the label `unstable` to it and
  say so in the PR. Merging it then publishes an unstable build, which only apps with
  "Get unstable updates" on take. Leave the label off small fixes and changes
  tested on Android. Releases are made by a person, never by a merge.
