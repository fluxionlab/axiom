# Calibration rows of M-02 step 1: the classification and its basis, keyed by symbol.
# Each basis was written from the source at the step commit (src/ identical to 0a81e35).
CAL = {
    'Controller::update_fact': (
        '本项关闭（处置：删除）',
        'G1 成员，在设计 D-06 的删除清单上。`src/runtime/controller.mbt:4759`：实体名、匹配条件与补丁全由调用方给出，'
        '方法体只查 `derived_guard.check_write`，随后在自开的事务里调 `ERStorage::update_in_tx`；没有任何交互、事件源或计算绑定声明约束它写哪个实体、哪些行。'
        '写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-05（设计第 6 节圈计划）。'),
    'ActionWriteContext::update_fact': (
        '交互之内的写（属第 2、3 项）',
        '`src/runtime/controller.mbt:565`：只在处理器里拿得到——`ActionWriteContext` 没有公开构造函数，'
        '只经 `Controller::register_action` 注册的处理器在 `Controller::dispatch` 的事务内收到（`src/runtime/pkg.generated.mbti:410`）。'
        '形态不在本项改动（P-14 (i)，设计说明第 8 节把交互写集与决策钩子分给第 2、3 项）。'),
    'ComputationContext::create_owned_entity': (
        '由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12）',
        '声明：计算绑定的目标实体（`ComputationBinding` 的 `BindingTarget::Entity`）。'
        '写集（M-02 第 7 步返工按附录 F 写集表 `insert_entity_row_in_tx`、`ERStorage::create_in_tx` 两行改写；分法按设计 D-04「所写对象与写集」）：'
        '所写对象是该实体的一行新行，列与取值来自计算；行入口按声明补上时钟默认列与状态机的初始状态、初始版本列（K12，`src/runtime/row_insert.mbt:167`–`:190`）；'
        '声明为 `ExternalBlobRef` 的列的载荷写入大对象存储，是该列取值的一部分（K5，设计 D-16 (i)）。没有生命周期后果。'
        '调用方选定、落在属主目标之外的对象：字段里的外键属性（K4）——外键放在该实体上的关系的外键列登记为该实体的列（`src/storage/table_map.mbt:2470`–`:2486`），'
        '`create_in_tx` 原样写入（`src/storage/er_storage.mbt:812`–`:841`），建出该关系的连接，写哪条关系、连到哪一行都由计算选定，'
        '没有绑定的关系与另一条计算的声明目标都被接受（设计 F-17 的 E3，已执行）。这部分越出属主目标，是缺陷；本行的保留另以设计 D-13 (iv) 的修复为前提（M-04 第 (6) 步，先红后绿）。'
        '`src/runtime/protocol.mbt:615` 方法体首句 `require_entity_owner(entity_name)`（`:453`）要求 `active_owner == Some(Entity(entity_name))`。'
        '前提（设计 D-04、契约 1「资格化方式」）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令，14 行），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐行：'
        '(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以自造属主任意的上下文；'
        'SC-006–SC-009 都是对它的跨包调用。D-04 给它加能力参数。'
        '(2) SC-006：属主取异步定义自带的 `entry.def.target`，定义经引擎的 `register` / `attach` 进入（SC-004）。由 D-12 对照 schema。'
        '(3) SC-007–SC-009：属主取 `Controller::resolved_handles()`（SC-036）所给 handle 的 `target()`，没有 handle 时取 manifest'
        '（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）。handle 的来源同 (5)。'
        '(4) SC-011、SC-012 把属主置为 `None`，不放行任何属主校验写。SC-013、SC-014 是私有的 `with_owner_scope`（`src/runtime/protocol.mbt:204`）。'
        '按 (iii)-4 的输出，它只在 SC-015–SC-017 被调度器调用，属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。'
        '(5) 调度器的 handle 有三条来源。'
        '其一，唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle：SC-002 是直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；'
        'SC-003 是工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主。'
        '其二，公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，再经四个运行方法（TR-165–TR-168）运行。D-04 加闸。'
        '本提交上这些都没有落地，前提不成立（设计 F-10、F-15）。'
        'M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。'),
    'Controller::maintain_entity_retention': (
        '由声明驱动的框架写',
        '声明：实体上的 `Entity.retention`（`Ttl`、`Cap`）与交互的 `EventPersistence::TransactionalAudit(retention_ttl_ms)`。'
        '写集（M-02 第 7 步第二次返工按契约 1 C 类「引用的写法」改写；分法按设计 D-04「所写对象与写集」）：所写对象是声明了留存策略的实体的行（`src/runtime/retention.mbt:461` 起遍历 `self.schema.entities`，`None | Forever` 跳过，'
        '`Ttl` 走 `delete_expired_by_ttl`，`Cap` 走 `delete_beyond_cap`），以及声明了 `audit_retention_ttl_ms` 的交互的事件行（同文件 `:526` 起遍历 `interaction_plans`，走 `delete_expired_audit_for_interaction`）；三条删除路径都在同一事务里调 `Scheduler::propagate_with_async_hooks`（同文件 `:198`、`:284`、`:369`）驱动下游派生计算。变更种类是删除。'
        '生命周期后果：`Ttl` 一路、`Cap` 的逐行一路与审计一路都调 `delete_in_tx`（同文件 `:190`、`:276`、`:361`），后果是附录 F `ERStorage::delete_in_tx` 一行「由谁决定」中由声明决定的全部对象；'
        '`Cap` 的窗口直删一路（同文件 `:244`）调 `delete_beyond_cap_window_in_tx`，后果是附录 F 该行「由谁决定」中由声明决定的对象。留存只选根行；这些对象可以落在没有留存策略的普通事实实体上。'
        '本行自己的部分：根行由声明（`Entity.retention`、`audit_retention_ttl_ms`）与调用方给的 `now_ms` 选出；窗口直删一路只在实体没有判别列、不做任何关系端点、没有指向它的外键时才走（同文件 `:121`–`:142`），所以这一路上附录 F 该行的带条件对象为空。'
        '没有调用方选定、落在声明之外的对象。编译器不对级联建模，登记为 OOS-06。'
        '调用方给的 `now_ms`、`batch_size` 是取值，'
        '`entity_names` 只能在 schema 已有的实体里收窄范围（同文件 `:437` 起校验）。按 P-1 口径 (a) 保留。'),
    'Controller::run_in_retryable_framework_transaction': (
        '内核跨包管道',
        '`src/runtime/controller.mbt:1500`：把框架事务的 `&TransactionConn` 交给调用方闭包 `f`，闭包里可执行任意 SQL；本身不对照任何声明。'
        '非测试调用点 14 处，在两个包：`src/async_computations` 13 处（`engine.mbt` 3、`external_process.mbt` 1、`scheduled_trigger.mbt` 9），'
        '`src/computations` 1 处（`scoped_sequence.mbt`）。'
        "出处：`git grep -n -E '\\.run_in_retryable_framework_transaction\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2 | sort | uniq -c`。"
        '处置：设计 D-04 的已知成员，P-4 (b) 一律加能力参数（M-04 第 1 步）。'),
    'trait SetupAcceptanceHook::before_setup': (
        '范围外并已登记',
        '`src/runtime/pkg.generated.mbti:916`：`pub(open)` trait 的方法参数交出 `ERStorage` 与 `&DatabaseDriver`，属 P-4 (c)；'
        '登记为评审账本 OOS-03（`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行）。'
        'D-03 落地后经这个句柄只剩读与建表；参数里的 driver 可执行原始 SQL，按 OOS-03 另立任务。'
        '定向扫查（M-02 第 4 步）：参数里的 `ERStorage` 另可经 HX-118 `ERStorage::blob_store`、HX-119 `ERStorage::ensure_blob_store` 取得大对象存储，'
        '其 `put`、`delete` 是汇点 S5（第 1 节 (ix)），设计 D-16 (ii) 已把这两个访问器定为本项关闭、处置加闸（M-03），参数里的 driver 一侧不变，'
        '所以结论不变，前提另含 HX-118、HX-119 加闸（这两行本步未归类）；经参数 `ERStorage` 另可到达 HX-126 `ERStorage::set_blob_store`'
        '（改绑，第 1 节 (xii)，本步未归类）。复核（M-02 第 5 步）：HX-126 归本项关闭、处置删除（设计 D-17 (i)），HX-118、HX-119 归本项关闭、处置加闸（设计 D-16 (ii)），'
        '都在 M-03；经参数里的 `ERStorage` 对大对象存储的写与改绑随之消除，参数里的 `&DatabaseDriver` 可执行原始 SQL 一侧不变，仍按 OOS-03 另立任务；结论不变，条件锁定解除。'
        # M-03 step (4), first calibration batch (cycle 30): re-adjudicated in place; positions on the adjudication commit.
        '复核（M-03 第 (4) 步首批校准，第 30 圈；本段的位置取自裁定提交，其 `src/` 与 `7a7b9b8` 相同，见 `evidence/cycle-30/premises.txt` 开头）：'
        'D-03 已落地：SW-001–SW-044 的签名都带 `@kernel.Cap`，HX-118、HX-119 带 `@kernel.Cap`（`src/storage/pkg.generated.mbti:252`、`:275`），'
        '`set_blob_store` 在九份 `.mbti` 中 0 处（premises.txt 第 (1)(2) 节）。trait 在 `src/runtime/pkg.generated.mbti:916`–`:919`，'
        '`before_setup` 的参数仍是内核的 `ERStorage` 与 `&DatabaseDriver`（`:917`），由 `Controller::setup_with_mode` 交出（`src/runtime/controller.mbt:2091`）。'
        '参数里的 `&DatabaseDriver` 可执行原始 SQL，属 OOS-03，结论不变：范围外并已登记。'
        '上文「D-03 落地后经这个句柄只剩读与建表」只看了句柄自己的方法：参数里的 `ERStorage` 还可交给不带能力参数的 HX-052、TR-165–TR-168、TR-071'
        '（`src/runtime/pkg.generated.mbti:236`、`:705`、`:706`、`:711`、`:712`，`src/computations/pkg.generated.mbti:222`；premises.txt 第 (2) 节末条），'
        '经 HX-052 造出属主任意的上下文就写调用方选定的对象（同 HX-080 一行的裁定）。这些行在 M-04 关闭（D-04；TR-071 在 M-04 末裁定）。'
        '它们与上文的 SW-001–SW-044 同形：上文把那一条作为依据中「只剩读与建表」一句的前提（「D-03 落地后」，复评 c20 据此把本行放在 M-03 末），这一条按同一口径补为该句的前提。'
        '归类由参数里的 driver（OOS-03）决定，不随这一前提改变。M-04 末复核的是依据中这一句：HX-052、TR-165–TR-168 已带能力参数，TR-071 已裁定，经参数里的 `ERStorage` 不再到达调用方选定的写。'
        '该句的前提在裁定提交上不成立，本行的裁定步取 M-04 末（`disposition.py` 的显式清单相应改写）。'),
}

def apply(rows):
    hit = set()
    for r in rows:
        key = r['sym'].split('（')[0]
        if key in CAL and key not in hit:
            r['cls'], r['basis'] = CAL[key]
            hit.add(key)
    missing = set(CAL) - hit
    assert not missing, missing
