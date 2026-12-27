# 查询交出去的 id，应用没有办法再写给别人

```escaped-defect
issue: #63
tier: capability
mechanism: capability-gap
module: model
lanes: contract, compile
status: closed
fix-commit: fae51f648695623e967934d7ab8f85f46a91ddf8
```

一行的 id 能用 `Id::parse` 收进来，写出去却要 `Cap`，只有框架自己的包拿得到。应用写一个接口，查到一行以后没法把它的 id 告诉页面，页面也就没法在下一次派发里说是哪一行。会变的引用、时区、向量、大对象也一样，只能收，不能发。

- 设计：交出去的与收进来的是同一种写法，来回一趟不变。单个值用 `text`，成段 JSON 的用 `to_json`。`Id::text` 不再要 `Cap`。
- 新增的公开接口：`Points::text`、`Zone::text`、`Blob::to_json`、`Vector::to_json`；`Id::text` 少一个参数。
- 不多给的：`Blob::to_json` 只有键、大小与类型，没有内容。拿着它的人不能在派发里用：只有交上来的那个人能用，另一个人用了以 `bad_value` 拒绝。没登录的人都算同一个人，这一点写在它的说明里。
- 不向后兼容的一处：原来写 `id.text(cap)` 的要改成 `id.text()`。旧写法编译不过，守在 `scripts/must-not-compile/src/refused/old_ways.mbt`。
- 覆盖：`src/handed_on/round_trip_test.mbt` 的五条，每种值一条，放在 `src/internal` 之外，与应用拿到的公开接口相同；native 与 js 都跑。
- 判别力：把五处写法各改坏一次（文字后面多一个字，或数字加一），对应的那条都变红。
