# Read an offloaded payload by descriptor without obtaining the blob store

```escaped-defect
issue: #23
tier: capability
mechanism: capability-gap
module: storage, runtime, facade
lanes: contract, pg
status: closed
fix-commit: a23bfa20f38507e205d87ea06c98a30c58dfb0c3
```

本条是写面关闭任务（`docs/write-surface-closure/`）里程碑 M-03 第 (3) 步的一项能力增强。该步给经内核对象取得大对象存储的三个访问器（`Controller::blob_store`、`ERStorage::blob_store`、`ERStorage::ensure_blob_store`）加了 `@kernel.Cap` 参数，模块之外不能再经它们拿到存储，也就不能再经存储的 `put`、`delete` 改动基础事实的载荷。内核自己不解引用描述符，所以加闸的同时需要一个只读入口，让模块之外仍能按描述符读到载荷。

- **设计说明。** 按该任务的价值判断 P-13，设计说明写在任务设计里，不发在 issue 上：设计 D-16 (iii)（只读入口的要求与「签名」五条）、D-20（选定的签名、语义、被否的选项与写进设计之前的试跑），见 `docs/write-surface-closure/write-surface-closure.md` 第 3 节。读取时不核对 `sha256` 与 `byte_length`，这一项登记为该任务评审账本的 OOS-17。
- **新增公开接口。**
  - storage：`pub(all) suberror ExternalBlobReadError { NotFound(uri~ : String); Store(StorageError) }`；`pub async fn ERStorage::read_external_blob(Self, ExternalBlobDescriptor) -> Bytes raise ExternalBlobReadError`。
  - runtime：`pub async fn Controller::read_external_blob(Self, @storage.ExternalBlobDescriptor) -> Bytes raise @storage.ExternalBlobReadError`，只转发前者。
  - facade：重导出 `ExternalBlobReadError`。
  - 三者都不要求 `@kernel.Cap`，不绑定存储，不交出存储。
- **兼容性。** 新增的三个符号是纯增量。同一提交里的加闸与删除（三个访问器加参数，`Controller::set_blob_store`、`ERStorage::set_blob_store` 删除）是该任务的写面关闭，不属于本条；它们的证明按该任务契约 1 B (2)(3) 与 A 类第 (3) 段，证据在 `docs/write-surface-closure/evidence/cycle-28/lane-a/`。
- **覆盖。**
  - `src/storage/external_blob_read_test.mbt`（SQLite + PostgreSQL，native / js）：内核自己卸载的文本列与字节列载荷读回原值并与存储的 `get` 一致；URI 不存在、未绑定存储时报 `NotFound`，读取不绑定存储；存储报错时包成 `Store`。
  - `src/runtime/external_blob_read_test.mbt`（SQLite + PostgreSQL，native / js）：经派发卸载、存储由内核自建时，`Controller::read_external_blob` 读回原值；setup 钩子参数里的 `ERStorage` 读到同样的字节；URI 不存在时报 `NotFound`。
  - 模块之外的对照：外部模块经只读入口读载荷、并按根门面的名字匹配错误变体，`moon check` 通过（同一证据目录的 `04-outsider-step.txt`，P1）。
- **文档。** 三个新符号都有文档注释。`README.mbt.md` 本步不改：该任务的契约 3 只允许可执行文档改写被关闭符号的调用行，README 的大对象示例读的是应用自己传入的存储，不涉及被关闭符号；对外文档的同步属该任务里程碑 M-07（REQ-08）。
