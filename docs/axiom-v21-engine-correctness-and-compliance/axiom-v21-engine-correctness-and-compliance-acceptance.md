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

- **目标步**：`M-01-S1`（对应条目 `REQ-01`、`REQ-02`、`REQ-03` 及风险 `R-03`；里程碑 `M-01` 保持 `开放`，待 `M-01-S2` 完成后标 `待审`）。
- **检查点提交**：`8ddf34d8ce271adaf3485de08e718276cabd1066`（分支 `axiom-v21-engine-correctness-and-compliance`）。
- **修改与新增文件清单**：
  - `scripts/ensure-pg.sh`
  - `src/storage/er_storage.mbt`
  - `src/storage/filtered_views.mbt`
  - `src/storage/v21_concurrency_row_lock_test.mbt`（新增）
  - `src/runtime/row_locking.mbt`（新增）
  - `src/runtime/controller.mbt`
  - `src/runtime/business_transaction.mbt`
  - `src/runtime/pkg.generated.mbti`
  - `src/runtime/v21_row_lock_and_lock_records_test.mbt`（新增）
  - `src/async_computations/v21_outbox_concurrency_test.mbt`（新增）
  - `src/facade.mbt`
  - `src/pkg.generated.mbti`
- **执行的验证命令与退出码**：
  - 修复前 `REQ-01` 基线探测（`docker inspect` / `vector.control` / `CREATE EXTENSION vector`）：输出记录于 `evidence/cycle-1/req01_before_red.txt`（旧 `postgres:18` 容器缺失 `vector.control`）。
  - `bash scripts/ensure-pg.sh` + 隔离库扩展检查：退出 `0`（`evidence/cycle-1/req01_after_green.txt`）。
  - `moon test --target native ./src/migration/v2_modular_migration_contract_wbtest.mbt`（6/6，退出 `0`）与 `NODE_PATH="$PWD/node_modules" moon test --target js ./src/migration/v2_modular_migration_contract_wbtest.mbt`（6/6，退出 `0`）（`evidence/cycle-1/r03_42704_neg_control.txt`）。
  - 修复前 `REQ-02` 复现 `moon test --target native ./src/storage/v21_concurrency_row_lock_test.mbt`：失败（`1 != 0`，`evidence/cycle-1/req02_before_red.txt`）；修复后重跑 `native` 2/2、`js` 2/2，退出 `0`（`evidence/cycle-1/req02_after_green.txt`）。
  - 受影响包与接口卫生全量检查（`bash scripts/ensure-pg.sh`、`moon fmt --check`、`moon info --target js`、`moon check --deny-warn` 三目标、`src/core` `wasm-gc` 38/38、`native` 与 `js` 下 `./src/storage ./src/runtime ./src/async_computations ./src/migration` 各 207/207）：退出 `0`（`evidence/cycle-1/m01_s1_gate_suite.txt`）。
  - 测试名称规范化后复跑 `moon fmt --check`、`moon check --deny-warn --target native && moon check --deny-warn --target js` 及全部 3 个新增测试文件（`native` 6/6、`js` 6/6）：退出 `0`（`evidence/cycle-1/m01_s1_new_tests.txt`）。
- **进度量本步实测值**：剩余未闭合编号要求数 `8`（`REQ-01`、`REQ-02`、`REQ-03` 已提交实现与双库双目标测试，待验收者独立复验确认；`R-03` 已有双目标 `42704` 负控与正向扩展实证待验收者退休）。
- **实际投入**：活动墙钟约 19 分钟（含受影响 4 子包 `native` + `js` 全量回归约 1m39s）。
- **下一步 / 复评 / 换量请求**：建议验收者核验 `M-01-S1` 并退休 `R-03` 后，将 `next-step` 推进至 `M-01-S2`（`REQ-04`）。无复评或换量请求。
- **向主 agent 提过的问题及回答**：无。
