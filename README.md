# Tracive SDK for Flutter

Check a phone number, e-mail address, bank account, crypto address, social
handle or QRIS against Tracive's scam reports, from a Flutter app.

[![CI](https://github.com/pleistocent/tracive-sdk-flutter/actions/workflows/ci.yml/badge.svg)](https://github.com/pleistocent/tracive-sdk-flutter/actions/workflows/ci.yml)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)

---

## Read this before you start

Three things, stated plainly, because finding them out later is expensive:

1. **Sandbox and production are separate registrations.** Both environments
   answer — `https://api-sandbox.tracive.id/v1` and `https://api.tracive.id/v1`,
   with consent in the matching build of the Tracive app — and each needs a
   client id issued for it, with your redirect registered on that client. A
   sandbox client id is unknown to production. Build against
   `TraciveEnvironment.sandbox`; `production` is the default. Every test in
   this SDK still runs **with no network, by design**.
2. **phase 1 is OAuth mode only.** `TraciveMode.proxy(...)` exists in the type
   system so that adding it later is not a breaking change — and every call made
   in that mode throws `TraciveNotImplementedException('Proxy mode arrives in
   phase 2')`. See [`doc/proxy-contract.md`](doc/proxy-contract.md).
3. **There is no API-key parameter anywhere in this SDK, in any mode.** That is
   a design invariant, not an oversight. An API key shipped inside a mobile
   binary is an API key that has been published. Authentication is OAuth 2.0
   with PKCE, so nothing long-lived and secret ever ships in your app.

This is `0.4.0`. The surface may still change in a minor release until `1.0.0`.

---

## Install

```yaml
dependencies:
  tracive_sdk: ^0.4.0
```

Dart `^3.5.0`, Flutter `>=3.24.0`, Android and iOS.

Then add the platform bits the OAuth flow needs — a few lines of
`AndroidManifest.xml` and `Info.plist`. Without the iOS ones the SDK cannot
tell whether the Tracive app is installed and every user looks un-onboarded:
[`doc/oauth.md` § Platform setup](doc/oauth.md#platform-setup).

The package contains a small native module (for
[reporting a scammer](#report-a-scammer)), so after adding or upgrading it,
rebuild the app; a hot restart does not load native code.

## Use

```dart
import 'package:flutter/material.dart';
import 'package:tracive_sdk/tracive_sdk.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final client = TraciveClient(
    mode: TraciveMode.oauth(
      // TODO(partner): the client id you were issued at registration.
      clientId: 'your-client-id',
      // TODO(partner): an App Link on a host you own, registered with Tracive
      // and matching your manifest's intent filter exactly.
      redirectUri: 'https://your.app/oauth/callback',
      // TODO(partner): your own stable, opaque id for this user. Required and
      // never blank — never a raw phone number or an email, at most 200
      // characters. The constructor checks the server's rule and throws.
      // A numeric customer number is fine.
      partnerUserId: 'your-user-id',
      // TODO(partner): the narrowest set you need. Name scopes with
      // `TraciveScopes`; a mistyped one is rejected by the authorization
      // server as a whole, not granted narrowly.
      scopes: const [TraciveScopes.scammerCheck],
    ),
    cache: await openTraciveCache(),                  // encrypted, on device
  );

  // 1. The user consents in the Tracive app (Custom Tab / Universal Link).
  await client.authorize();
  // ... and in your deep-link handler. The argument is a Uri, not a String —
  // uni_links hands you a String, so parse it first:
  //     await client.handleCallback(incomingUri); // null == not our link

  // 2. Check something.
  final result = await client.checkScammer(
    TraciveQuery.phone('+62 812-3456-7891'),
  );

  if (result.riskTier.isRisky) {
    // Show these; do not log them. `disclaimer` is not decoration — these are
    // user-submitted reports, not adjudicated findings, and this SDK never
    // logs anything itself.
    showWarning(
      title: '${result.riskTier.wireValue}: ${result.reportTotal} reports',
      body: result.disclaimer,
    );
  }
}

/// Your own UI. This SDK has none, and logs nothing — a risk verdict and a
/// disclaimer belong on screen, not in a log line that ends up in a crash
/// report.
void showWarning({required String title, required String? body}) {
  // ...
}
```

A runnable app is in [`example/`](example).

## What you get

| | |
|---|---|
| **Query builders** | phone, e-mail, bank account, IBAN, crypto, social handle, QRIS — each folded to the exact key the backend indexes |
| **OAuth 2.0 + PKCE** | S256 only, app-presence pre-check, Custom Tabs / Universal Link, single-flight refresh on a non-terminal `401`, rotating refresh tokens |
| **Encrypted cache** | SQLCipher, key in Keystore/Keychain, per-tier TTL, server-driven invalidation |
| **Report a scammer** | opens Tracive's report form with the account, the date and a receipt filled in — no grant, no credit, no request |
| **Typed errors** | every documented `error.code` maps to a `TraciveException` subclass |
| **Testable offline** | the HTTP transport, the clock, the cache, the token store, the browser launcher and the report-form platform are all injectable |

---

## How it works

`TraciveQuery` folds a raw identifier into the exact key the backend indexes and
throws before anything leaves the device if that key could not match.
`TraciveClient` then answers from the encrypted local cache when it may, and
otherwise sends the check with a short-lived PKCE token that `TraciveOAuth`
keeps in the Keystore/Keychain.

```mermaid
flowchart LR
    App["Your app"]
    Query["TraciveQuery<br/>fold + validate"]
    Client["TraciveClient"]
    Cache["CheckCache<br/>encrypted, on device"]
    OAuth["TraciveOAuth<br/>PKCE + Keystore/Keychain"]
    Api["Tracive API"]
    Proxy["Partner's own endpoint"]

    App --> Query
    Query --> Client
    Client --> Cache
    Client --> OAuth
    Client -->|"OAuth mode, phase 1"| Api
    Client -.->|"Proxy mode, phase 2, throws today"| Proxy
```

Four more diagrams — the PKCE handshake, the single-flight token refresh, the
full lookup path with its caching rules, and the per-type folding grammar — are
in [`doc/architecture.md`](doc/architecture.md).

---

## Showing the check again on a transaction detail

A cache read answers "what does Tracive say about this account now". A transaction-detail screen asks
"what was this user shown before they sent the money" — a different question, and one the cache cannot
answer, because it keeps only the latest verdict per account and drops a clean one after an hour.
Record it against your own transaction id instead:

```dart
// Once the transfer exists and has a reference number.
await client.cache.writeTransactionCheck('TRF26090814320771', result);

// Weeks later. null = no check on file; render nothing, never "no reports found".
final shown = await client.cache.readTransactionCheck('TRF26090814320771');
if (shown != null) renderSecurityCheckCard(shown);
```

Each record is a snapshot on its own 90-day retention, so a later check of the same account cannot
rewrite an older transaction's card, and one check can be recorded against several transactions — the
second transfer to an account you already checked costs nothing and still gets a card. Full rules in
[doc/caching.md](doc/caching.md#recording-what-a-transaction-was-shown).

## Report a scammer

On the same transaction detail screen, a "Report" button can open Tracive's report form with the
recipient's account, the transaction date and the receipt already filled in. The user reviews and
submits it in the Tracive app; nothing leaves the phone before that.

```dart
final result = await client.openReportForm(
  TraciveQuery.bankAccount(countryAlpha3: 'IDN', bankCode: 'BCA', account: '1234567890'),
  incidentDate: DateTime(2026, 11, 3),   // year, month and day only — no time zone conversion
  attachments: [
    ReportAttachment.image(receiptPng, 'image/png'),
    ReportAttachment.pdf(receiptPdf),
  ],
  anchor: buttonRect,                    // where the iOS sheet points from on iPad
);

switch (result) {
  case ReportFormOpened(:final attachmentsDelivered):
    // false: an older Tracive app opened on the account alone.
    if (!attachmentsDelivered) showHint('Attach the receipt in Tracive');
  case ReportFormCancelled():
    break; // iOS: the user closed the "Open in" sheet or picked another app.
  case ReportFormInstallPageOpened():
    break; // No Tracive app; the clean install link was opened.
  case ReportFormFailed(:final error):
    showError(error.code); // nothing opened, e.g. PDF_TOO_LARGE
}
```

It needs no grant and no token and spends no credit, so it works for a confidential client and
before `authorize()`. Up to 5 attachments (10 for a phone number): JPEG, PNG, WebP, HEIC, HEIF or BMP
images, and PDFs under 1 MiB; everything is checked before anything is opened. On iOS the user picks
Tracive in the system "Open in" sheet, one extra tap.

To let the user report without leaving your app, add
[`tracive_sdk_extended`](https://github.com/pleistocent/tracive-sdk-flutter/tree/main/extended). It
is a separate package because its native core adds about 6 MB on Android and 7 MB on iOS.

**iOS: list the report schemes.** Add `tracive-report` and `tracivesandbox-report` to
`LSApplicationQueriesSchemes`, next to `tracive` and `tracivesandbox`. They are how the SDK knows the
installed app accepts attachments. Without them it falls back to opening the app on the account
alone, so the user still reports, just without the date and the receipt.

**Android: the merged manifest gains a file provider.** Banks audit that file, so here is what this
package adds to it: `id.tracive.sdk.flutter.TraciveFlutterFileProvider` with authority
`${applicationId}.tracive-flutter-files`, `exported="false"`, serving only
`cache/tracive-sdk/report/`, read access granted per intent to the Tracive app's package alone; and
`<queries>` intents for the `tracive` and `tracivesandbox` schemes. No Tracive application id is
written into your manifest.

Full rules in [`doc/integration.md`](doc/integration.md#9-report-a-scammer).

## Checking a QRIS

Before the user pays at a merchant's QR, check the QR itself:

```dart
final query = TraciveQuery.qris(scannedText);            // the QR decoder's text
// or TraciveQuery.qrisNmid('ID1020000000033'), or TraciveQuery.qrisPan(pan)
final result = await client.checkScammer(query);
```

- **In production, only for an organisation whose agreement with Tracive
  covers QRIS.** Any other gets `TraciveUnsupportedInputTypeException`
  (`unsupported_input_type`). In the sandbox every organisation can try it on
  the test accounts.
- **A warning, never a block.** Show the result before the user pays; never
  hold or refuse a payment automatically because of it.
- **Show `result.rightOfReply` below the warning, verbatim**, when the merchant
  has answered the reports. Do not translate it.
- **A cached QRIS result lasts 24 hours at most**, whatever its tier, so a
  report withdrawn after an appeal or a new reply from the owner reaches your
  app within a day. `CachePolicy.qrisMaxTtl` can shorten that, never lengthen
  it.
- `TraciveQuery.qris` refuses a QR that is not intact (`qris_crc_mismatch`) or
  whose business is medium or large (`qris_not_indexed`; only micro and small
  businesses are indexed) before any request, so neither is billed.

Details in [`doc/integration.md`](doc/integration.md#qris).

## Five things that will bite you if you skip them

### A miss is billed

Every query builder validates **before** anything leaves the device and throws
`TraciveQueryException` rather than send a key that could not possibly match.
A local-format phone number is rejected, not up-converted; an e-mail address
with no `@` is rejected rather than sent (the server does not check an e-mail's
shape, so it would look the key up, miss, and charge you); and there is
deliberately **no `domain()` builder** — the backend dropped that input type, so
such a key could only ever miss.

### Local phone formats: `normalizePhoneNumber`

A local-format number is rejected, not up-converted — the SDK cannot know your dial code, and a
wrong guess still costs a credit. `normalizePhoneNumber` supplies it, so you can accept numbers the
way people in each country actually write them:

```dart
// Indonesians share numbers starting 08. Both produce PHONE_+6285718609079.
TraciveQuery.phone(normalizePhoneNumber('IDN', '0857-1860-9079'));
TraciveQuery.phone(normalizePhoneNumber('+62', '0857 1860 9079'));

// Or with the enum, when the country is known at compile time.
TraciveQuery.phone(normalizePhoneNumberFor(Country.idn, '0857 1860 9079'));
```

The first argument is either an **ISO 3166-1 alpha-3** code (`IDN`, `USA` — case-insensitive) or a
dial code with or without `+` (`+62`, `62`). They are told apart by shape: letters mean alpha-3,
digits mean a dial code. Alpha-2 (`ID`) is refused, because this SDK speaks alpha-3 everywhere.

It is a top-level function, not something hidden inside `phone()`, because you need the E.164 form
for your own records, logging and outbound messaging too.

| Input | Country | Result |
|---|---|---|
| `0857-1860-9079` | `IDN` | `+6285718609079` — trunk prefix `0` dropped |
| `0062857 1860 9079` | `IDN` | `+6285718609079` — international prefix `00` dropped |
| `+62 857 1860 9079` | `IDN` | `+6285718609079` — already international, not doubled |
| `1 555 123 4567` | `USA` | `+15551234567` — NANP trunk prefix `1` dropped |
| `8 912 345 67 89` | `RUS` | `+79123456789` — Russian trunk prefix `8` dropped |
| `06 1234 5678` | `ITA` | `+390612345678` — Italy's leading `0` **kept**; it is part of the number |
| `+64 857 1860 9079` | `IDN` | **throws `country_conflict`** — the `+64` contradicts `IDN` |
| `+0062 857 1860 9079` | `IDN` | **throws `country_conflict`** — `+` and `00` do not stack |

Those last two rows are the rules these SDKs do *not* share with the Tracive app, and they differ
in kind. The first is safe: every input it rejects produced an unusable key in the app too. The
second is not — the app accepts `+00<dial>` and folds it correctly, so here the SDK is genuinely
stricter. `+` and `00` are alternative spellings of the same thing rather than stackable ones: what
follows `+` must be a country code, and `00` is none. The stored key is `PHONE_+<dial><number>`, and
admitting one malformed concatenation has no principled stopping point (`+000062`, `++62`). A `+` says the number
is already international; if the code that follows disagrees with the country you named, both cannot
be right, and guessing produces a key that can never match — billed as a miss.

`Country` is an enum of 245 values with `dialCode`, `alpha2`, `alpha3` and `countryName`, and
`Country.fromAlpha3('idn')` looks one up case-insensitively.

Everything else is a deliberate copy of the app's normalizer, pinned by
`phone-normalization-vectors.json` — vendored byte-identically into all four SDK repositories, like
the grammar fixture. If the app folded a number one way and this SDK another, one person would
become two record keys, and a report filed in the app would be invisible to a check made here.

### Do not poll `credits()` before every check

Make the check and handle the `402` (`TraciveInsufficientCreditsException`).
That is one round trip per transaction instead of two, and it is correct under
concurrency where a pre-check is not — the balance can change between the two
calls. Use `credits()` to *display* a balance, not to gate a call.

### Retrying a check needs an `Idempotency-Key`

This SDK will **not** auto-retry `checkScammer` on a 5xx or a timeout unless you
pass `idempotencyKey:`. A blind retry of a POST that may already have been
processed risks charging the user twice. Pass a UUID per logical check, stable
across your own retries.

### The authorization page never opens in a WebView

Custom Tabs on Android, `UIApplication.open` on iOS. This is not a style
preference: **App Links do not fire from an in-app WebView**, so the redirect
would never come back — and RFC 8252 forbids it, because a WebView is a browser
the host app can read the user's password out of.

### Surface `CheckResult.disclaimer`

These are user-submitted reports, not adjudicated findings. Presenting them as
the latter is how a false positive becomes a real person's problem.

---

## Privacy

- **No raw identifier is ever stored.** The cache key is
  `SHA-256(searchQueryIndex)`; the stored payload is counts, tiers, dates and
  tags. There is no column for the query.
- **Nothing is logged.** No `print`, no `debugPrint`, no analytics hook anywhere
  in `lib/`. Every `toString()` on a type holding an identifier, a token or an
  authorization code is redacted.
- **Tokens live in the Android Keystore / iOS Keychain**, never in
  `SharedPreferences`, `UserDefaults` or a plain file.
- `relatedScammerCount` is a **count, never a list** — returning the linked
  identifiers would leak third parties' data.

One thing the SDK cannot do for you: `TraciveQuery.searchQueryIndex` **is** the
raw identifier. Do not put it in a log line, a crash report or an analytics
event.

See [`SECURITY.md`](SECURITY.md) for the full invariant list and how to report a
vulnerability.

---

## Documentation

| | |
|---|---|
| [`doc/architecture.md`](doc/architecture.md) | The diagrams: where the SDK sits, PKCE, tokens, the lookup path, the folding grammar |
| [`doc/integration.md`](doc/integration.md) | Getting started, sources, errors, Unicode normalisation |
| [`doc/oauth.md`](doc/oauth.md) | The flow, platform setup, tokens, public vs confidential clients |
| [`doc/caching.md`](doc/caching.md) | TTLs, the invalidation lever, what is never cached, what is not unit-tested |
| [`doc/proxy-contract.md`](doc/proxy-contract.md) | phase 2: what a partner proxy must implement |
| [`doc/RELEASING.md`](doc/RELEASING.md) | Cutting a release of both packages, by workflow or by hand |
| [`SECURITY.md`](SECURITY.md) | Design invariants, reporting a vulnerability |
| [`CHANGELOG.md`](CHANGELOG.md) | Including the known limitations of each release |

---

## Cross-SDK consistency

Kotlin, Flutter and Swift SDKs share one frozen surface, and the string-folding
grammar is pinned by a fixture vendored verbatim into all three:
`test/fixtures/query-grammar-vectors.json`. `test/query_grammar_test.dart` loads
it and asserts every vector, so a fold that drifts from the backend's fails the
build here rather than costing a customer a billed miss in production.

If you change a fold, you are changing the contract — the fixture, the other two
SDKs and the backend all move together.

## Development

```bash
flutter pub get
flutter analyze
flutter test
```

The suite needs no credentials, no emulator and no network. If a change makes a
test require any of those, the change is wrong.

## Licence

Apache-2.0 — see [`LICENSE`](LICENSE).
