# State

The only file in `docs/plan` that Gemini edits. Fill one row per phase in step H.

| # | Version | PR | Verified commit | Merge commit | Release | Deviations |
|---|---|---|---|---|---|---|
| 0 | 1.7.2 | #2 | 7d766c8 | 2ea5fde | v1.7.2 | none |
| 1 | 1.8.0 | #3 | e646cd2 | 972751e | v1.8.0 | none |
| 2 | 1.9.0 | #4 | 344fe8c | 3cdafd2 | v1.9.0 | none |
| 3 | 1.10.0 | #5 | a54703f | 3abf804 | v1.10.0 | none |
| 4 | 1.11.0 | #6 | 2236dbc | 304627b | v1.11.0 | SubtitleBuilder preserves input segment order |
| 5 | 1.12.0 | #7 | 0918f4c | dc4cc75 | v1.12.0 | none |
| 6 | 1.13.0 | #8 | 2ac61c9 | f4e0c21 | v1.13.0 | none |
| 7 | 1.14.0 | #9 | d3f2347 | a5c6b8a | v1.14.0 | mix_far lost tied base (16/46, 41.3% vs 57.7% WER) |
| 8 | 1.15.0 | #10 | 01010e1 | 9fa9856 | v1.15.0 | none |
| 9 | 1.16.0 | #11 | e8607c5 | 8acf256 | v1.16.0 | none |
| 10 | 1.17.0 | #12 | ab68886 | b5a3e00 | v1.17.0 | none |
| 11 (fixes) | 1.17.1 | #13 | 9032885 | bbfd8f7 | v1.17.1 | Post-audit fixes for macOS 27 errors and TranscribeEval |

Audit 1 (after phase 1): passed
Final audit (after phase 10): passed (re-checked PR #13 / v1.17.1)
