# Changelog

## December 2026

- Retired SmartPM, Gemini and Telegram integrations; deleted the unwired Gemini service and the `@google/genai` dependency.
- Deleted simulated webhook/sync endpoints (`/api/workflow/triage`, `/api/webhooks/smartpm`, `/api/webhooks/primavera`, `/api/webhooks/acumen`, `/api/webhooks/alice`, `/api/webhook/p6-trigger`, `/api/workflow/alice-simulate`, `/api/workflow/sync`) and their UI callers.
- Renamed AI routes (breaking): `POST /api/ai/bir` → `POST /api/ai/schedule-review`; `POST /api/ai/triage-impact-report` → `POST /api/ai/time-impact-narrative`.
- Removed BIR/TRIAGE-IMPACT trademark-style labels; these were working labels with no proprietary or trademark claim.
- Added all-rights-reserved LICENSE.
