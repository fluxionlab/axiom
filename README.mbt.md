# fluxionlab/axiom

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/fluxionlab/axiom/main/docs/brand/axiom-white.png">
  <img src="https://raw.githubusercontent.com/fluxionlab/axiom/main/docs/brand/axiom.png" alt="axiom logo" width="112" height="112">
</picture>

> **Declare invariants, not mutations.** Reactive entity-relation & transactional state engine in MoonBit 1.0, built for humans and AI agents.

`fluxionlab/axiom` compiles declarative `Entity`, `Relation`, `Property`, `Interaction`, `Activity`, and incremental `Computation` models directly into atomic SQL transactions across **SQLite** (`native` C-FFI `libsqlite3` & `js` `node:sqlite`) and **PostgreSQL** (`native` C-FFI `libpq` & `js` `pg`).

## Quick Check

```mbt check
///|
test {
  inspect(@axiom.version(), content="0.1.0")
}
```

## Development Gates

Run the full multi-target verification suite locally:

```bash
bash scripts/ci.sh
```

See [docs/agent-project-profile.md](docs/agent-project-profile.md) and [AGENTS.md](AGENTS.md) for architecture boundaries, SQL dialect contracts, transaction semantics, and multi-worktree PostgreSQL isolation rules.
