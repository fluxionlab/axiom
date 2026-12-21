chain.sh here is evidence/cycle-38/lane-b/chain/chain.sh with one line changed (card 1 of the cycle-38 lane-B
acceptance): the alternates path is taken with `git rev-parse --path-format=absolute --git-common-dir`, so that in a
plain clone (not a worktree) the temporary tree sees the repository's objects and the segments of 01-rerun.sh that
read earlier commits run. Everything else, including the helper scripts it calls in evidence/cycle-38/lane-b/chain/,
is unchanged. `diff ../../../cycle-38/lane-b/chain/chain.sh chain.sh` shows the one line.
