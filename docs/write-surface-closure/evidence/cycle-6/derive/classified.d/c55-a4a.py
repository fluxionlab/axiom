# M-04 step (8), first part of batch A4: the asynchronous engine without the application of a result. Positions are those of 9b829e7b.
_A = '裁定：第 55 圈，位置取自 9b829e7。'
_E = '（M-04 第 (8) 步 A4 第一部分；命令输出 `evidence/cycle-55/lane-c-a4a/statements.txt` 取自 9b829e7：引擎的每一处语句、准入与各写函数的调用处）'
_CLS = '由声明驱动的框架写'
_G = 'A4a'

# The task table an entry names, once admitted, is the one the schema's binding names.
_PIN = ('任务表由声明定：条目的表名在登记时由定义的目标与 `async_config` 算出（`src/async_computations/engine.mbt:91`、`:107`），'
        '准入（`admission_refusal`，`:346`）要求 schema 在同一目标上有异步计算绑定，且有一条的 `async_config` 与定义的相等（`:284`、`:293`），'
        '并要求这个名字不是这份 schema 的实体表、连接表、框架表或别的目标的任务表（`:247`、`:253`）。'
        '绑定的任务表名由同一个函数从目标与 `async_config` 算出（`:194`），所以准入之后条目的表名就是绑定推出的名字。')
_FW = '任务表是框架表，算作写面（P-4 补充结论八），所以本行留在人口里。'
_PA = '写哪张表、哪几列、哪种变更由声明与源码静态确定，按 P-1 口径 (a) 成立。不带前提。'

# The four lifecycle hooks.
_MOVED = ('第 (5a) 步删去了 `AsyncComputationEngine` 的公开 trait 实现（`population-additions.md` 的 HX-146），'
          '本行在 9b829e7 上是包内私有类型 `ControllerBoundHook`（`src/async_computations/engine.mbt:32`）的同名方法（')
_BOUND = ('这个类型的值在非测试源码里有一处构造，在 `attach` 里（`:158`），随即存进控制器的私有字段 `async_hooks`（`src/runtime/controller.mbt:1101`、`:1448`）；'
          '它带着那个控制器的 schema 的声明（`src/async_computations/engine.mbt:151`、`:160`），准入与这份声明比。')
_TX = '事务由调度器交来，本行的表、列与变更种类不取自它。'


def _hook(pos, body, who):
    return _A + _E + _MOVED + pos + '）。' + _BOUND + body + _PIN + who + _FW + _PA


# The rows of section 3.5 that name a table or a definition and send nothing.
def _names(body):
    return _A + _E + body + _FW + _PA


GROUPS += [
    ('M-04 第 (8) 步 A4 第一部分', _G,
     '`evidence/cycle-55/lane-c-a4a/statements.txt`（逐行语义裁定，不按共用条件成组）',
     '无：逐行裁定，没有孪生行',
     12),
]

