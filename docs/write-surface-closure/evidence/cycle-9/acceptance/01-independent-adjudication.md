# 第 9 圈验收者的独立裁定（读工作者「归类」「依据」两栏之前写下）

锚定偏离：写本文件之前，验收者已读过验收记录末尾的工作者提案（验收者必读）。提案没有复述依据，但给出了两组的行号、driver 组「HX-044–HX-049 一个、HX-042 一个、HX-043 一个」的判断划分，并在第 5 条指出 `:203`、`:206` 的覆盖问题。下列裁定与枚举都来自验收者自己读的源码与运行的命令。

视图：在干净克隆（HEAD `0c6ef27`）上 `python3 -B docs/write-surface-closure/evidence/cycle-6/derive/gen_population.py docs/write-surface-closure/evidence/cycle-6/derive --view` 生成，374 行，五栏。下列判断只用视图五栏、源码与 `.mbti`。

## G1 组（19 行）

所读源码：`src/runtime/controller.mbt:4597`、`:4663`、`:4828`、`:4871`、`:4937`、`:4996`；`src/runtime/business_transaction.mbt:681`、`:749`、`:821`、`:908`、`:970`、`:1038`、`:1104`、`:1435`、`:1466`；`src/runtime/audit.mbt:168`、`:197`；`src/facade.mbt:714`、`:726`。

每个方法的实体名或关系名、列与取值都由调用方的实参给出；方法体只做 `derived_guard.check_*`（拒绝派生列、派生实体），作用域上另有 `assert_usable` / `assert_active`。写集（哪个实体、哪些列、哪种变更）不由任何 schema 声明决定，按 P-1 口径 (a) 是不透明写。处置按 P-2 (a)、P-3 与 D-06：删除。

| 行 | 符号 | 裁定 | 本符号的增量 |
|---|---|---|---|
| TR-133 | `Controller::create_fact` | 本项关闭（删除） | 自开 `with_hooked_transaction`，`insert_entity_row_in_tx` 后传播 |
| TR-134 | `Controller::create_facts_batch` | 本项关闭（删除） | 批量形式 |
| TR-136 | `Controller::delete_fact` | 本项关闭（删除） | `check_delete` |
| TR-137 | `Controller::create_relation` | 本项关闭（删除） | `check_relation_write` |
| TR-138 | `Controller::update_relation` | 本项关闭（删除） | `check_relation_write` |
| TR-139 | `Controller::delete_relation` | 本项关闭（删除） | `check_relation_delete` |
| TR-102–TR-108 | `BusinessTransactionScope` 的七个直写 | 本项关闭（删除） | 接收者经 `Controller::run_in_business_transaction` 交给应用回调；在调用方的业务事务里写 |
| TR-109、TR-110 | `StorageTransactionScope::create_fact*` | 本项关闭（删除，作用域与 `run_in_storage_transaction` 随之删除，P-3） | 接收者经 `Controller::run_in_storage_transaction` 交出 |
| TR-098、TR-099 | `TransactionalAuditContext::create_fact*` | 本项关闭（删除写方法，回调保留为只读观察者，P-3 补充结论） | 接收者经 `register_transactional_audit_callback` 的回调交出；事件收集进局部数组后丢弃（H-4） |
| TR-002、TR-003 | `ManagedRuntime::create_fact*` | 本项关闭（随被转发者删除，REQ-02） | 方法体只有一行转发 `self.controller.create_fact*` |

## driver 组（8 行）

所读：`src/driver/pkg.generated.mbti:20–22`、`:85–160`。

| 行 | 符号 | 裁定 | 依据要点 |
|---|---|---|---|
| HX-044、HX-045、HX-046 | `PostgresDriver::open`、`SqliteDriver::open`、`SqliteDriver::open_memory` | 范围外并已登记（OOS-05） | 应用自己打开的 driver；P-4 补充结论一、P-14 (ii) |
| HX-047 | `trait DatabaseDriver::begin_transaction` | 范围外并已登记（OOS-05） | `pub(open)` trait，应用可自行实现；在自己持有的 driver 上开事务。经内核路径拿到内核 driver 的另有各自的行（`Controller::driver` HX-054、`read_replica_driver`、(c) 类钩子参数） |
| HX-048、HX-049 | `trait DatabaseDriver::commit`、`rollback` | 范围外并已登记（OOS-05） | 应用实现的 driver 在这两个方法里收到的事务连接来自它自己的 `begin_transaction` |
| HX-042 | `with_isolated_pg_db` | 范围外并已登记（OOS-05） | 回调收到的是一个新开的 `PostgresDriver`，能力不超过 `PostgresDriver::open`（HX-044） |
| HX-043 | `with_transaction` | 本项关闭（加能力参数、撤出根门面） | P-4 (a) 点名、补充结论一；D-03 |

## 覆盖问题（工作者提案第 5 条指出，验收者复核并扩大检索）

`BusinessTransactionScope::run_in_business_transaction`（`src/runtime/pkg.generated.mbti:203`）与 `BusinessTransactionScope::with_savepoint`（`:206`）的回调参数类型是 `async (Self)`，`Self` 即 `BusinessTransactionScope`（14 个句柄类型之一）。按 `population.md` 第 0 节「回调参数……含句柄」即为交出，但 `handout.py` 的 `classify_fn` 只按类型名匹配，不把 `Self` 解析为接收者类型，两行不在 `handout.tsv`、不在人口。用 `scripts/self_positions.py`（`03` 第 4 节）对 14 个类型的全部方法检索接收者之外的 `Self`：9 处，其中 7 处是 `-> Self` 的构造函数（在 `handout.tsv`），2 处即上述两行（不在）。
