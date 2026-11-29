// Copyright 2026 PT Pleistocent Teknologi Nusantara.
// Licensed under the Apache License, Version 2.0.
//
// Full Unicode NFC for the query grammar — and the SDK's default fold.
//
// The alternative, [DefaultNormalizer], is dependency-free and implements the
// composition half of NFC. It is exact for ASCII, Latin, Greek, Cyrillic and
// Hangul, and for any already-decomposed input — which is most of what reaches
// a mobile SDK. It diverges on singleton decompositions (U+212B ANGSTROM SIGN),
// composition-excluded characters (U+0958 DEVANAGARI QA) and a composed
// character followed by a lower-class combining mark: 565 BMP code points in
// all.
//
// Every one of those divergences produces a **different key from the server's**,
// and a miss is still billed, with nothing to notice it by. That is why this
// implementation is the default and that one is the opt-out.
//
// WHY THIS DOES NOT COST THE INTEGRATOR ANYTHING TO SHIP
// -----------------------------------------------------
// `unorm_dart` is a declared, non-optional dependency of this package (see
// pubspec.yaml). It was already resolved, downloaded and linked into every
// integrator's app before this file was the default; all that changed is which
// of the two shipped folds gets called.

import 'package:unorm_dart/unorm_dart.dart' as unorm;

import 'normalizer.dart';

/// A [Normalizer] backed by `package:unorm_dart` — full Unicode NFC, and the
/// implementation `TraciveNormalization` installs by default.
///
/// Nothing needs doing to get this: it is what folds every `TraciveQuery`
/// unless a host app deliberately installs something else. It matches the fold
/// the sibling Tracive SDKs get from their platforms (`Normalizer` on Android,
/// `precomposedStringWithCanonicalMapping` on Apple platforms,
/// `String.prototype.normalize` in JavaScript), which is the property that
/// matters: the folded key is the record key, so four SDKs disagreeing about
/// NFC is four SDKs looking up different records for one identifier.
///
/// ## Measured, not assumed
///
/// Checked against Python 3's `unicodedata` at Unicode 16.0.0, which is also
/// the release the server's JavaScript engine folds against:
///
/// * Every code point fed in **raw** (not pre-decomposed), all 1 112 064
///   outside the surrogate range: zero divergences with `unorm_dart` 0.3.4.
///   Earlier releases decompose U+D7A4, which is why pubspec.yaml sets 0.3.4
///   as the floor.
/// * 20 000 randomly generated multi-code-point sequences over an alphabet
///   chosen to be hostile — combining marks, Hangul jamo, Indic and Tamil
///   two-part vowels, Tibetan, Kana voicing marks, Hebrew presentation forms,
///   Arabic hamza carriers: zero divergences.
///
/// ## Cost
///
/// Roughly 3 µs per fold for an ASCII identifier and about 5 µs for a mixed
/// corpus, on a desktop VM, against 25 ns for [DefaultNormalizer]'s ASCII fast
/// path. The ratio looks alarming and the absolute number is what matters: one
/// fold happens per `TraciveQuery`, which is one per check, which is one
/// network round trip of tens of milliseconds. Folding 10 000 identifiers in a
/// bulk import costs about 30 ms in total.
class UnormNormalizer implements Normalizer {
  /// Creates the normalizer. `const`, stateless, safe to share.
  const UnormNormalizer();

  @override
  String nfc(String input) => unorm.nfc(input);
}
