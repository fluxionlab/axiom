# 运行期复评 c51 · 取数与试跑

读的是任务分支顶端 `5728649`（产品代码与 `c91a715` 相同）。运行都在评审自己暂存子目录里这个提交的克隆上做，PostgreSQL 用隔离容器 `127.0.0.1:55439`。
提速研究占用隔离库期间，只跑单个测试文件，没有跑全量与 `ci.sh`。

## 1. (A) 有序序列的计数键

### 读码

- 键：`"__axiom_seq__:" + 序列名 + ":" + 作用域 JSON`，两处拼接：`src/computations/scoped_sequence.mbt:1817`、`src/migration/recompute_executor.mbt:4989`。
- 写入来源六处：
  1. 内建 handle 在自己的上下文里分配（`allocate_steps_in_tx_for_spec`，`scoped_sequence.mbt:2101`）；
  2. TR-070 `ScopedSequenceHandle::reserve_sequence_range_in_tx`，用调用方给的上下文；
  3. TR-071 `ScopedSequenceHandle::reserve_sequence_range`，用调用方给的 `ERStorage` 与 driver，自建不带属主的上下文；
  4. TR-072 `reserve_sequence_range`，规格整个由调用方给，自建不带属主的上下文；
  5. 迁移的播种 `seed_scoped_sequences_in_tx`；
  6. 任一计算经上下文的 `atomic_*_internal_state`（只核对 `__axiom_` 前缀）。
- 名字：`Schema` 校验时按标识符核对（`src/core/schema.mbt:2534`），所以声明过的名字里没有冒号，键对声明过的名字没有歧义；第 4 处的规格不经这项核对，名字可以是任意字符串。
- 唯一性：没有任何检查。`enforce_theorem_1_unique_owners` 只查绑定 id 与目标。
- 作用域为空的规格编译拒绝（`schema.mbt:2535` 起），handle 的工厂也拒绝；只有第 4 处能用它。
- 参考实现（`interaqt`，只读）的用法文档允许有意共用名字。axiom 的文档、README 与测试里都没有这种用法。

### 基线上的探针（`01-a-base-output.txt`，两库相同；探针在 `probes/`）

| 探针 | 结果 |
|---|---|
| 两条声明同名、规格相同 | 编译接受；1、2、3 交替 |
| 两条声明同名、各自从自己的旧行播种；`InvB` 已有 2 | 编译接受；`InvA` 得 1，`InvB` **又得 2** |
| 上一行的对照，名字不同 | `InvB` 得 3 |
| 同名、步长 1 与 10 | 编译接受；1、11、12 |
| 同名、作用域分别取 `tenant` 与 `region` | 编译接受；两个不相干的作用域共用一个计数器 |
| 应用的计算经 `atomic_increment_internal_state` 加 500 | 接受；声明的序列下一个号 502 |
| TR-072 步长 1000、初值 900；TR-071 步长 50；TR-070 在别的计算里步长 7000 | 都接受（第 42 圈 N8 重跑，结果相同） |

### 试改（`01-a-trial.diff`，只作参考）

1. 编译拒绝同名的第二条声明（`DuplicateName`）。
2. 计数键经一个编码函数：`__axiom_state__:<键族>:<属主长度>:<属主>:<子键>`。
3. 上下文的四个内部状态方法与 `get_global_value`：计数器键只许属主绑定声明的那个名字。
4. TR-071、TR-072 要求规格等于声明的那一条，上下文以那条声明的目标为属主。
5. 分配与播种在新键不存在时查旧键，存在即失败关闭。

逐处来源的结果（`01-a-trial-output.txt`，两库，native 与 js）：

| 来源 | 按声明写 | 越出 |
|---|---|---|
| 1 内建分配 | 照旧（序列的既有测试通过） | — |
| 2 TR-070 | 以声明的序列为属主的上下文：照旧（`v2_sequence_range…` 改写后的 E 段） | 在别的计算里：`DerivedFieldWriteForbidden` |
| 3 TR-071 | 得 4，接着的创建得 5 | 步长 50：`ComputationFailed` |
| 4 TR-072 | 得 3 | 步长 1000、初值 900：`ComputationFailed` |
| 5 迁移播种 | `Max`、`Replace` 两种照旧（`execution_contract_wbtest.mbt`） | — |
| 6 应用的计算 | — | `DerivedFieldWriteForbidden`，下一个号 2 |

同名声明的四种写法都在编译期被拒，`Schema::new` 里内联声明的同样（`zz_c51_schemanew_test`）。

### 旧格式的计数

- 旧键存 41，只换编码不查旧键：下一个号 **1**，两库相同。
- 迁移 `Max` 播种同样：`execution_contract_wbtest.mbt` 先存旧键 50，期望 52，得 28。
- 加上第 5 条：两处都失败关闭。换一个从未调用 `setup` 的控制器再跑，照样失败关闭（探针现在的写法）。
- 复评 c46 的原文「内部状态的读取遇到不带标记的键，失败关闭」照字面实现不会触发：读取按新格式的完整键找一行，不会返回旧键的行。设计已改写。

### 既有测试（native，逐个文件，`01-a-trial-files-native.txt`）

- 涉及序列的文件里，不改就失败的有两个：
  - `execution_contract_wbtest.mbt`：一处旧键字面。改用编码函数之后通过。
  - `v2_sequence_range_and_realtime_timer_test.mbt`：区间预留一块用了 11 个没有声明的规格。改写（`01-a-trial-tests.diff`）之后通过：能声明的声明在宿主上，两处自建的上下文补属主，作用域为空的一段删去。这份改写只为试跑，正式的由第 (6b) 步按第二类裁定。
- 换编码之后静默变空、照样通过的断言三处：`kill_resume_contract_wbtest.mbt` 两处按 `LIKE '__axiom_seq__:kitem_seq:%'` 查库与更新，`scoped_sequence_host_boundary_test.mbt` 一处按 `LIKE '__axiom_seq_%'` 查库。读码加上试改上照样通过得出。
- SQLite 的 `LIKE` 默认不分 ASCII 大小写，按前缀清缓存会删到只有大小写不同的 id。两个 SQLite 驱动都打开了 `case_sensitive_like`（`src/driver/sqlite_stub.c:218`、`sqlite_js.mbt:24`），所以不成立。

### 没有跑的

全量测试；别的键族上「没有绑定在运行的上下文，允许集为空」；同名声明各带 `Replace` 播种的迁移（同名被拒之后到不了）。
