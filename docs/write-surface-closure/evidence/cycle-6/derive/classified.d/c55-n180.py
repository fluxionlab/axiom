# The two methods that notify the hooks of an erasure (ledger N-180 and the correction of it). Positions are those of 29859a52.
_G = 'N180'
_E = '裁定：第 55 圈，位置取自 29859a5。（M-06 返工，账本 N-180 与主 agent 对它的更正；命令输出：`evidence/cycle-55/lane-b-m06-rework/n180.txt`）'

GROUPS += [
    ('M-06 返工', _G,
     '`evidence/cycle-55/lane-b-m06-rework/n180.txt`',
     '无：两行逐行裁定',
     2),
]

ROWS.update({
    'TR-122': (_G, 'Controller::notify_pii_erasure_hooks_with_context_in_tx', '本项关闭（处置：加闸）',
        _E + '本行（`src/runtime/controller.mbt:1525`–`:1536`）在调用方给的事务里依次调用登记的每个 `PiiErasureHook::on_erase_subject_with_context`（`:1533`，HX-072；缺省实现转调 HX-071），自己不发写语句。'
        '它只做主体擦除的后半段：单独调用，会让框架表与应用的钩子按擦除处理，而事实行没有擦，应用没有正当用法，所以按 P-4 关闭。'
        '形状与 `Controller::notify_before_commit_in_tx` 相同：公开、在给定的事务里通知钩子；那个方法依 D-04 收 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:428`），本行同理。'
        '唯一的非测试调用是 `src/runtime/compliance.mbt:2267`，与它同包；只被同包调用不改变处置（设计契约 1 B 类「取哪一种」），它在模块内有角色，所以不是删除。'
        '已落地：提交 29859a5 之后签名的第一个参数收 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:429`），契约 1 B (3) 成立；提交 91f8dd4 曾把它改为不公开，由 29859a5 取代。'
        '应用能到达的仍有经擦除入口的一路，写归 TR-112 与 HX-071、HX-072 各行，这里只按编号引用。不带前提。'),
    'TR-123': (_G, 'Controller::notify_pii_erasure_hooks_in_tx', '本项关闭（处置：删除）',
        _E + '本行在 `0a81e35` 上只用给定的主体与方式造一个上下文，再转调 TR-122，是同一件事换一种参数形式，没有自己的写。'
        '去掉的是这项能力本身（设计契约 1 B 类「取哪一种」的删除）：产品代码里原来就没有调用方，两个测试已改为经 `Controller::erase_subject` 触发（`test-changes.md`，账本 N-180 一节），现在全仓没有调用。'
        '删除已落地：提交 91f8dd4 删去本符号，29859a5 的九份非内部 `.mbti` 中 0 处（`n180.txt` 第 (1) 节），`src/` 中连同测试 0 处（第 (2) 节），契约 1 B (2) 成立。不带前提。'),
})
