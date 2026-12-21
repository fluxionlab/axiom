## 1. C2-01a: the second CreateWorkspace dispatch with the same slug (converged by Entity.identity) carries no
##    Workspace mutation, so its created record is not observable from the DispatchResult
 273 │   println("PROBE second-dispatch Workspace mutations=\{second.final_records("Workspace").length()} latest_record_is_none=\{second.latest_record("Workspace") is None} first_id=\{ws1.id()}")
PROBE second-dispatch Workspace mutations=0 latest_record_is_none=true first_id=Some(rec_2)
Total tests: 1, passed: 1, failed: 0.
## 2. C2-06b: ids drawn from the shared sequence (event rows and the automatic Invoice id)
PROBE event id=rec_1 interaction=CreateInvoice
PROBE event id=rec_2 interaction=CreateInvoice
PROBE automatic invoice id=rec_3
Total tests: 1, passed: 1, failed: 0.
## 3. C2-05a: the _InteractionEvent_ row of CreateStudioOwner does not hold the raw signing_key (payload item Secret)
PROBE event interaction=CreateStudioOwner raw_key_in_any_text_column=false payload_json={"display_name":"Northlight Studio"}
Total tests: 1, passed: 1, failed: 0.
## 4. negative control C2-01a: without Entity.identity on Workspace the convergence assertion fails
[fluxionlab/axiom] test README.mbt.md:56 ("readme: open schema modules, decimal check constraint, and relational IVM") failed: src/README.mbt.md:277:3-277:31@fluxionlab/axiom FAILED: `2 != 1`
Total tests: 1, passed: 0, failed: 1.
## 5. negative control C2-01b: without the CheckConstraint the negative-credit dispatch succeeds and the assertion fails
[fluxionlab/axiom] test README.mbt.md:56 ("readme: open schema modules, decimal check constraint, and relational IVM") failed: src/README.mbt.md:292:3-292:28@fluxionlab/axiom FAILED: `false` is not true
Total tests: 1, passed: 0, failed: 1.
## 6. negative control C2-02a: with a large inline limit the seeded document is not offloaded and the blob assertion fails
[fluxionlab/axiom] test README.mbt.md:377 ("readme: backward inference, replica routing, secret redaction, blob offload, and PII erasure") failed: src/README.mbt.md:484:3-484:37@fluxionlab/axiom FAILED: `false` is not true
Total tests: 1, passed: 0, failed: 1.
## 7. restored: all README tests
Total tests: 7, passed: 7, failed: 0.
