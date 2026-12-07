# AGENTS.md

Authoritative engineering rules and quick commands for AI agents working in `fluxionlab/axiom`.
Full architecture boundaries, package responsibilities, SQL/transaction invariants, and reference paths live in [docs/agent-project-profile.md](docs/agent-project-profile.md).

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

## Critical Safety & Architecture Non-Negotiables

1. **Isolated Test PostgreSQL (`127.0.0.1:55439`) — Never Touch Host Port `5432` or Non-Axiom Containers**:
   - `bash scripts/ensure-deps.sh` automatically brings up the dedicated `axiom-pg-test` Docker container on `127.0.0.1:55439` (`user=axiom`, `password=axiom`, `db=axiom_default`).
   - Tests that need a fresh PostgreSQL database MUST connect to `AXIOM_PG_URL` (`postgresql://axiom:axiom@127.0.0.1:55439/axiom_default`), allocate an isolated database prefixed with `axiom_test_<worktree_hash>_<suite>_<seq>`, and drop only databases matching `^axiom_test_` that they created. Never connect to or drop databases on `127.0.0.1:5432` or any `iris-wt-*` container.
2. **Read-Only External Repositories**:
   - `/Users/camus/Work/interqat/interaqt` (`interaqt` v4.13.0 TypeScript reference) and sibling `/Users/camus/Work/fluxionlab/*` repositories are strictly **read-only**.
   - `fluxionlab/axiom` has **zero dependency** on `fluxionlab/delta` or `fluxionlab/facet`.
3. **Pure Declarative Immutable Schemas (No Global Mutable Registry)**:
   - Never replicate TypeScript `Klass.instances` global mutable static arrays. All `Entity`, `Property`, `Relation`, `RealDictionary`, `EventSource`, `Interaction`, `Activity`, and `Computation` definitions are immutable MoonBit values assembled explicitly into a `Schema` / `ControllerConfig`.
4. **Perceus Reference-Counting Discipline on Native**:
   - MoonBit `--target native` uses Perceus reference counting without a cycle collector. Never create reference cycles across `struct`, `enum`, `Ref`, or captured closures; represent graphs (such as `EntityToTableMap`, `ComputationSourceMap`, and `ActivityCall`) using arena arrays and integer/string IDs.
5. **Core `interaqt` Semantic Contracts**:
   - Unidirectional data flow: `Interaction → Event → Computation → Data`. Fact writes happen inside `Interaction` actions or explicit storage bootstrap; derived properties/entities/relations are owned exclusively by `Computation`.
   - `UniqueConstraint` (integrity guard: conflicts return typed violation error and roll back) vs `Entity.identity` (natural-key set-semantic observe: concurrent duplicate inserts converge via `ON CONFLICT DO NOTHING` + re-select).
   - `Controller.dispatch` runs inside a single retryable database transaction (`READ COMMITTED` / `SERIALIZABLE`), while `postCommit` and `RecordMutationSideEffect` run strictly after transaction commit with independent failure recording and explicit `rerunPostCommit` / `rerunCreateMutationSideEffects`.
   - Interface hygiene: run `moon info ./src && moon fmt ./src` and inspect `pkg.generated.mbti` diffs before committing.
