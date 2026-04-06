# example.com Fixtures

These are **checked-in snapshot outputs** from `site-profile.sh` for a small, stable target (`example.com`).

## Purpose

They serve as:
- canned examples for humans browsing the repo
- quick regression fixtures for `scripts/test-site-profiler.sh`
- a stable reference for the script's output shape

## Included Snapshot

**`quick.txt` / `quick.json`**
- Command:
  ```bash
  bash site-profile.sh example.com --level quick --quiet --json --timeout 8
  ```

For a richer cookie / protocol example, see `../github.com/`.

## Notes

- These are **snapshots**, not golden truth for every future run.
- Live network results can drift slightly over time (IP address, protocol support, headers, provider behavior).
- The validation harness checks for **shape and presence of key fields**, not byte-for-byte equality.
