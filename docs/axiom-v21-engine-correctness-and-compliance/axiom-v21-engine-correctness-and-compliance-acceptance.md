# 验收记录：axiom-v21-engine-correctness-and-compliance

## 未闭合缺陷

无（立项刚通过，尚未进入实现期）。

## 根因与范围

无（立项阶段已闭合全部设计阻塞项 `B-01..B-03`，进入 `M-01` 竖切首步 `M-01-S1`）。

## 下一步要达成的结果

- **目标步**：`M-01-S1`（属于里程碑 `M-01`，覆盖 `REQ-01`、`REQ-02`、`REQ-03` 及风险 `R-03` 退休）。
- **须成立的不变量与验收判定标准**：
  1. **本地 `pgvector/pgvector:pg18` 容器升级与默认隔离（`REQ-01` & `R-03`）**：
     - `scripts/ensure-pg.sh` 仅使用本机已有镜像（零外网拉取，硬预算 `USD 0`），镜像选择优先 `pgvector/pgvector:pg18`；当运行中的 `127.0.0.1:55439` `axiom-pg-test` 缺少 `vector.control` 时自动重建为 `pgvector/pgvector:pg18`（绝不触碰宿主机 `5432`/`5433`/`55440` 或 `iris-wt-*` 容器）。
     - 新建 `axiom_test_*` 隔离库默认不预装 `vector` 扩展，既有未装扩展负控测试（`42704`）原样通过；按需执行 `CREATE EXTENSION IF NOT EXISTS vector` 后可真实使用 `vector` 扩展。
  2. **PostgreSQL `READ COMMITTED` 非盲更新与删除行锁及安全重验（`REQ-02`）**：
     - `ERStorage::update_in_tx_with_ledger` 非 `BlindSetUpdate` 分支在 PostgreSQL 下预查询获取 `RowLockMode::ForUpdate` 排他行锁，且后续 `UPDATE` 附带 `effective_match`（含视图过滤）条件重验，未命中行不发事件、不进入返回列表。
     - `ERStorage::delete_in_tx_with_ledger` 在 PostgreSQL 下 Phase 0 根预查询获取 `RowLockMode::ForUpdate`；Phase 3 仅在 `effective_match` 为纯本地标量谓词且不引用 Phase 2c 已置空根表外键列时附加条件重验；若已有连接表清理/外键置空/子级联删除副作用而根行实际删除数不足，必须抛出 `StorageError::Driver(@driver.DriverError::RetryableConflict(sqlstate=Some("40001"), ...))` 回滚重试，绝不留存半删除数据。
     - 并发双连接 `READ COMMITTED` 竞态回归测试（覆盖挂载 `_Outbox_`/`_ScheduledTrigger_` 或需 `old_record` 的 IVM 算子，含更新竞争与删除竞争、含关系谓词/级联子表删除）先红后绿且零 Lost Update。
  3. **行锁读取参数与无死锁拓扑有序批量锁 `lock_records`（`REQ-03`）**：
     - `ActionWriteContext` 与 `BusinessTransactionScope` 的 `find_one` / `find_records` 暴露向后兼容默认参数 `for_update? : Bool` 与 `lock_mode? : @storage.RowLockMode?`（`lock_mode` 优先，`for_update=true` 解析为 `ForUpdate`，SQLite 保持兼容忽略）。
     - 新增 `LockRecordTarget` 与 `lock_records(targets, lock_mode?)`，按 `(实体编译拓扑序号, record_id 字典序升序)` 自动排序去重加锁（含视图名解析至基表序号）；PostgreSQL 双连接乱序/反向顺序并发请求 `lock_records` 零 AB-BA 死锁，且 SQLite 与 PostgreSQL 双库 `native`/`js` 双目标均通过。
- **完成条件**：
  - 上述三项不变量均具备先红后绿双库（SQLite + 真实 PostgreSQL `127.0.0.1:55439`）与双目标（`native` + `js`）回归测试及证据（存放于 `evidence/cycle-1/`），无既有测试删减。
  - 风险 `R-03` 具备实证证据支持退休。
  - 通过 `moon fmt --check`、`moon info` 零 `.mbti` 分叉检查、受影响包双目标 `moon check --deny-warn` 与 `moon test`，并留下检查点提交与客观「工作者提案」（`M-01` 仍保持 `开放`，待 `M-01-S2` 完成后标 `待审`）。
- **下一圈可二元判定的预期（c=1）**：
  1. `bash scripts/ensure-pg.sh` 将 `axiom-pg-test` 升级至本地 `pgvector/pgvector:pg18`（含 `vector.control`），且 `v2_modular_migration_contract_wbtest` 未装扩展 `42704` 负控与新建 `CREATE EXTENSION IF NOT EXISTS vector` 正向测试同时通过（退休 `R-03`）。
  2. PostgreSQL `READ COMMITTED` 双连接并发测试在移除 `ForUpdate`/重验前稳定复现 Lost Update（先红），引入修复后在 `native` 与 `js` 双目标下零 Lost Update 且含关系谓词/级联删除的 `delete_in_tx` 零误拒、零半删（后绿）。
  3. PostgreSQL 双连接反向传入多实体 `lock_records` 压测在 `native` 与 `js` 双目标下零 AB-BA 死锁，且受影响子包（`storage` / `runtime` / `async_computations` / `migration`）双目标测试全部通过。
- **预计投入**：工作者 10–15 分钟，验收者 5–8 分钟。

## 门禁

- **当前应红（先红后绿复现目标）**：
  - 新增 PG `READ COMMITTED` 非盲 `update_in_tx` / `delete_in_tx` 双连接 Lost Update 回归测试（修复前复现双赢覆盖）。
  - 新增 `ensure-pg.sh` `vector.control` 就绪检测与 `CREATE EXTENSION IF NOT EXISTS vector` 正向测试（当前 `postgres:18` 容器缺失 `vector.control`）。
- **完成应绿**：
  - `bash scripts/ensure-pg.sh`
  - `moon fmt --check`
  - `moon check --deny-warn --target native && moon check --deny-warn --target js`
  - `moon test --target native ./src/storage ./src/runtime ./src/async_computations ./src/migration`
  - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/storage ./src/runtime ./src/async_computations ./src/migration`
- **不得退化**：
  - 既有全部 478 个测试零删减、零新增失败；尤其 `v2_modular_migration_contract_wbtest` 的 `42704` 负控与 `src/core` `wasm-gc` 38/38 测试。

## 工作者提案

（待 `M-01-S1` 工作者填写）
