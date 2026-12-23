# 第 55 圈 D 路提案：M-04 第 (8) 步，还没有裁过的行，第六步（29 行，12 个判断）

各行的归类与依据在两份人口文件里，本文件不写。`rows.md`、`facts.txt` 与生成器输入 `c55-u1.py` 也看得出来：验收者先自己裁定再打开这几份。

## 1. 范围

- `population.md` 12 行：TR-147、TR-158、TR-167、HX-005、HX-082、HX-083、HX-087、HX-117、HX-121、HX-123、SC-029、SC-030。
- `population-additions.md` 17 行：HX-142、HX-154、HX-155、HX-172、HX-185 至 HX-190、HX-197、HX-205、HX-207 至 HX-211。
- 另改 HX-198「到达」一栏的一处字与位置，见第 4 节。
- 位置都取自 `3292a25a`（M4），工作区的 `src/` 与它相同。没有改 `src/` 与测试。

## 2. 判断怎样计

12 个：

1. HX-142
2. HX-155、HX-185、HX-186、HX-187、HX-189、HX-190（基线之后改了签名，符号是原有的行）
3. HX-172
4. HX-205
5. HX-209
6. HX-121、HX-123
7. SC-029、SC-030
8. HX-117
9. HX-197
10. HX-082、HX-083
11. HX-087
12. HX-005

不计的 9 行有决定点名，由命令判定：TR-147、HX-188、TR-158、HX-154、TR-167、HX-211、HX-210、HX-207、HX-208。

依据里引到而还没有归类的行：HX-074、HX-076、HX-077（HX-209 引 HX-073 至 HX-077，只说钩子收到什么归那几行）。TR-159 至 TR-162 的归类栏还带着旧的前提，HX-005、HX-121、HX-123 引了它们，下一步重裁。HX-003、HX-004 是 HX-005 所造定义的两个回调字段，也未归类；它们与 HX-076 都不在本次派发里。

## 3. 下一步

从 HX-074 起，照派发的次序：HX-074、HX-077、HX-084、HX-001、HX-078、HX-080、HX-081、TR-159 至 TR-162。

裁 HX-001、HX-080、HX-081 时不能只引 `population.md` 第 1 节 (viii) 的共用条件，要直接写 M4 上的事实：(viii)-4 第 2 条的 `ERStorage` 字段表已经变了（`table_map` 现为私有，另有新字段 `no_older_state`），(viii)-2 第 3 条与 (viii)-3 的命令计数也变了。第 1 节本步没有动。

## 4. 与派发、附录 H 不一致的地方

- **HX-198**：派发说「另外两处」。在 M4 上 `RuntimeHook::on_registered` 的调用处是两个：`Controller::register_hook`（`src/runtime/controller.mbt:1419`）与 `Controller::register_engine_hook`（`:1431`）。第三处（`:1576`，`Controller::register_pii_erasure_hook`）调用的是另一个 trait 的同名方法，归 HX-199。行里只写前两个。
- **附录 H 与 `disposition.py`**（C 路改，本步没有动）：
  - TR-167 原由规则按 D-04 列为加闸，行里照账本 N-253 (2) 写，重新生成后附录照抄行里的写法。
  - HX-005、HX-082、HX-083、HX-087、HX-117 裁过之后，附录的裁定步仍写「M-04 末」。这是规则的结果，不是没有更新：HX-082、HX-083 由显式清单定，HX-117 归类栏带前提（L2），HX-087 取 `ManagedRuntime` 各写方法最晚的一步（L5），HX-005 的 `.mbti` 行含 `AsyncReturnContext`，照 L4 取存储消费者最晚的一步。L4 的理由「经它不剩写」与 HX-005 的依据不是一回事，请 C 路看要不要把这一行除外。
  - `STEP_OVERRIDE` 里 HX-082 的说明仍写「还没有裁定的是 SC-032 至 SC-036、TR-122、TR-123、TR-127、HX-117、HX-140、HX-197」，在本步的树上这些行都已归类（`facts.txt` 第 7 节；TR-122、TR-123 见第 1 节的前提核对）。HX-087 的说明写它在等 HX-082，也已不成立。

