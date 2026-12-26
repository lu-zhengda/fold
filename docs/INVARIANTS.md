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
| Releases (#3, #9, #12, #13) | Exactly one release label plans a version. The image must be readable UDZO before signing and after signing. Direct creation failures exercise conversion. | `script/test-plan-release.sh`, `script/test-package.sh`, signed image and bundle checks in `script/verify.sh` |

Accessibility, authentication and paste destinations use test doubles in the deterministic tests. Actual Finder grants and the receiving app’s paste timing still need a Mac. The [Finder keyboard check](../README.md#finder-keyboard-check) covers the manual path.
