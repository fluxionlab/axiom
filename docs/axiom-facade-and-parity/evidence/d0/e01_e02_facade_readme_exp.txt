=== E-01: moon info --target js divergence check ===
Finished. moon: ran 18 tasks, now up to date
=== E-01: moon check --deny-warn native / js / wasm-gc(core) ===
Finished. moon: ran 19 tasks, now up to date
Finished. moon: ran 19 tasks, now up to date
Finished. moon: ran 2 tasks, now up to date
=== E-02: README.mbt.md outline ===
  26. fluxionlab/axiom README.mbt.md:5 index=0 name="readme sync smoke"
  27. fluxionlab/axiom README.mbt.md:12 index=1 name="readme async facade smoke"
=== E-02: README.mbt.md native execution ===
./_build/native/debug/test/axiom.blackbox_test.exe README.mbt.md:0-1/README.mbt.md:1-2
[fluxionlab/axiom] test README.mbt.md:5 ("readme sync smoke") ok
[fluxionlab/axiom] test README.mbt.md:12 ("readme async facade smoke") ok
Total tests: 2, passed: 2, failed: 0.
=== E-02: README.mbt.md js execution ===
/Users/camus/.nvm/versions/node/v26.11.1/bin/node --enable-source-maps ./_build/js/debug/test/axiom.blackbox_test.js README.mbt.md:0-1/README.mbt.md:1-2
[fluxionlab/axiom] test README.mbt.md:5 ("readme sync smoke") ok
[fluxionlab/axiom] test README.mbt.md:12 ("readme async facade smoke") ok
Total tests: 2, passed: 2, failed: 0.
