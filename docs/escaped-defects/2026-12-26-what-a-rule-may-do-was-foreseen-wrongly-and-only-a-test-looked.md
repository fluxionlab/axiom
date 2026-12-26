```escaped-defect
issue: #63
tier: full
mechanism: plan-inference
module: engine
lanes: wbtest, blackbox, pg
status: closed
fix-commit: fe83715d
```

# 一条规则会读写什么，事先算错了；算得对不对只有测试在看

- 现象：两条规则要不要写先后、要锁哪些行，都在办事之前从声明与数据算出来。有五种写法算漏了：
  - 有次序的集合里，每一行生一行，新行的值取一个合计，而前面的行已经使它变了；
  - 新行指向同一条规则刚生的另一行；
  - 随新行一起做的事，依据被这一行改过的合计；
  - 按键取或生一行，而前一条可能已经把那一行拿走；
  - 新行指向规则所关于的那一行，而那是哪一行要到时才知道。
  在测试里报 NOT-FORESEEN，本该办成的办不成。正式运行时没有任何核对：算漏了就照样写进去，两条碰上了也没人知道，读的行没有锁。
- 根因：一、同一条规则里先做的事会改变后面读到的东西，推算时每一步都按规则开始时的样子算。二、「算出来的与实际做的一致」这条核对只在测试时打开。
- 修复：推算时带上同一条规则里已做的事（67938cb2）；新行的值里有不确定是哪一行的宿主时，算作未知（aab1a47f）。核对改为每次办事都做（fe83715d）：用到没锁住的行，就记下来，带上锁从头再来；做了没有料到的事，整次不写，并记为 `not_foreseen`。
- 最近的现有测试：`src/internal/examples/situations/foreseen_wbtest.mbt`，各例的规则只做一件事。
- 逃逸类别与子类：B1 缺维度，同一条规则里先后做的几件事；A 正式运行时缺核对。
- 类别整改：随机检验的五套词汇里加上附带生的行、按合计取值、指向宿主的新行、按键取或生；`service_test.mbt` 四例按正式运行的方式打开，看核对是否真起作用。
- 普查（推算与实际各走一遍的地方）：规则、集合的行、附带生的行、键、单号、合计、连带删除，都经同一处核对（`Turns::as_foreseen`）；起因所在的行、查找与决策读的行经锁的核对。
- 逃逸证明：
  - `bash scripts/escape-proof.sh src/internal/examples/situations fe506eb8 'what is made along wit*'` 为 red [test-failure]。
  - `bash scripts/escape-proof.sh src/internal/examples/situations fe83715d 'a new row points at the host*'` 为 red [test-failure]。
