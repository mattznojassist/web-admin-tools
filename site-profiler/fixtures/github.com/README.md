# github.com Fixtures

These are checked-in snapshot outputs from `site-profile.sh` for `github.com`, used here because it is a better real-world target for cookie and HTTP-version examples than `example.com`.

## Included Snapshot

**`quick-plus-cookies-http-version.txt` / `quick-plus-cookies-http-version.json`**

Command used:

```bash
bash site-profile.sh github.com --level quick --sections +cookies,http-version --quiet --json --timeout 8
```

## Notes

- This fixture is meant to demonstrate richer output shape, especially cookie capture and HTTP version detection.
- Like all live-web snapshots, exact values can drift over time.
- The validation harness checks for field presence and basic structure, not exact byte-for-byte equality.
