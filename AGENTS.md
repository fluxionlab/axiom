# AGENTS.md

Authoritative engineering rules and quick commands for AI agents working in `fluxionlab/axiom`.
Full architecture boundaries, package responsibilities, SQL/transaction invariants, and reference paths live in [docs/agent-project-profile.md](docs/agent-project-profile.md) and the Axiom v2 architectural specifications under `docs/architecture/` ([interaqt-mesh-practice-review.md](docs/architecture/interaqt-mesh-practice-review.md), [axiom-v2-architectural-decisions.md](docs/architecture/axiom-v2-architectural-decisions.md), [compiler-backward-inference-and-annotations.md](docs/architecture/compiler-backward-inference-and-annotations.md)).

## Toolchain & Environment

Always prepend the MoonBit, Node 26, and Homebrew `libpq` paths in shell sessions:

```bash
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
```

- **MoonBit 1.0**: `moon 0.1.20261126` / `moonc v1.0.0-rc1` (`moon.mod` + `moon.pkg` DSL; never create legacy `moon.mod.json` or `moon.pkg.json`).
- **Targets**:
  - Full engine (`src/**`): `--target native` (links macOS system `-lsqlite3` and Homebrew `libpq`) and `--target js` (Node 26 built-in `node:sqlite` + `pg` via `@js_async.Promise::wait`).
  - Pure FFI-free declaration/AST packages (`src/core`, `src/sql` if present): also `--target wasm-gc`.
- **Full CI Gate**:
  ```bash
  bash scripts/ci.sh
  ```

## Defects & Capability Issues

Every defect or capability issue follows the escaped-defect protocol in [.agents/skills/escaped-defect/SKILL.md](.agents/skills/escaped-defect/SKILL.md): root cause first with no workarounds, red-first proof via `bash scripts/escape-proof.sh <pkg> <pre-fix-ref> [test-filter]`, and a ledger entry under [docs/escaped-defects/](docs/escaped-defects/README.md) (decision tier excepted).

## Critical Safety & Architecture Non-Negotiables

1. **Isolated Test PostgreSQL (`127.0.0.1:55439`) — Never Touch Host Port `5432` or Non-Axiom Containers**:
   - `bash scripts/ensure-deps.sh` automatically brings up the dedicated `axiom-pg-test` Docker container on `127.0.0.1:55439` (`user=axiom`, `password=axiom`, `db=axiom_default`).
   - Tests that need a fresh PostgreSQL database MUST connect to `AXIOM_PG_URL` (`postgresql://axiom:axiom@127.0.0.1:55439/axiom_default`), allocate an isolated database prefixed with `axiom_test_<worktree_hash>_<suite>_<seq>`, and drop only databases matching `^axiom_test_` that they created. Never connect to or drop databases on `127.0.0.1:5432` or any `iris-wt-*` container.
2. **Read-Only External Repositories**:
   - `/Users/camus/Work/interqat/interaqt` (`interaqt` v4.13.0 TypeScript reference), `/Users/camus/Work/medeo/mesh-wt/main` (`Mesh` production domain reference), and sibling `/Users/camus/Work/fluxionlab/*` repositories are strictly **read-only**.
   - `fluxionlab/axiom` has **zero dependency** on `fluxionlab/delta` or `fluxionlab/facet`.
3. **Pure Declarative Immutable Open Schemas (No Global Mutable Registry or Import Monkey-Patching)**:
   - Never replicate TypeScript `Klass.instances` global mutable static arrays or cross-module runtime property mutation. All `Entity`, `Property`, `Relation`, `RealDictionary`, `EventSource`, `Interaction`, `ComputationBinding`, `PolicyBinding`, `ExternalProcessSpec`, and semantic annotations are immutable MoonBit values compiled explicitly via `Schema::compile` (or `Schema::new`).
4. **Perceus Reference-Counting Discipline on Native**:
   - MoonBit `--target native` uses Perceus reference counting without a cycle collector. Never create reference cycles across `struct`, `enum`, `Ref`, or captured closures; represent graphs (such as `CompiledSchemaPlan`, `EntityToTableMap`, and `ComputationSourceMap`) using arena arrays and integer/string IDs.
5. **Core Axiom v2 Semantic Contracts**:
   - Unidirectional data flow & closed-world compilation: `Interaction → Event → Computation → Data`, optimized by `CompiledSchemaPlan` backward inference (`Auto` unsubscribed `Get` runs zero-write `ReadOnlyQuery`, while subscribed/audited `Get` automatically persists events; `Protected` interactions enforce conjunctive `AND` policies and fail-closed checks under `Schema::compile`).
   - `UniqueConstraint` / `CheckConstraint` (integrity guards: conflicts return typed violation error and roll back) vs `Entity.identity` (natural-key set-semantic observe: concurrent duplicate inserts converge via `ON CONFLICT DO NOTHING` + re-select).
   - `Controller.dispatch` executes using its statically inferred isolation (`ReadOnly` / `ReadCommitted` / `Serializable`); durable `_Outbox_` and `_ScheduledTrigger_` entries commit atomically inside the same SQL transaction (with fenced `settle_external_process`), while in-memory `postCommit` and `RecordMutationSideEffect` remain strictly post-commit with explicit `rerun_post_commit` / `rerun_create_mutation_side_effects`.
   - Interface hygiene: run `moon info && moon fmt` and inspect `pkg.generated.mbti` diffs (verifying zero native vs js divergence via `bash scripts/ci.sh`) before committing.
