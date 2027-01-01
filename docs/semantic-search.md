# Search by Meaning experiment

Enable **Settings → Capture → Search by Meaning**. The shelf shows keyword results immediately. Once the English query vector is ready, up to five additional results follow exact, partial and fuzzy hits. They must match the current pinboard, app and type filters and have cosine similarity of at least 0.50. Queries need a letter and 3–256 UTF-8 bytes after removing filters. The Add Clips dialog has no independent semantic query worker.

Fold uses Apple's Natural Language English sentence embedding on a serial worker. It never requests assets. Apple Intelligence and a generative model are unnecessary. A missing model leaves keyword search available and shows a note in Capture. Topic labels in the preview use the nearest of eight fixed topic descriptions above a 0.55 similarity threshold. They are suggestions and can be wrong.

## Privacy and scope

- Off by default. The preference key is omitted when false. No change to history files, encryption, or the existing protected metadata search when off.
- With the experiment enabled, nonempty searches exclude private clips, including searches by source or private category. An empty field still shows normal masked history. A reveal grant never makes a clip eligible.
- Only the first 500 history rows are considered. Each public text or link preview, or enabled public image OCR result, contributes at most 512 input bytes. Files, code, colors, thumbnails, payloads and custom names never feed the model.
- The in-memory index is reconciled on each history change. Protection, deletion, replacement and OCR changes invalidate affected entries. Switching off cancels pending work and drops the index, labels, worker and query vector. An Apple call already executing may finish, but canceled results cannot be installed. There is no persistent semantic cache or secure-memory-erasure guarantee.
- Fold depends on its existing private classification. Undetected sensitive text in a public clip can still be processed locally.

## Offline measurement

Run `FOLD_BENCHMARK=1 swift test -c release --filter SemanticBenchmarkTests` on a Mac with the English asset. Missing vectors fail the requested measurement. The regular test suite leaves the measurement disabled.

Each line of [search.tsv](../Benchmarks/search.tsv) contains a query and two judged relevant clips separated by pipes. Four templates per [background subject](../Benchmarks/background.txt) add 160 distractors, including links represented as plain text. The fixed reverse order puts distractors first. The first 40 queries include many literal matches. The final ten emphasize paraphrases. The 0.50 cutoff was selected during development after trying 0.55 on the first 40 queries. This is a development set, with no claim of generalization to real histories.

One release XCTest run on Apple M5 Max, macOS 27.3.1, 260 clips, 50 queries. Recall averages the fraction of the two judged clips retrieved in the first five. MRR averages the reciprocal rank of the first judged hit, with zero for a miss. Query times are nearest-rank percentiles of one pass per method and exclude rendering and initial indexing.

| Method | Recall@5 | MRR | p50 ms | p95 ms |
| --- | ---: | ---: | ---: | ---: |
| Keyword | 0.370 | 0.740 | 0.316 | 0.350 |
| Keyword plus meaning | 0.510 | 0.827 | 1.674 | 1.876 |

Keyword indexing took 0.37 ms. Additional semantic indexing took 606.65 ms including model loading, topic vectors and classification. The topic decision averaged 0.00077 ms per existing vector over 100 passes. End-to-end indexing averaged 2.33 ms per clip. 39 of 260 clips received labels. Peak process RSS rose from 21.16 to 57.44 MiB (+36.28 MiB). These are XCTest high-water marks including framework allocations, not retained index sizes.

For size, build each revision using `build_bundle` in [package.sh](../script/package.sh), sign ad hoc and sum regular file lengths excluding symlinks inside the universal app. The baseline at `4042c3d` measured 11,355,626 bytes. The experiment measured 11,475,098 bytes, a gain of 119,472 bytes (1.05%). No model ships inside the app.

A local isolated launch with a disposable library and named pasteboard returned no hits for “railway schedule” until Search by Meaning was enabled. It then found “Train timetable for the weekend express” and removed it on opt-out.
