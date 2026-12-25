# 没有挂迁移引擎的启动接上另一个模型的库

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: runtime
lanes: wbtest, pg
status: closed
fix-commit: ce8a48d2
```

登记：`docs/write-surface-closure/write-surface-closure-review.md` 的 OOS-145。跟踪去向是该登记表，不另开 issue。

## Escaped defect

- 症状：库的清单属于另一个模型时，没有挂迁移钩子的 `Controller::setup` 照样接上：按自己的模型建表、重算，然后读写。
- 证据（测试输出，修复之前，SQLite）：`setup` 报成功，库里多了自己的表，字典里手工改过的值被重算盖掉。
- 层：runtime（`Controller::setup_with_mode`）。
- 根因：清单由迁移包读，运行时不依赖它，所以不看；挂了钩子才有人比。
- 最近的现有测试（路径）：`src/migration/between_two_versions_wbtest.mbt`，只看做到一半的迁移。
- 逃逸证明：该文件在提交 `0fb7602b` 上单独跑过，SQLite 与 PostgreSQL，native 与 js，全部通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有「启动时没有引擎」乘「清单是别的模型的」这一格。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/setup_without_the_engine_wbtest.mbt`，两库，3 条：三种 `setup` 方式 × 没有钩子、不看清单的钩子（放行与跳过各一）；拒绝之后库里一样不变，自己的模型照旧接得上；没有清单的照旧；引擎按另外的函数版本写的清单也拒绝。
- 现在的做法：清单的内容搬到新的包 `src/manifest`，写成 JSON 与算哈希的函数放在 `src/internal/manifest_json`，运行时与迁移都用它们。没有一个钩子说自己看清单（`SetupAcceptanceHook::reads_manifest`，默认否）时，`setup` 自己比哈希，不同就报 `RuntimeError::ManifestMismatch`，在建表之前。
- 类别普查（修复后）：启动的入口。

  | 入口 | 状态 |
  |---|---|
  | `Controller::setup`、`setup_with_mode`、`setup_on`、`ManagedRuntime::setup` | covered：同一个函数 |
  | 挂了迁移钩子的、`MigrationEngine::setup` | 原来就比，且认得相容的版本与函数版本 |
  | `ERStorage::setup` | 不比：只建缺的表与索引，补基线之前要用 |

- 持久化的旧数据：不改库。用引擎装过、平时不挂引擎启动的应用，换了 schema 之后会被拒绝，要先迁移。
- red-first 证明：取 PR 44 的头 `b9d1e26e` 那时的整份代码，只换上这一个测试文件（去掉用到新错误的一处）；SQLite，native 与 js 结果相同：3 条里 2 条断言失败，通过的一条是对照（没有清单的照旧）。修复之后，两种库、native 与 js 全部通过。PostgreSQL 那一半没有在旧代码上跑。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
