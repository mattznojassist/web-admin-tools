# Site Profiler v1 — Resolved Implementation Q&A (Archive)

These were the implementation questions raised during the original v1 build. They are preserved for historical context, but they are **no longer open**.

## Outcome Summary

The implementation decisions from this Q&A fed into `SPEC.md` and the working `site-profile.sh` script.

Topics that were resolved during implementation included:
- input normalization and protocol handling
- DNS/IP edge cases
- temp-file JSON data collection format
- visibility of auto-resolved dependencies
- default behavior for optional tools like WhatWeb and Nmap
- timeout behavior across external commands
- JSON schema placement for script/inline markers

## Current Status

- **Spec status:** resolved
- **Implementation status:** completed
- **Superseded by:** v2 runtime / feature set in the same script

See also:
- [SPEC.md](SPEC.md)
- [SPEC-v2.md](SPEC-v2.md)
- [QUESTIONS-v2.md](QUESTIONS-v2.md)
- [README.md](README.md)
- [site-profile.sh](site-profile.sh)
