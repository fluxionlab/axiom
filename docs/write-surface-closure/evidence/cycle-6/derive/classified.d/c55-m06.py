# The end of M-06: the rows of appendix H with step 「M-06 末」, and what the deletions of M-06 made void.
# Positions are those of fb0990e (its src/ is that of 352f6a6, as accepted). HX-082, HX-083 and HX-087 are left to M-04 step (8), see
# evidence/cycle-55/lane-b-m06/derive-changes.txt.
# TR-111 and HX-086 are those of b7c9f6c, where the callback of a savepoint has a scope of its own: evidence/cycle-55/lane-b-savepoint/derive-changes.txt.
_A = '裁定：第 55 圈，位置取自 fb0990e。'
_E = '（M-06 末；命令输出在 `evidence/cycle-55/lane-b-m06/premises.txt`）'
_IN = '交互之内的写（属第 2、3 项）'
_G = 'M06'

# The scope: what is left of it, and where it is handed out.
_LEFT = ('TR-102 至 TR-108 已在提交 8adf0d1 删除，九份非内部 `.mbti` 中 0 处（第 (1) 节）。作用域的公开方法现有 20 个（第 (3) 节，`src/runtime/pkg.generated.mbti:193`–`:212`）：'
         '到达写汇点的只有 `dispatch`（`:197`，TR-101）与 `dispatch_internal`（`:198`，TR-100）；其余是读、加锁读、时间与状态，`rerun_post_commit`、`rerun_create_mutation_side_effects` 与 `run_in_business_transaction` 只抛错，`with_savepoint` 见 HX-086。'
         '`src/runtime/business_transaction.mbt` 全文没有铸造能力，没有原始语句，没有行写助手与大对象写入（第 (5) 节 none），对控制器存储的调用只有 7 个读方法（第 (6) 节）。')
_WHERE = ('作用域的私有字段是 `controller` 与 `tx`（`src/runtime/business_transaction.mbt:105`、`:106`），模块之外造不出，也取不出事务；唯一的构造点是 `:917`（第 (4) 节）。'
          '接口文件里交出它的有三处（第 (2) 节）：`src/runtime/pkg.generated.mbti:463`（TR-111）、`:211`（HX-085）、`:212`（HX-086）；原先的第四处 HX-061 已随 `StorageTransactionScope` 删除（提交 1c2326a）。')

# TR-111 and HX-086 on b7c9f6c: the same two paragraphs, with the positions there.
_A2 = '裁定：第 55 圈，位置取自 b7c9f6c。'
_E2 = '（M-06 末；命令输出在 `evidence/cycle-55/lane-b-savepoint/premises.txt`）'


def _moved(text, moves):
    for old, new in moves:
        assert text.count(old) == 1, old
        text = text.replace(old, '\0' + new)   # \0: a position already moved is not moved again
    return text.replace('\0', '')


_LEFT2 = _moved(_LEFT, [('`src/runtime/pkg.generated.mbti:193`–`:212`', '`src/runtime/pkg.generated.mbti:191`–`:210`'), ('（`:197`，', '（`:195`，'), ('（`:198`，', '（`:196`，')])
_WHERE2 = _moved(_WHERE, [('`src/runtime/business_transaction.mbt:105`、`:106`', '`src/runtime/business_transaction.mbt:140`、`:141`'), ('唯一的构造点是 `:917`（第 (4) 节）', '构造点有两处（第 (4) 节）：事务体的在 `:1139`；保存点的在 `:848`，从接收者复制，同一个事务，由 HX-086 交出'),
                          ('`src/runtime/pkg.generated.mbti:463`', '`src/runtime/pkg.generated.mbti:461`'), ('`:211`', '`:209`'), ('`:212`', '`:210`')])

GROUPS += [
    ('M-06 末', _G,
     '`evidence/cycle-55/lane-b-m06/premises.txt`（逐行语义裁定，不按共用条件成组）',
     '无：逐行裁定；另有 3 行（HX-058、HX-085、HX-086）是已锁定的行就地重裁，仍在各自原组，它们的归类以本批为准',
     6),
]

