```escaped-defect
issue: #63
tier: full
mechanism: error-classification
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 8bc18ef2
```

# 几处同时拒绝时，答哪个拒绝码随行的 id 变

- 现象：一条规则对一个集合的各行办事，没有次序，两行各走一个分支，两个分支都拒绝。同样的声明、同样的数据，一次答这个码，一次答那个码。没有写坏数据，但调用方按码分支时会走错。
- 根因：没写先后的各条，做到第一个拒绝就答出去；没有次序的集合按行的 id 排着做，id 是随机的，所以谁先做到也是随机的。测试里「倒过来再做一遍」只比结果，拒绝了就不做第二遍，看不出来。
- 修复：一层里没写先后的都做完，收齐各自的拒绝，答声明里写在最前的那条，同一条规则里按分支的次序；写了先后的，前面的先答。测试里两遍答的码不同就报 ORDER-SHOWS。
- 最近的现有测试：`src/internal/examples/situations/unsaid_wbtest.mbt`，拒绝都只有一处。
- 逃逸类别与子类：B1 缺维度，同时有几处拒绝。
- 类别整改：`refused_wbtest.mbt` 三种来源各一例（两条规则、写了先后的两条、一条规则的两行），每例换 12 批 id；随机检验里拒绝的码也与手算的比。
- 普查（会同时有几处拒绝的阶段）：规则由本条处理；进入状态的条件、普通检查、唯一键、引用、起晚于止、重叠在做完以后才查，按声明的次序答，另行统一。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/situations aab1a47f 'one rule refuses for two rows*'` 为 red [test-failure]。
