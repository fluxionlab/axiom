=== Cycle 6 Runtime Independent Review — check_q08_contracts.mjs:runReadmeCell Qualification ===
Date: 2026-12-09
Snapshot: docs/axiom-facade-and-parity/evidence/snapshots/review-c6/

1. Independent Reproduction of Frozen Script CLI Defect (isolated copy /tmp/axiom-q08-review-c6):
   Command: moon test --target native ./src/README.mbt.md
   Result:
     Error: failed to run test for target Native
     Caused by:
       Cannot find package to build based on input path `/private/tmp/axiom-q08-review-c6`.
       Hint: The provided path `/private/tmp/axiom-q08-review-c6` is inside the root directory of module `fluxionlab/axiom` at `/private/tmp/axiom-q08-review-c6`, but the directory itself does not contain `moon.pkg` or `moon.pkg.json`, so it is not a package.
   Command: moon test --target js ./src/README.mbt.md
   Result: Same MoonBit 1.0 symlink realpath canonicalization error on Js target.
   Root cause: REQ-07 / D-07 / G6 require `src/README.mbt.md -> ../README.mbt.md` (with `moon.mod` `source = "src"`). Passing `./src/README.mbt.md` directly to `moon test` resolves the symlink to repo root where no `moon.pkg` exists. By contrast, d0 experiment `E-02` (`evidence/d0/e01_e02_facade_readme_exp.txt`) verified discovery via `moon test --outline ./src` and execution via built blackbox test artifacts (`axiom.blackbox_test.exe` / `axiom.blackbox_test.js` with `README.mbt.md:<idx>-<idx+1>`).

2. Replacement Implementation Qualification (isolated copy /tmp/axiom-q08-review-qual):
   Replacement protocol in `runReadmeCell`:
   - Require `G6 === PASS` (dual symlinks, >=5 pure `@axiom` `mbt check` blocks, 0 non-check fences).
   - For BOTH `native` and `js`:
     (a) `moon test --target <target> --outline ./src` -> extract all `README.mbt.md:<line> index=<idx>` entries; require `uniqueIndices.length === g6.declaredTestsInFences` (> 0), else `UNKNOWN`.
     (b) `moon test --target <target> --build-only ./src` -> verify artifact exists (`_build/native/debug/test/axiom.blackbox_test.exe` or `_build/js/debug/test/axiom.blackbox_test.js`), else `UNKNOWN`.
     (c) Run ONLY discovered README indices (`README.mbt.md:<idx>-<idx+1>` joined by `/`).
     (d) Parse every `----- BEGIN MOON TEST RESULT -----` JSON block; require exit status 0, zero malformed JSON, exact 1:1 `type==="result" && file==="README.mbt.md"` coverage of every discovered index (missing/duplicate -> `UNKNOWN`), and exact `message === ""` for every single index (any non-empty failure message -> `FAIL`). Note: direct test binaries exit 0 on assertion failure and report failure via non-empty `message`, so strict per-index JSON inspection is mandatory (naive `includes('"message":""')` would false-pass when index 0 passes and index 4 fails).

   Qualification Matrix Results (6/6 expected):
   - [POS-valid-5-blocks]    R1.status=PASS detail=native:5/5(60ms), js:5/5(222ms)
   - [NEG-sync-assert-fail]  R1.status=FAIL detail=README.mbt.md native test index=0 failed: @EXPECT_FAILED ... expect="9.9.9", actual="0.1.0"
   - [NEG-async-assert-fail] R1.status=FAIL detail=README.mbt.md native test index=4 failed: src/README.mbt.md:672 ... FAILED: `Some(Text("USD")) != Some(Text("GBP"))`
   - [NEG-compile-error]     R1.status=FAIL detail=README.mbt.md build failed on native: Error: [4021] Value nonexistent_readme_fn not found in package `axiom`.
   - [NEG-missing-symlink]   R1.status=FAIL detail=Gate G6 not PASS: src/README.mbt.md must be a symlink pointing to ../README.mbt.md ...
   - [POS-restored]          exit=0 R1.status=PASS detail=native:5/5(61ms), js:5/5(224ms)

   Temp directories `/tmp/axiom-q08-review-c6` and `/tmp/axiom-q08-review-qual` cleaned up.
