```escaped-defect
issue: #63
tier: full
mechanism: compile-validation
module: outside
lanes: wbtest, pg
status: closed
fix-commit: ba9ff0448fa0b1691313695466f0407c3b5670eb
```

# 发出去的内容里问某人还算不算，每次发送都以框架错误中止

- 声明：外部过程的 `sends` 里写 `某类人.is_live(行[列]).sent(名字, read_anew=理由)`。应用打得开。
- 现象：每次尝试都以「it cannot be said here who still counts」中止，请求一直没有发出去。
- 根因：每次发送时重新读的内容不经过派发，由 `outside` 里的 `Sight` 求值。它实现了求值的全部接口，但「谁还算数」「什么时候收到的」两项直接报错；打开应用时也没有检查这两项写在这里办不办得成。
- 修复：照意思做。`is_live` 是这一次发送时他还算不算，逐层问他的行、时刻与设置，和派发里同一个口径；`received` 在没有收到什么的地方就是当时的时刻，与说明一致。
- 最近的现有测试：`src/internal/examples/writes/taken_out_wbtest.mbt`，发送时重读的只有列与取出的个人数据。
- 逃逸类别与子类：B1 缺维度。「表达式的种类」与「写在哪里」没有乘起来试。
- 类别整改：`src/internal/examples/another_system`。写给外部系统的每个位置（请求里留下的与重读的、办成与没办成、反过来的、来晚的、到点的）乘每一种表达式，各自与手写的应得结果比对，两种数据库都跑。种类与位置从声明的结构里读，匹配里没有通配，新增一种就编译不过。除本条外，规则里的各个位置都与应得的相同。
- 逃逸证明：这个测试包是新的，修复前的样子是在修复后的代码上只退回 `src/internal/outside` 的两个文件得到的：`who counts when a request*` 与 `whatever is sent*` 都是 red [test-failure]，`whatever a rule is told*` 是 green。
