# Model governance — Project Integrity

This repository follows the same policy as `C:\Exsto\MODEL-GOVERNANCE.md` (Exsto Cura operations machine).

## Approved model

| Use case | Model |
|----------|--------|
| Log summarization, schedule risk analysis, Schedule review / time-impact narrative outputs | `claude-sonnet-4-20250514` |

## Implementation

- Import `ANTHROPIC_MODEL` from `src/config/anthropicModel.ts` in server code (`server.ts` and any future API modules).
- Do **not** switch to Haiku or undisclosed model IDs for client-facing or methodology-heavy paths without explicit written approval.

## Legacy / optional

- The former Gemini service was deleted in December 2026; Anthropic is the supported path for production analysis.
