## Unreleased

- **Breaking:** `ReportErrorCode` has a new value, `reporterBlocked`. A `switch` over it that lists
  every value needs it or a default branch.
- `ReportErrorCode.reporterBlocked`, for the API's 403 `reporter_blocked`: the user's Tracive account
  cannot send reports for now. The API gives no reason or end date; the user finds them in the
  Tracive app. Tracive's form says "Your Tracive account can’t submit reports right now. Open the
  Tracive app for details.", or its Indonesian translation.

## 0.3.0

The version moves with `tracive_sdk` 0.3.0, which adds QRIS.

- Tracive's form shows a QRIS identifier as `QRIS · <NMID>`.
- A QRIS is reported by its NMID (`TraciveQuery.qris` or `TraciveQuery.qrisNmid`), up to three per
  report, never by its PAN: in production only for an organisation whose agreement covers QRIS,
  in the sandbox for every organisation.

## 0.2.2

First release.

- `TraciveReports`: `requirements`, `prepare`, `submit`, `cancelSubmit`, `status`, `openInTracive`.
- `TraciveReportForm` and `TraciveReportStatus` present Tracive's native screens.
- `TraciveReports(client:)` uses the grant of a `TraciveClient` and its single-flight refresh.
  `TraciveReports.withTokens` is for a partner that keeps tokens on its own backend.
