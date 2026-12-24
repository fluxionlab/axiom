# 锁已经随连接放开，报告却说没有释放

```escaped-defect
issue: #23
tier: lightweight
mechanism: error-classification
module: driver
lanes: pg
status: closed
fix-commit: 2534a39a
```

- 症状：数据库拒绝执行 `pg_advisory_unlock` 时，后台工人每一轮的 `trigger_errors` 都写着计时器的锁没有释放；升级说明据此写了「之后各轮只报被跳过」。实测（PostgreSQL，修复之前，native 与 js）：三轮都是 `1 fired, 1 errors`，三个计时器都响了，锁没有被占着。js 上还有相反的一处：持锁的连接被数据库结束之后，`release` 什么也不报，native 上报错。
- 根因：计时器的锁用一条专用连接，`release` 失败时驱动结束这条连接，锁随连接放开；但它照样抛出那条语句的错误，调用方分不出锁放开了没有。改为：数据库还在而拒绝的，结束连接后正常返回；连接已断、无从得知数据库是否已放开的，才抛错，native 与 js 相同。
- 同类核对过、没有改的：取锁的各条路径（没有取到、取的途中出错、驱动已关闭）都结束连接；迁移的锁用同一个句柄；保留期清理没有会话级的锁；SQLite 的锁在进程内，释放不会失败。
- 框架管不到的：应用自己实现或包装 `AdvisoryLockHandle`，释放失败时把连接还回池子，锁就一直占着。接口注释与升级说明第 6.2 节写明必须结束那条连接。
- 本条关闭写面关闭任务账本的 OOS-125。
- 回归测试：`src/the_lock_of_the_triggers_test.mbt` 的 `the lock of the triggers: a round that cannot give it back leaves it to the next`、`the lock of the triggers: a round whose session is gone says so, and the next fires`
- red-first：`bash scripts/escape-proof.sh --target native|js src 4733fff4 'the lock of the triggers: a round that cannot*'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，1 条，全部失败（跑在 `6fb70891` 的测试上，之后这个文件没有改过）；第二条在旧驱动的代码上只在 js 上失败