ROWS.update({
    'TR-007': (_G, 'impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_setup', _CLS,
        _hook('`:715`–`:732`',
              '写集：引擎每个条目的任务表与它的索引。先对全部条目准入（`:722`），再逐个调 `setup_async_task_table`（`:725`；`src/async_computations/ddl.mbt:281`），'
              '它发的是 `CREATE TABLE IF NOT EXISTS`（`:298`）与 `CREATE INDEX IF NOT EXISTS`（`:325`、`:346`，目标是一列或几列时另有 `:370`），不写任何行。'
              '列名是源码里的常量，其中作用域一列按目标的种类四选一（`:252`）；索引名由表名得出。',
              '存储与 driver 是控制器自己的（`src/runtime/controller.mbt:2166`、`:2204`），本行从存储取方言与标识符的长度上限。')),
    'TR-008': (_G, 'impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_sync_output_produced', _CLS,
        _hook('`:782`–`:807`',
              '写集：一个条目的任务表，变更是删行，由 `invalidate_unapplied_in_tx`（`:480`）执行（`:804`）。条目按调度器所运行的计算的目标找（`:789`），没有就不写；找到的先准入（`:792`）。'
              '删的是状态为 `pending` 或 `success` 的行：目标是一列或几列时另限宿主 id 等于所给的（`:497`–`:505`），没有给宿主 id 或它为空时不发语句（`:798`、`:494`）；目标是字典项、实体或关系时删这张表里全部这样的行（`:516`–`:520`）。',
              '宿主 id 由调度器交来，用来选行。' + _TX)),
    'TR-009': (_G, 'impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_async_scheduled', _CLS,
        _hook('`:810`–`:833`',
              '写集：一个条目的任务表，由 `insert_pending_task_in_tx`（AD-005）执行（`:828`）。条目按调度器所运行的计算的目标找（`:818`），没有就不写；找到的先准入（`:821`）。'
              '插入一行，列是 `status`、`args`、`result`、`freshness_key` 与作用域一列（`:566`、`:615`）；目标是一列或几列且宿主 id 不为空时，插入之前把同一宿主的旧行的 `host_record_id` 置空（`:548`）。',
              '`args` 与新鲜度键取自计算交回的载荷，载荷没有给新鲜度键时按 `args`、定义的 `async_config`、目标与宿主 id 得出（`src/async_computations/ddl.mbt:475`、`:415`），宿主 id 由调度器交来，都是值。' + _TX)),
    'TR-010': (_G, 'impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_mutations_propagated', _CLS,
        _hook('`:836`–`:864`',
              '写集：目标是所删记录的一列的那些条目的任务表，由 `detach_host_tasks_on_delete_in_tx`（`:664`）执行（`:858`）。'
              '条目按删除事件的记录名找（`:852`），这张索引在登记时由目标的实体名建（`:117`）；同一记录名下的条目先全部准入（`:855`）再写。'
              '变更按 `async_config` 的 `orphan_policy` 二选一（`:672`）：`DeleteOnHostDelete` 删这个宿主状态为 `pending` 或 `success` 的行（`:674`），再把余下的行的 `host_record_id` 置空（`:686`）；`ParkOrphanedRecord` 只做置空（`:699`）。',
              '`orphan_policy` 是准入时比过的 `async_config` 的一部分。宿主 id 取自事件，用来选行。' + _TX)),
    'TR-011': (_G, 'AsyncComputationEngine::complete_task_as_worker', _CLS,
        _A + _E + '本行（`src/async_computations/engine.mbt:946`–`:977`）在调用方给的 driver 上发一条 `UPDATE`（`:955`，执行在 `:969`）。'
        '写集：一个条目的任务表的 `result` 与 `status` 两列，`status` 写常量 `success`。条目由调用方给的定义 id 选（`:953`），`bound_entry`（`:447`）在语句之前把它与引擎挂接过的每个控制器的声明各准入一次（`:412`），从没有挂接过即拒绝（`:402`）。' + _PIN +
        '调用方另给任务 id 与结果：前者选行，后者是值，都作参数绑定。'
        'driver 有两种来源，都不改变归类：一是应用自己打开的（OOS-05）；二是内核持有的，取用它的 `Controller::driver` 带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:411`），'
        '但开放 trait 的四个建库钩子方法不带能力就把它交给应用（`:883`、`:930`、`:941`、`:942`，OOS-03）。两种上应用本来就能执行任意 SQL，本行写的表、列与变更种类不随来源变，不增加能力。' + _FW + _PA),
    'TR-012': (_G, 'AsyncComputationEngine::invalidate_unapplied_tasks', _CLS,
        _A + _E + '本行（`src/async_computations/engine.mbt:982`–`:1001`）在控制器自开的框架事务里（`:990`）调 `invalidate_unapplied_in_tx`（`:994`、`:480`）。'
        '写集：一个条目的任务表，变更是删行。条目由调用方给的定义 id 选，在开事务之前与所给控制器的 schema 的声明准入（`:989`）。' + _PIN +
        '删的是状态为 `pending` 或 `success` 的行（`:505`、`:520`），范围由调用方在两种里选：这张表里全部这样的行，或其中一个宿主的；后一种在目标不是一列或几列时报错（`:511`），宿主 id 为空时不发语句（`:494`）。范围与宿主 id 用来选行。' + _FW + _PA),
    'TR-014': (_G, 'AsyncComputationEngine::cleanup_async_tasks', _CLS,
        _A + _E + '本行（`src/async_computations/engine.mbt:1671`–`:1754`）先把全部条目与所给控制器的 schema 的声明准入（`:1697`、`:1698`），再为每个条目各开一个框架事务（`:1710`），在里面调 `cleanup_single_task_table_in_tx`（`:1714`、`:1366`；AD-008）。'
        '本行自己的写集：条目的任务表，变更是删行，按数据库能否锁行走两种写法之一（`:1503`、`:1523`）。' + _PIN +
        '删的是状态在调用方所给清单里的行（`:1429`），其中新鲜度键下还有 `pending` 或 `success` 的行的不删（`:1407`、`:1441`、`:1447`）。清单为空或含非终态时报错（`:1682`、`:1694`），之后用的是核对时抄下的一份（`:1690`）。清单用来选行。'
        '删了行的条目还引出不在本行的写：一是把每个删掉的任务行作为删除事件交给 `Controller::propagate_mutations_in_tx`（`:1575`，TR-124），事件的记录名是任务表名、id 是任务 id（`:1550`），由它们选定下游；'
        '二是把控制器的存储与本事务经上下文交给调用方的回调（`:1561`、`:1562`、`:1569`），这两个字段是 HX-001 与 HX-002，后者属 OOS-03。' + _FW + _PA),
    'AD-001': (_G, 'resolve_task_table_name', _CLS,
        _names('本行（`src/async_computations/ddl.mbt:11`–`:30`）是公开的纯函数，由目标与 `async_config` 算出任务表名：配置里写了名字就用它（`:15`），否则由目标得出（`:18`）。它不发语句，也不交出句柄；归类按以这个名字为表名的写。'
               '在引擎里它有两处调用：登记时算条目的表名（`src/async_computations/engine.mbt:91`），读 schema 时算每个异步计算绑定的表名（`:194`）。' + _PIN +
               '迁移的三处调用（`src/migration/ddl_executor.mbt:828`、`src/migration/manifest.mbt:1590`、`src/migration/recompute_executor.mbt:1682`）给的配置都取自 schema 里声明的计算。'
               '应用也可以自己调用它，给任意的目标与配置，得到的是一个字符串；引擎的公开方法不收表名。')),
    'AD-002': (_G, 'AsyncComputationEngine::register', _CLS,
        _names('本行（`src/async_computations/engine.mbt:75`–`:123`）把应用给的定义存成引擎的一个条目，连同算出的任务表名（`:107`）。它不发语句，不交出句柄；归类按这里定下的表名与 id 所指的任务表上的写；用条目把任务结果写到目标的是 TR-013，由那一行裁定。'
               '定义由应用给，它的目标存的是副本（`:82`）。登记时不与 schema 比；用条目写任务表的每一处都在语句之前准入。' + _PIN +
               '定义的 id 不参与定写到哪里：表名不由它得出；它在引擎里不能为空、不能重复（`:83`、`:88`），引擎的方法用它从调用方给的 id 找条目（`:425`）。'
               '挂接时交给控制器的 handle 用的是 schema 在这个目标上声明的 id，不是定义的 id（`:164`、`:166`）；schema 在这个目标上没有异步计算绑定时才沿用定义的（`:228`），而这样的条目不予准入（`:285`）。')),
    'AD-003': (_G, 'AsyncComputationEngine::task_table_name', _CLS,
        _names('本行（`src/async_computations/engine.mbt:461`–`:466`）按定义 id 找到条目，交回它的任务表名，一个字符串。它不发语句，不交出句柄；归类按以这个名字为表名的写。'
               '交回之前不准入，所以没有挂接过的引擎、与声明不符的定义也得到名字；用条目写任务表的引擎方法各自在语句之前准入，不经过本行：非测试源码里没有对它的调用。' + _PIN +
               '应用拿这个名字能做的，是在自己有的 driver 或事务上写 SQL（OOS-05、OOS-03），有没有本行都一样。')),
    'AD-004': (_G, 'AsyncComputationEngine::registered_computation_ids', _CLS,
        _names('本行（`src/async_computations/engine.mbt:470`–`:474`）交回各条目的定义 id，一个新的字符串数组。它不发语句，不交出句柄；归类按这个 id 所指的任务表上的写；用 id 选条目、把任务结果写到目标的是 TR-013，由那一行裁定。'
               '非测试源码里没有对它的调用。应用把 id 交回引擎的方法时，它选出一个条目（`:425`），能选的限于登记过的；写任务表的方法在语句之前对选出的条目准入。' + _PIN)),
    'AD-005': (_G, 'insert_pending_task_in_tx', _CLS,
        _A + _E + '本行（`src/async_computations/engine.mbt:530`–`:661`）是包内私有函数，在所给事务上写所给条目的任务表。非测试源码里有一处调用，在 TR-009 里（`:828`），条目在那里先已准入（`:821`）。' + _PIN +
        '写集：插入一行，列是 `status`、`args`、`result`、`freshness_key` 与作用域一列，`status` 是常量 `pending`，`result` 是空；目标是一列或几列时作用域一列是 `host_record_id`（`:566`），'
        '目标是字典项、实体或关系时按种类是 `global_key`、`entity_name` 或 `relation_name`，值是目标的名字（`:614`、`:615`；`src/async_computations/ddl.mbt:252`）。目标是一列或几列且宿主 id 不为空时，插入之前把同一宿主的旧行的 `host_record_id` 置空（`src/async_computations/engine.mbt:548`）。'
        '`args`、新鲜度键与宿主 id 由 TR-009 交来，都作参数绑定。' + _FW + _PA),
})
