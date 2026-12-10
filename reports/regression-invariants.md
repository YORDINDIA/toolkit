# Toolkit regression map and Base64 invariant

Baseline: `2699b282c89ad232706db0041c03846dff67383f`. GitHub's all-state pull/issue collections expose four merged PRs (#1–#4) and no standalone issues at this snapshot. The reachable main history has 20 commits, including squashes; it does not enumerate every internal bug or every review iteration. This is a coverage map of observable fixes, not an exhaustive bug census.

| History | Existing regression evidence | Next useful property / gap |
| --- | --- | --- |
| `374118e`: navigation breakpoint, palette focus trap, and picker shortcuts | `tests/e2e/shell-keyboard.spec.ts` probes 721/768/900 px, focus wrap/return, and shortcut scope | Generate viewport widths at every breakpoint ±1 and forward/reverse tab sequences; current named examples are not exhaustive. |
| `f6b285b`: export promises versus actual bytes, PDF passwords and tools with dead controls | `tests/e2e/export-*-bytes.spec.ts`, `tests/e2e/p4h-controls.spec.ts`, `src/features/pdf/helpers/encrypt.verify.test.ts` | Assert an export's declared format, signature, and independently decoded content agree across transformed input classes. Format-bearing catalog validation alone cannot prove bytes. |
| `dccc3b3`: erase stored file bodies but retain allowed metadata; unknown route handling | `tests/core/file-body-migration.test.ts`, `tests/core/storage-round2.test.ts`, `tests/e2e/p5-round2-erase.spec.ts`, `tests/e2e/not-found-and-assets.spec.ts` | Model fault/retry sequences and every cache/IndexedDB transaction cut point. Existing independent examples already cover multiple failure modes; add generated interleavings rather than duplicate them. |
| `9befaf0`: failed DB opens poison retries, stale object URLs, video export shape | `tests/core/storage-retry.test.ts`, `tests/e2e/object-url-lifecycle.spec.ts`, `tests/e2e/p7-media.spec.ts`, `tests/e2e/title-sync.spec.ts` | Generate one/many frame sizes and assert the decoded frame pixels/order match standalone first-frame export; model URL creation/replacement/unmount with one revoke per released URL. |
| #1 / #2: deploy host/path migration; #2 also cache failures, localized links and reduced motion | `tests/core/service-worker-cache.test.ts`, `tests/e2e/offline.spec.ts`, `src/core/routes.test.ts`, `tests/e2e/motion-and-rtl.spec.ts`; catalog validation enforces icon completeness | Simulate independent cache opening/match/put failures and success/failure schedules for both online and offline routes. Verify HTTP host/redirect behavior at deployment; repo tests are not live proof. |
| #3: shared web/native text semantics, including Swift's ECMAScript whitespace correction (BOM accepted, NEL rejected) | `native/contracts/text-tools.v1.json`, Apple `LocalToolTests.swift`, Kotlin `EngineTest.kt` and `checks/run-contracts.py`, `native/docs/check-vectors.mjs` | Web previously did not execute the option-aware native fixture; the new test runs the Base64 rows via both real registry presets and generalizes the whitespace/round-trip checks. Full byte-for-byte native parity is unproven. |
| #4: stable crawlable guides, no stale guide when changing routes/locales | `tests/e2e/editorial-guides.spec.ts` covers no-JS content/link visibility and client navigation | Compare the selected guide and resolved targets across every route/locale pair in build outputs. Keep live deploy smoke separate. |

**Suggested next order:** storage/erase state machine (privacy and irreversible data handling), then export consistency (user files), then the service-worker and route/keyboard matrices. Prefer small generated properties right next to each future bug fix, and record the bug/commit plus a mutation or pre-fix reproduction. Existing scenario tests still cover useful UI behavior.

## Base64: invariant and proof

Let `S` be a finite string of Unicode scalar values whose first scalar is not U+FEFF (or the empty string). Let `n` be the length of its UTF-8 byte sequence. The equation `decode(encode(S)) = S` holds for the text engines **when their size guards admit both input and encoded output**, for canonical standard Base64 and the encoder's optional `data:text/plain;base64,` wrapper. Assume the platform UTF-8 and Base64 primitives implement the corresponding standard algorithms and no run is cancelled. This is a proof of the composed algorithm under those assumptions, not verification of platform libraries.

