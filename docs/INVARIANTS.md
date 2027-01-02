# Fold regression checks

Run `swift test --filter InvariantTests` for the bounded models. They enumerate pin, count and byte budgets, four-step queue sequences, and short fuzzy searches. Each model computes its expected result independently of the implementation. These checks cover finite inputs. They cannot prove arbitrary event sequences or predict when another application reads the pasteboard.

Use `FOLD_SMOKE_ISOLATED=1 ./script/verify.sh --launch` for the full local check with a disposable library and named pasteboard. CI also exercises the general pasteboard.

| History | What must stay true | Automated checks |
| --- | --- | --- |
| Capture and deduplication (#6, #8, #18) | A duplicate moves to the front with the latest formats. A missed revision makes Paste Previous unknown. A delayed write keeps its original deadline, exclusions and privacy restrictions. | `ClipboardTests`, `CaptureWorkflowTests`, launch smoke and checker self-test |
| History and pinboards (#14, #17) | Pins survive limits. Unpinning preserves the demoted block. Only lowering a count limit trims immediately. After clock rollback, capture order takes precedence over future timestamps. Undoing a pinned deletion preserves unrelated history. | `HistoryRetentionTests`, `ShelfWorkflowTests`, retention model |
| Private clips (#17) | Unreadable history stays untouched. Migration stages payloads before committing the index. A grant covers one payload and ends on lock. Search and previews cannot reuse protected content. | `PrivacyTests`, `CaptureWorkflowTests`, `GlassChromeTests`, launch smoke |
| Shelf and settings (#5, #7, #11, #16) | Focus, selection, hover and previews follow the current rows. The shelf works with the field editor active. Light and dark controls stay legible. Search respects field boundaries. | `ShelfBehaviorTests`, `ShelfWorkflowTests`, `MainMenuTests`, `GlassChromeTests`, `PanelSurfaceTests`, search model |
| Clip actions (#20) | Discover actions only for current public clips. Preserve JSON tokens, including duplicate keys. Skip formatted JSON over 20 MiB without rendering it during discovery. | `ClipTransformTests` |
| Paste Stack (#21, #22) | A shortcut requires opt-in. Each press reserves a particular slot, including duplicate clips. Clearing and refilling cannot retarget a held press. An unsuccessful insertion keeps its slot. | `PasteStackTests`, `PasteStackDelegateTests`, queue model |
| Universal build and launch (`8b48710`, `d88c6dc`, #5, #6) | Each architecture has its own build directory. Both slices target macOS 26. The bundled executable must register with the expected app identifier, capture into a disposable library, and shut down. | `script/verify-bundle.sh`, `script/launch-smoke.swift` |
| Releases (#3, #9, #12, #13) | Exactly one release label plans a version. The image must be readable UDZO before signing and after signing. Direct creation failures exercise conversion. | `script/test-plan-release.sh`, `script/test-package.sh`, signed image and bundle checks in `script/verify.sh` |

## Reproduce the edge cases

Run `swift test --filter <test name>` with any name below. The named pasteboard and synthetic clips keep these cases independent of personal clipboard history.

- `testPendingCopyHonorsInterveningOptOutWithoutAnotherPoll` samples an empty revision, changes a privacy setting twice, then completes the same write at 80 ms. The copy must stay excluded.
- `testHeldPressCannotConsumeAReplacementQueue` clears and refills the queue before the scheduled press runs. Only the explicitly selected replacement may be copied.
- `testClockRollbackNeverRecordsAnUnrelatedClipOrLeavesAStagedFile` starts with 100 future-dated entries at a limit of 100. Two new copies must occupy the two new queue slots and leave no unreferenced payloads.
- `testFuzzySearchFindsOverlappingStartsWithinTheGapLimit` searches for `abc` in `a---a-b-c`. The second `a` starts a valid match even though the first candidate expires.
- `testPrettyJSONExpansionIsBoundedDuringDiscoveryAndRestore` uses 256 nested arrays and 41,001 values. The input fits menu discovery, but indentation takes the result over the clipboard budget.
- `testLongClipNamesHaveBoundedLayoutAlternatives` keeps the full 1,001-word title as the first option and caps the total at 64. This checks the work directly without a machine-dependent timing threshold.

Accessibility, authentication and paste destinations use test doubles in the deterministic tests. Actual Finder grants and the receiving app’s paste timing still need a Mac. The [Finder keyboard check](CONTRIBUTING.md#finder-keyboard-check) covers the manual path.

## Restart and delivery boundaries

Run `swift test --filter RecoveryTests` for the disk and clipboard model. The model reopens the encrypted library after each of 64 capture attempts. It checks the retained IDs and order, sticky protection across equivalent copies, access without a grant, and one payload per live clip. Separate cases simulate a failed index replacement and an interrupted cleanup. These are filesystem states that a restart can encounter. They do not simulate hardware failure or power loss.

- Only one running copy of Fold can own a history directory. A second launch reports the conflict before migration or cleanup. Duplicate clip, payload or board IDs stop loading. Copying the same content again repairs a damaged payload while retaining the clip ID and pins.
- The stack order preference survives a restart. Queue slots, recording, Paste Previous and private grants are session state. A queued slot references a clip, so a later equivalent copy can update its formats.
- Paste Previous falls back to the shelf when a transformed value has no exact history entry for its source. Derived text that looks private gets the same clipboard marker and expiry as a private restore. Turning off image recognition also clears extracted text from pending Undo.
- A paused or excluded writer still gets the original 100 ms to finish an empty revision. Paste commands respect the same 500 ms read allowance after automatic insertion. Fold checks the written revision and the clip’s protection before posting. Opening a link or revealing a file dismisses the shelf without reactivating the previous paste destination.

macOS offers no atomic compare-and-replace for the pasteboard and no receipt for a posted paste. A writer can still intervene between the final check and the operation. A destination can read after the allowance. Copies replaced entirely between polls cannot be reconstructed.