ROWS.update({
    'TR-100': (_G, 'BusinessTransactionScope::dispatch_internal', _IN,
        _A + _E + '本行是转发行（契约 1 C 类「转发行」）：方法体 `src/runtime/business_transaction.mbt:269`–`:275` 只调 TR-101 `BusinessTransactionScope::dispatch`，把调用方给的 `InternalDispatchCredential` 作为 `internal_credential` 传入，自身没有别的写。'
        '凭据只在 TR-101 路上的内部可见性闸（`:325`）起作用，不改变所写的对象。隔离级不够时的拒绝也在 TR-101 里，两条路相同。归类引 TR-101 的归类：交互之内的写；两行同一步裁定。不带前提。与暂定类别（规则 C2）相同。'),
    'TR-101': (_G, 'BusinessTransactionScope::dispatch', _IN,
        _A + _E + '本行是入口行（契约 1 C 类「前提随结论」）：经别的人口行做的写归那些行，下面只按编号引用，不陈述它们的归类，也不作本行的前提。'
        '方法 `src/runtime/business_transaction.mbt:289` 起：作用域已关闭或已作废即报错（`:297`）；按名字在 schema 里查交互，查不到报 `UnknownInteraction`（`:321`–`:323`）；经内部可见性闸与载荷校验（`:325`、`:326`）。'
        '`ReadOnlyQuery` 计划的交互在保存点里走只读路（`:333`、`:341`）。其余的先比较隔离级：取 TR-131 `Controller::dispatch` 在同一情形下会用的隔离级（`:398`；`src/runtime/controller.mbt:3841`），外层事务的不够就以 `InsufficientIsolation` 拒绝（`src/runtime/business_transaction.mbt:403`、`:404`）。'
        '这一处在认领幂等键与开保存点（`:433`）之前，拒绝时什么都没有写；这就是 H-3 的处置，红转绿见 `evidence/cycle-55/lane-b/isolation/`。之后每次尝试在自己的保存点里执行 `Controller::execute_dispatch_attempt_in_tx`（`:437`）。它与 TR-131 执行的是同一个私有函数，全仓只有这两个调用点（第 (7) 节：另一处是 `src/runtime/controller.mbt:4043`）。'
        '所以本行自己的写就是 TR-131 在派发事务里的那几处（第 (8) 节），只是落在外层事务里：'
        '(1) 幂等键的认领与结算（`src/runtime/controller.mbt:3382`、`:3770`；附录 F SW-011、SW-031，`_DispatchIdempotency_` 中该键的一行）；'
        '(2) 准入之后（条件不成立报 `AdmissionDenied`，`:3458`）在该交互声明的事件实体上插入一行事件（`:3489`；附录 F `insert_entity_row_in_tx`），载荷项按 `ExternalBlobRef` 声明超限时先写入大对象存储（`:3472`；`store.put` 在 `:2970`、`:2982`、`:2994`，汇点 S5；开了遥测时本方法也调它，`src/runtime/business_transaction.mbt:355`、`:532`）；'
        '(3) 事件行的 `result_ids_json` 列（`src/runtime/controller.mbt:3688`；附录 F SW-036）；'
        '(4) 尾段的主体擦除（`:3573` 起，`:3623`），主体取自交互声明的 `auto_erase_subject` 或处理器排入的请求，所写的记录与列由 schema 的个人数据注解决定。'
        '经别的人口行做的写：处理器经 `ActionWriteContext` 的写（`:3534`，TR-113 至 TR-121）；调度器传播（`:3546`，TR-167）；第一阶段钩子与其后的传播（`:3560`，HX-074）；`RuntimeHook::before_commit`（`:3799`，HX-075）。'
        '与 TR-131 不同的三处都推迟到外层事务的末尾，由 TR-111 做：审计回调（本行传入 `defer_transactional_audit=true`，`src/runtime/business_transaction.mbt:450`）、提交后阶段、被擦除行所引大对象的回收。'
        '调用方给的是交互名、载荷、幂等键、重试次数与查询，交互名须在 schema 里有声明；写哪些对象由被派发交互的声明决定。不带前提。与暂定类别（规则 C2）相同。'),
    'TR-111': (_G, 'Controller::run_in_business_transaction', _IN,
        _A2 + _E2 + '本行既有自己的写，又经回调参数交出 `BusinessTransactionScope`，两部分分开裁。'
        '**交出的作用域。** 按 1 节 (viii) 的归类口径，看它剩下的写。' + _LEFT2 + _WHERE2 +
        '回调返回、抛错或被取消时作用域即关闭（`src/runtime/business_transaction.mbt:1168`，写在 `defer` 里），保存点的作用域随它一起不能再用，先于作废检查与审计回调；留着它的代码再调 `dispatch` 或 `with_savepoint` 只得到 `Aborted`（`:484`、`:828`，判在 `:210`）。那时回调启动的派发或保存点还在运行，则报错，整个事务回滚（`:1172`）。一次派发运行期间、一个保存点开着时，它们所在的作用域都被拒绝（`:230`、`:238`）；有读在运行时，不能开始派发与保存点（`:258`）。剩下的写都是交互派发，属一类：交互之内的写。'
        '**自己的路径。** 方法体（`:1105` 起）用调用方选的隔离级开一个事务（`:1136`），在其中调用回调（`:1170`）；作用域已作废则报错，整个事务回滚（`:1181`）；有 `TransactionalAudit` 交互时调用审计回调（`:1214`，HX-058）。'
        '提交之后：删除派发里被擦除的行所引用的大对象（`:1283`；`src/runtime/compliance.mbt:1297`，汇点 S5），清单由各次派发的擦除得出，调用方给不了；按派发顺序运行提交后阶段（`src/runtime/business_transaction.mbt:1291`，经 HX-057 注册的回调与 TR-142 至 TR-144）；配置要求时运行留存维护（`:1321`，TR-164）。'
        '后两项经别的人口行，只按编号引用，不作前提（契约 1 C 类「入口行」）。方法体不收实体名、记录或补丁，调用方在这里选不到写入对象。'
        '两部分都归交互之内的写。交出一半的前提在本提交上成立：TR-102 至 TR-108 已删除；TR-100、TR-101 在同一步裁定，归类相同。不再带前提。与暂定类别（规则 C2）相同。'),
})