1. Partition the UTF-8 sequence into complete three-byte blocks and a zero-, one-, or two-byte suffix. For each complete block, write its 24 bits in order and cut them at positions 6, 12 and 18. Four alphabet indices encode those four disjoint bit fields. Inversion looks up the indices and concatenates the four fields, reconstructing exactly the original 24 bits.
2. A one-byte suffix has 8 significant bits plus 4 zero bits and two padding characters. A two-byte suffix has 16 significant bits plus 2 zero bits and one padding character. Removing the padding and synthetic low bits reconstructs exactly the original suffix. There is no suffix when the byte count is divisible by three. Induction on the number of complete blocks, followed by this suffix case split, proves the byte identity for every finite byte sequence. It also proves output length `4 * ceil(n / 3)` and the exact padding count `(3 - (n mod 3)) mod 3`.
3. The optional fixed prefix is removed before the payload is decoded. The canonical alphabet contains no ECMAScript whitespace; inserting any finite number of those characters into the payload and stripping them before decoding recovers that payload exactly (provided input limits still permit it).
4. UTF-8 encoding is reversible on Unicode scalar strings: the initial byte class uniquely determines each scalar's width, and the continuation bytes recover its remaining bits. Valid input has no decoding errors; the first-scalar condition ensures there is no BOM for the decoder to consume. No Unicode normalization is needed: e.g. precomposed `é` and decomposed `e + ◌́` each survive unchanged.

The tests sample scalars, use an independent Node Buffer encoding oracle, and enumerate all 25 ECMAScript whitespace characters at every payload position of empty and selected zero/one/two-padding and multiquartet cases. They guard the implementation against changes; those finite samples do not establish the proof.

### Counterexamples and boundaries

- Leading U+FEFF is intentionally consumed once by the text decoder. A double leading BOM loses one per round trip, so the codec is neither universally lossless nor an idempotent normalization on all strings. An interior U+FEFF in the decoded text survives.
- The web encoder replaces lone UTF-16 surrogates and the decoders replace invalid UTF-8. Neither contract is binary-file round trip. The web decoder accepts noncanonical `YR==` for the same byte as canonical `YQ==`, so `encode(decode(x)) = x` is not a property of every accepted Base64 input.
- Platform caps are checked on the inputs to their respective operations. The Android encoder's 65,536 UTF-16 code-unit cap accepts 49,153 ASCII characters, which produce 65,540 Base64 characters, above the decoder cap. The Apple encoder's 262,144 UTF-8 byte cap accepts 196,609 ASCII characters, which produce 262,148 Base64 characters, above its decoder cap. These are counterexamples derived from the source guards plus the proven length formula. The Data URL prefix adds another 23 characters. This patch does not change platform limits or claim UI/download coverage.

## Loader consolidation and diff invariants

The migration replaces 113 modules whose entire implementation was a literal dispatch
`(input, context) => runFamily(id, input, context)`. The grouped loader constructs that
same closure from the explicit family and ID declaration. For any input and context,
the old and new closure call the same function with the same three values, so they
have the same result, rejection, progress, and cancellation behavior. Loading the
family remains lazy, and the loader shares the resolved implementation across callers.
The generator rejects duplicate aliases and collisions with dedicated modules.
Modules directly imported by existing tests are not removed. The loader IDs, original
main-thread set, surface IDs, and public registry are separate checks.

The line diff emits a matching prefix before allocating its dynamic-programming
matrix. This preserves the old alignment: on an equal pair, the old backtracker is
forced to emit that pair and advance both sides, independent of any later tie. After
the prefix, the matrix is the same suffix subproblem with the original remove-first
tie rule. Induction on the remaining length yields the same ordered alignment.
Trimming a common suffix is not equivalent: for left `a` and right `b, a, a`, the
old backtrack aligns the first available `a`, not the trailing occurrence.
14,400 bounded document pairs, including repeated and blank lines and mixed LF/CRLF,
are checked against an independent full-matrix implementation; the edit and export
browser tests cover original display bytes and positions.

## Measured performance (local, not live)

Compared with the baseline above, warm Chromium edit-to-result for a late edit in
1,001 lines fell from **25.5 ms to 10.8 ms** (20 samples per build, about 2.4×).
The synthetic text engine's 50,000 distinct adjacent repeats case fell from
**3,975 ms to 42.1 ms** (7 samples per build, about 94×). Neither number is
whole-site startup performance. Early/disjoint diff inputs do not share the same
speedup; the original line-pair limits remain enforced.

To rerun the engine benchmark with Node 24, install dependencies in both this checkout
and a clean worktree at the baseline commit, then run
`node --expose-gc scripts/benchmark-text.mjs /path/to/baseline`.
The script checks complete output equality before timing, alternates order and
reports medians and p90s. The alias-only Vite manifest comparison removed 113 JS
chunks (546 to 433); it changed the gzip size of the entry's static dependency tree
from about 399 kB to 396 kB. This is a build metric, not a measured live time gain.
