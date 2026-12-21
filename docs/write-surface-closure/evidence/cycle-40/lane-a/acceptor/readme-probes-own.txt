== P0 unmodified
Total tests: 7, passed: 7, failed: 0.
== P1 C2-01 identity removed
-    identity=Some(@axiom.EntityIdentity::new("ws_slug", ["slug"])),
-    check_constraints=[
+        check_constraints=[
[fluxionlab/axiom] test README.mbt.md:56 ("readme: open schema modules, decimal check constraint, and relational IVM") failed: src/README.mbt.md:276:3-276:31@fluxionlab/axiom FAILED: `2 != 1`
Total tests: 7, passed: 6, failed: 1.
== P2 C2-01 check constraint removed
-    check_constraints=[
-      @axiom.CheckConstraint::new(
-        "ws_credit_non_negative",
-        @axiom.ScalarExpr::gte(
-          @axiom.ScalarExpr::col("credit_balance"),
-          @axiom.ScalarExpr::int(0L),
[fluxionlab/axiom] test README.mbt.md:56 ("readme: open schema modules, decimal check constraint, and relational IVM") failed: src/README.mbt.md:291:3-291:28@fluxionlab/axiom FAILED: `false` is not true
Total tests: 7, passed: 6, failed: 1.
== P3 C2-02 blob threshold raised
-      storage_mode=@axiom.StorageMode::ExternalBlobRef(max_inline_bytes=32),
+      storage_mode=@axiom.StorageMode::ExternalBlobRef(max_inline_bytes=100000),
[fluxionlab/axiom] test README.mbt.md:377 ("readme: backward inference, replica routing, secret redaction, blob offload, and PII erasure") failed: src/README.mbt.md:484:3-484:37@fluxionlab/axiom FAILED: `false` is not true
Total tests: 7, passed: 6, failed: 1.
== P4 C2-06 event ids
+  inspect(ctrl.find_records(@axiom.interaction_event_entity_name).map(fn(r) { r.id().unwrap() }), content="PROBE")
[fluxionlab/axiom] test README.mbt.md:1369 ("readme: application-supplied record ids") failed
expect test failed at /private/tmp/claude-501/s/189661908435/scratchpad/c40a-acceptor/w/src/README.mbt.md:1405:3-1405:115
Total tests: 7, passed: 6, failed: 1.
