# Storage erase and retry invariants

Scope: browser-local storage in Toolkit at base commit `2699b282c89ad232706db0041c03846dff67383f`. All added tests use fabricated names and values. They neither access real browser profiles nor attempt to recover user data.

## Historical fixes and existing regressions

- `485889b` stored optional file bodies; `dccc3b3` removed that feature, added migration and preserved metadata. Existing `file-body-migration.test.ts` covers failed read, failed clear/write, and reload retry; `storage-round2.test.ts` guards stripping under the storage key and not recreating a concurrently deleted row.
- `dccc3b3` also made erasure report failures, cover orphan file rows and synchronize clear-history results. Existing `file-body-migration.test.ts`, `storage-round2.test.ts` and `p5-round2-erase.spec.ts` cover selected failure-notice, partial-delete, orphan, stale-list, and cross-tab scenarios.
- `9befaf0` fixed cached failed/blocked IndexedDB opens. `storage-retry.test.ts` already covers failed opens, coalescing, and late arrival. Here, the new model varies transaction and draft-removal outcomes after a usable open.

## Full erase: independent model and proof

For a quiescent run, let P be the seven IndexedDB stores and the two representative invoice draft keys (one per supported prefix). Let S be the set of nonempty partitions before the operation, F the set whose erase fails, and U the unrelated keys. Each partition clear is atomic: successful operations leave it empty, aborts leave it unchanged, and the code attempts all partitions even if an earlier one failed. Each modeled operation changes only its partition. By induction on the attempted operations, the set of remaining targeted partitions is S ∩ F; the final reported success is equivalent to F being empty even if a failed partition was already empty; U is unchanged. A subsequent fault-free pass applies the same transition with F empty, proving convergence to empty and idempotence after the successful pass.

The tests exhaust all 512 fault subsets twice: failures before a request completes and failures after request success but before transaction commit. Each run starts with two synthetic records per IndexedDB store, one draft under each prefix, and three unrelated keys, followed by a fault-free retry. The independent oracle projects by set membership; it does not call the implementation or simulate its loop order. Additional generated cases exercise recent-file durable-only, mirror-only and divergent same-key values with and without read/delete aborts.

This state proof is not a proof of IndexedDB, across-tab coordination, arbitrary asynchronous writes, power-loss persistence, or browser-storage failure semantics beyond the modeled aborts. Those boundaries need separate tests.

## Reproduced counterexample: recent-file clear misses its fallback mirror

On the pinned baseline, `addRecentFile` returns null if the persistent metadata put fails; `writeLocal` has already mirrored the new record. The failed row is neither durable nor listed. `clearRecentFiles` enumerates durable and listed IDs and therefore cannot see that mirrored row. It returns true, but a later failed IndexedDB read falls back to the still-present metadata. This is a data-lifecycle discrepancy with no file body required.

Successful history clear now also empties the file metadata mirror after the durable deletion pass. It performs no additional database operation, leaves unrelated stores untouched, and keeps the prior failure result when a required read or delete aborts. An IndexedDB request that succeeds and then aborts is still reported as a failure in the model. The existing behavior of not failing a completed clear solely because the recents list update failed is unchanged.


## Reproduced counterexample: preference abort prematurely seals the migration

With only the durable preference read aborted, the old migration treated fallback `{}` as a valid absent row, wrote the completion marker, and skipped retirement of the `keepFileCopies` key even after a healthy reload. At that point, the tested legacy file/PDF bodies were already gone. This is a retired-preference cleanup discrepancy, not evidence of retained file bodies.

The migration now distinguishes `null` (failed durable read) from `undefined` (successful missing row). On failure it does not publish the marker; on a missing row it publishes normally after the preceding cleanup succeeds. Ordinary preference fallback behavior elsewhere is unchanged.

The body projection is unchanged: both versions strip legacy blob fields under the stored row key, preserve metadata-only rows and listings, and clear the PDF blob store before the preference read. The only added early return is after these operations have finished. A healthy retry of the projection is idempotent on this quiescent model: removing the same field from an already stripped row and clearing the empty PDF store cannot change the surviving state. The focused tests verify that exact projection after a simulated post-request/precommit preference abort, after refill-free retry, and when the preference never existed.
