# 安装把库里别人的同名表当成自己的

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: migration
lanes: wbtest, pg
status: closed
fix-commit: 6dee88ce
```

登记：`docs/write-surface-closure/write-surface-closure-review.md` 的 OOS-84。跟踪去向是该登记表，不另开 issue。

修复是 `ca814d84`；`6dee88ce` 改了它带来的误拒：装完再看一遍索引时，只看引擎自己的开关，不看 `setup_with_mode` 这次给的 `ignore_unsupported_index_methods=true`。引擎没有开、调用时开了的，略过的 `Gin`、`Hnsw` 等索引被报成缺少，清单写不下，重试也一样。只有 SQLite 会略过索引，所以只在 SQLite 上有这种情形。独立检查查出；测试是 `src/migration/v21_schema_perf_and_index_degradation_wbtest.mbt` 的最后一条，在 `baf11fac` 上 native 与 js 都失败。

还有一处误拒，是本批自己带来的，没有合入过：PostgreSQL 上表不在 `public`、靠 `search_path` 找到时，建表照建，而装完之后与接上时的核对只在 `public` 里找，报每张表都缺；在 `main`（`756c9e9e`）上这样的库能装、能接上。根因是看库的查询都写死了 `public`。现在一律看 `current_schema()`，就是建表落在的那个模式；迁移与补基线以前在这样的库上报没有清单，现在也能用。测试是 `src/migration/another_schema_wbtest.mbt`，`public` 里放着别人的同名表；在 `d4893498` 上 native 与 js 都失败。

## Escaped defect

- 症状：库里已经有一张与声明同名、不是这个 schema 建的表时，`setup(install=true)` 报成功并直接用它。行混在别人的行里，列对不上的以后才报错。同名的索引占了约束的名字时，约束不会建，也不报错。
- 证据（测试输出，修复之前，SQLite）：先建 `Item(id, label)` 并写一行，再安装，得到 `installed`。
- 层：migration（`src/migration/setup_acceptance.mbt`）。
- 根因：建表一律 `IF NOT EXISTS`，为的是中断之后能接着装；而库里没有任何记录说哪些表是这次安装建的，两种情形分不出来，于是都当成自己的。
- 最近的现有测试（路径）：`src/migration/setup_acceptance_contract_wbtest.mbt`，从空库安装。
- 逃逸证明：该文件在提交 `0fb7602b` 上单独跑过，SQLite 与 PostgreSQL，native 与 js，全部通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：安装的测试没有「库里已经有什么」这一维。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/installation_wbtest.mbt`，两库，7 条，经引擎与经控制器的钩子各一遍。
  - 占名字的是表、大小写不同的表、视图、索引、关系的表、框架的表：拒绝，库里一样不变，说明怎么接管。旁边有别的表的照装。
  - 在安装的每一条语句之后停下，再装一次，装得完，与没有停过的相同。
  - 初始值算不出来的，改好计算再装；换了别的表的模型不能接着装，也不能就此补基线。
  - 清单已由别人写下的，什么都不开始。
- 现在的做法：建第一张表之前，在一个事务里看要建的名字都空着，再往 `_MigrationOpLog_` 写一行「安装开始了，是哪些表」；写清单的同一个事务里删掉它。再装时看到这一行、表相同的，才当作接着装。PostgreSQL 上用一把事务级的锁排队。
- 类别普查（修复后）：建表时用 `IF NOT EXISTS` 而可能碰上别人的表的地方。

  | 位置 | 状态 |
  |---|---|
  | `MigrationEngine::setup`、挂了迁移钩子的 `Controller::setup` | covered |
  | 迁移新加的表 | 已由 OOS-24 拒绝 |
  | 安装建不成的约束、索引 | covered：装完再看一遍，缺了就报 |
  | 没有挂迁移钩子的 `Controller::setup` | 没有修：它不留清单，每次启动都建缺的表，分不出是谁的 |

- 持久化的旧数据：旧版框架装到一半停下的库没有那一行，新版再装会拒绝。清空重装，或用原来的版本装完。
- red-first 证明：取 PR 44 的头 `b9d1e26e` 那时的整份代码，只换上这一个测试文件（去掉用到新接口的一条）；SQLite，native 与 js 结果相同：6 条里 5 条失败，其中 3 条是断言失败；另外 2 条（在每条语句之后停下）在旧代码上是数据库报错，不算作红的证据。通过的一条是对照。修复之后，两种库、native 与 js 全部通过。PostgreSQL 那一半没有在旧代码上跑。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