AGAIN = {
    'HX-058': ('本项关闭（处置：保留）',
        _A + _E + '上文的前提成立：TR-098、TR-099 已在提交 29a0dd0 删除，九份非内部 `.mbti` 中 0 处（第 (1) 节），两行都是关闭行，契约 1 B (2)、(3a) 满足。'
        '`TransactionalAuditContext` 现在的公开方法是 11 个（第 (3) 节，`src/runtime/pkg.generated.mbti:863`–`:873`）：8 个读方法，方法体都只转给私有的 `reader`（第 (6) 节），`now_ms`、`current_isolation`，以及只抛 `NestedDispatch` 的 `dispatch`（`src/runtime/audit.mbt:160`）。'
        '`reader` 与 `storage` 是私有字段（`:32`、`:33`），事务连接在 `reader` 里，回调取不到。唯一的构造点是 `:566`，由两处调用：派发事务（`src/runtime/controller.mbt:3746`）与业务事务（`src/runtime/business_transaction.mbt:970`）；接口文件里交出它的只有本行（第 (2) 节，`src/runtime/pkg.generated.mbti:458`）。`src/runtime/audit.mbt` 全文没有写汇点的调用（第 (5) 节 none）。'
        '回调能改的是交给它的数据，探针 `evidence/cycle-55/lane-b-m06/probes/` 让它全改一遍（两库，native 与 js）。`deltas`、交互名与事件 id 都是交出时新建的（`:545`、`:555`、`:564`）：一次尝试之内，业务行、事件行、幂等记录与交给 `before_commit` 的事件都不变，业务事务里也不变。'
        '`interaction_ctx` 例外：交互没有机密键时交出的就是派发自己的上下文（`:549`；`src/runtime/compliance.mbt:351`），回调改了载荷，提交又失败而重试时，下一次尝试用改后的载荷：条件重新问（`src/runtime/controller.mbt:3454`），不放行就什么都不写；必填项的检查不重新问，它只在事务之前（`:3955`），所以改后的载荷可以缺必填项而派发成功。那时被写的仍是调用方派发的那个交互，写的是 TR-131 一行的写，写集由它的声明决定，回调只改了取值；同一个对象在准入之后可被改动已登记为 OOS-38。'
        '所以经本行交出的上下文不剩任何写，抛错则整个事务回滚。归类与处置不变，不再带前提。'),
    'HX-085': (_IN,
        _A + _E + '上文的两项前提都成立。(1) ' + _LEFT + '(2) TR-100、TR-101 在同一步裁定，归交互之内的写，与本行一致。'
        '本行（`src/runtime/business_transaction.mbt:184`–`:196`）仍只抛 `Reentrant`（`:190`），从不调用回调 `_f`（`:187`），运行时什么也不交出。' + _WHERE + '归类不变，不再带前提。'),
    'HX-086': (_IN,
        _A2 + _E2 + '上文的两项前提都成立，依据同 HX-085：TR-102 至 TR-108 已在提交 8adf0d1 删除（第 (1) 节）；TR-100、TR-101 在同一步裁定，归交互之内的写，与本行一致。'
        '本行（`src/runtime/business_transaction.mbt:824`–`:885`）先占用接收者（`:828`；接收者不可用、已被占用或有读在运行时拒绝，`:257`、`:258`），开一个保存点（`:836`），把一个新的作用域交给回调（`:848`、`:862`），失败或被取消时回滚到保存点（`:841`）、去掉这段里推迟的各项，再抛出；方法体没有写汇点的调用（第 (5) 节）。'
        '交出的作用域与接收者是同一个事务、同一个控制器，公开方法相同，剩下的写是交互派发；回调一结束它就关闭（`:857`）。归类不变，不再带前提。'),
}

# The rows M-06 deleted. Not adjudicated again: contract 1 B (2) decides a deletion by the interface files. Columns 1 to 5 stay those of 0a81e35.
_GONE = {
    '29a0dd0': ('TR-098', 'TR-099'),
    '8adf0d1': ('TR-102', 'TR-103', 'TR-104', 'TR-105', 'TR-106', 'TR-107', 'TR-108'),
    '1c2326a': ('TR-109', 'TR-110', 'HX-060', 'HX-061'),
}
for _c, _ids in _GONE.items():
    for _i in _ids:
        AGAIN[_i] = ('本项关闭（处置：删除）',
            '删除已落地（第 55 圈归并）：提交 ' + _c + ' 删去本符号，fb0990e 的九份非内部 `.mbti` 中 0 处（`evidence/cycle-55/lane-b-m06/premises.txt` 第 (1) 节），契约 1 B (2) 成立。随之失效的调用点见第 1 节 (xvii)；本行的位置仍是 `0a81e35` 上的。')
