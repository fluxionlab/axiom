# Calibration rows of M-02 step 1: the classification and its basis, keyed by symbol.
# Each basis was written from the source at the step commit (src/ identical to 0a81e35).
CAL = {
    'Controller::update_fact': (
        '本项关闭',
        'G1 成员，在设计 D-06 的删除清单上。`src/runtime/controller.mbt:4759`：实体名、匹配条件与补丁全由调用方给出，'
        '方法体只查 `derived_guard.check_write`，随后在自开的事务里调 `ERStorage::update_in_tx`；没有任何交互、事件源或计算绑定声明约束它写哪个实体、哪些行。'
        '写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-05（设计第 6 节圈计划）。'),
    'ActionWriteContext::update_fact': (
        '交互之内的写（属第 2、3 项）',
        '`src/runtime/controller.mbt:565`：只在处理器里拿得到——`ActionWriteContext` 没有公开构造函数，'
        '只经 `Controller::register_action` 注册的处理器在 `Controller::dispatch` 的事务内收到（`src/runtime/pkg.generated.mbti:410`）。'
        '形态不在本项改动（P-14 (i)，设计说明第 8 节把交互写集与决策钩子分给第 2、3 项）。'),
    'ComputationContext::create_owned_entity': (
        '由声明驱动的框架写（前提：D-11、D-12 落地）',
        '声明：计算绑定的目标实体（`ComputationBinding` 的 `BindingTarget::Entity`）。写集：该实体的新行；行内取值来自计算。'
        '`src/runtime/protocol.mbt:615` 方法体首句 `require_entity_owner(entity_name)`（`:453`）要求 `active_owner == Some(Entity(entity_name))`。'
        '前提：属主来自 schema 声明。本提交上前提不成立：调度器以 handle 自报的 `handle.target()` 定属主（`src/runtime/scheduler.mbt:1715`–`:1716`、`:2076`–`:2077`，`:1956` 同类），'
        '而 `Controller::register_computation`（`src/runtime/controller.mbt:1226`）不带能力参数、不对照 schema，'
        '`AsyncComputationEngine::attach` 以调用方给的目标注册（`src/async_computations/engine.mbt:81`）（设计 F-10、F-15）。'
        '保留以 D-11（无声明注册入口加闸、工厂 handle 的属主钉住）与 D-12（异步定义对照 schema）在 M-04 落地为条件；不落地则改判本项关闭。'),
    'Controller::maintain_entity_retention': (
        '由声明驱动的框架写',
        '声明：实体上的 `Entity.retention`（`Ttl`、`Cap`）与交互的 `EventPersistence::TransactionalAudit(retention_ttl_ms)`。'
        '写集：只删除声明了留存策略的实体的行（`src/runtime/retention.mbt:461` 起遍历 `self.schema.entities`，`None | Forever` 跳过，'
        '`Ttl` 走 `delete_expired_by_ttl`，`Cap` 走 `delete_beyond_cap`），以及声明了 `audit_retention_ttl_ms` 的交互的事件行（同文件 `:526` 起遍历 `interaction_plans`，走 `delete_expired_audit_for_interaction`）；三条删除路径都在同一事务里调 `Scheduler::propagate_with_async_hooks`（同文件 `:198`、`:284`、`:369`）驱动下游派生计算。调用方给的 `now_ms`、`batch_size` 是取值，'
        '`entity_names` 只能在 schema 已有的实体里收窄范围（同文件 `:437` 起校验）。按 P-1 口径 (a) 保留。'),
    'Controller::run_in_retryable_framework_transaction': (
        '内核跨包管道',
        '`src/runtime/controller.mbt:1500`：把框架事务的 `&TransactionConn` 交给调用方闭包 `f`，闭包里可执行任意 SQL；'
        '本身不对照任何声明。非测试调用方全在 `src/async_computations`（`engine.mbt:572`、`:638`、`:1265`，`external_process.mbt:1598`，'
        '`scheduled_trigger.mbt:1782`、`:2248`、`:2700`、`:3117`、`:3433`）。处置：设计 D-04 的已知成员，P-4 (b) 一律加能力参数（M-04 第 1 步）。'),
    'trait SetupAcceptanceHook::before_setup': (
        '范围外并已登记',
        '`src/runtime/pkg.generated.mbti:916`：`pub(open)` trait 的方法参数交出 `ERStorage` 与 `&DatabaseDriver`，属 P-4 (c)；'
        '登记为评审账本 OOS-03（`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行）。'
        'D-03 落地后经这个句柄只剩读与建表；参数里的 driver 可执行原始 SQL，按 OOS-03 另立任务。'),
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