## 5. 查出的问题

- 没有查出「应当关闭」的行，也没有新的产品缺陷。
- 契约 1 B (7) 的上溯在 M4 上报出 54 个没有人口行的公开函数，已登记为账本 N-256，由 C 路处理。

## 6. 请验收者单独看的行

- **HX-082、HX-083**：依据列了 `Controller` 不带能力、有人口行的 22 个公开方法各自的归类。其中一行的归类以后变了，这一段要跟着改。没有人口行的 38 个只陈述不到达写汇点；`open_methods.py` 不查这些方法收进来的回调与钩子各得到什么，那些归 trait 与回调各自的行。
- **HX-087**：条件「没有别的位置交出它」取自接口文件的文字搜索与一处构造。
- **HX-121、HX-123**：依据说 handle 自己不经上下文写。`ctx_reads.py` 按函数名追到的 74 个函数里没有写，对照（`count.mbt`）报出三种写。它不跟到应用的回调里去，也不看经 trait 的派发。
- **HX-121、HX-123、HX-005 里按输出的写**：探针 zu2b 的拒绝来自输出的形式不合目标（`apply_computation_output` 在问规则之前就抛错），zu2a 的拒绝来自规则，由 `authorize_output_write` 换成 `ComputationFailed` 报出。两种都没有写。
- **HX-172、HX-197**：都是没有写、因 B (7) 的上溯而成行的读入口，归类的口径请单独判断。

## 7. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 恰好变本步的行、归类取值合法、位置都对得上 M4 的 `src/`、依据写出每个位置所在声明的名字 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-u1/check.py 595a8eda <30 行>`；行号清单见下 | 30 行、209 个位置、错误 0；输出 `checks.txt` |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 再生成一次相同，违例 0 |
| 两份人口文件的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 256 行，错误 0 |
| 加闸、改为私有、保留的前提（契约 1 B (2)(3)(3a)） | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/closing_rows.py` | 没有 `FAIL`；本步各行的输出在 `facts.txt` 第 1 节 |
| 依据用的其余事实 | `bash docs/write-surface-closure/evidence/cycle-55/lane-d-u1/facts.sh 3292a25a <B7>`，`<B7>` 是 `evidence/cycle-38/lane-b/b7/trace.sh 3292a25a <B7> HEAD` 的输出目录 | `facts.txt` |
| 探针 zu1 至 zu4 | 见 `probe.txt` 第一行 | 4 个都通过；输出在 `probe.txt` |

行号清单：`TR-147,TR-158,TR-167,HX-005,HX-082,HX-083,HX-087,HX-117,HX-121,HX-123,SC-029,SC-030,HX-142,HX-154,HX-155,HX-172,HX-185,HX-186,HX-187,HX-188,HX-189,HX-190,HX-197,HX-205,HX-207,HX-208,HX-209,HX-210,HX-211,HX-198`

`population.md` 里另有随之变的计数、第 6 节的一组与附录 H 的同样各行，`check.py` 打印前两种。`population.md` 未归类的行由 120 变为 108。附加文件里还写着「未归类」的只有 HX-150。

## 8. 没有验证的

- 探针只在 native 与 SQLite 上跑，没有跑 js 与 PostgreSQL。
- 探针的目标是一列与一个字典项；目标是实体、关系、一组列的 handle 没有试，规则对它们的分支是读码。计时器也没有试。
- 「应用交回的 handle 进内核的路有两条」的依据是 `facts.txt` 第 4 节列的登记处与 `resolve_schema_handles` 里加 handle 的三处；直接登记的一路只由带能力的 `ComputationRegistry::register_handle` 进入。各处的读法是读码。
- HX-197 引的测试 `src/kernel_graph_changed_by_the_application_test.mbt` 没有跑成：它要连隔离的 PostgreSQL（`127.0.0.1:55439`），本步时那个端口连不上，测试以 `ConnectionFailed` 失败，没有为它起容器。文件在 M4 上存在；那一句依赖它的通过，请验收者在容器起来之后跑一次。
