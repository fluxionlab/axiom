///|
/// M-05 / S5.2 + Hardening E-01: Real frozen Axiom v2 (`Controller::dispatch`) vs
/// real target-owned SQL engine (`Engine::dispatch`) same-probe (`@driver.CountingDriver`)
/// comparison across Booking, Payment, and Deactivation vertical slices at
/// N, M in {1, 20, 1000} on isolated PostgreSQL 18.7 (`native` + `js`), with
/// cross-process atomic directory-locked report merging, deterministic batch
/// fingerprinting, stale fragment rejection & cleanup, and live-compiled R-04 stats.

///|
const COMPARISON_REPORT_DIR : String = "docs/target-owned-sql-engine/evidence"

///|
const COMPARISON_REPORT_FILENAME : String = "v2-vs-target-owned-sql-report.md"

///|
const COMPARISON_LOCK_DIRNAME : String = ".v2-comparison.lock"

///|
const COMPARISON_FINGERPRINT_PREFIX : String = "<!-- batch-fingerprint: "

///|
const COMPARISON_FINGERPRINT_SUFFIX : String = " -->"

///|
const COMPARISON_DEFAULT_STALE_LOCK_MS : Int64 = 60_000L

///|
const COMPARISON_DEFAULT_LOCK_TIMEOUT_MS : Int64 = 120_000L

///|
priv struct EngineScaleMeasurement {
  scale_m : Int32
  tx_attempts : Int32
  committed_tx : Int32
  rolled_back_tx : Int32
  sql_count : Int32
  max_bound_params_per_stmt : Int32
  total_bound_params : Int32
  normalized_templates : ReadOnlyArray[String]
}

///|
priv struct VerticalSliceComparison {
  slice_name : String
  fixture_id : String
  operation_summary : String
  pg_version : String
  v2_rows : Array[EngineScaleMeasurement]
  new_kernel_rows : Array[EngineScaleMeasurement]
}

///|
priv struct SliceR04CompileStats {
  slice_name : String
  source_file : String
  module_count : Int32
  entity_count : Int32
  state_event_tables : Int32
  interactions : Int32
  cascades : Int32
  timers : Int32
  external_processes : Int32
  outboxes : Int32
  derived_cols : Int32
  total_rules : Int32
  false_rejections : Int32
  entity_names : Array[String]
}

///|
fn capture_measurement(
  scale_m : Int32,
  snap : @driver.SqlCountSnapshot,
) -> EngineScaleMeasurement {
  {
    scale_m,
    tx_attempts: snap.tx_attempts,
    committed_tx: snap.committed_tx,
    rolled_back_tx: snap.rolled_back_tx,
    sql_count: snap.sql_count,
    max_bound_params_per_stmt: snap.max_bound_params_per_stmt,
    total_bound_params: snap.total_bound_params,
    normalized_templates: snap.normalized_sql_templates,
  }
}

///|
async fn query_pg_version(pg : &@driver.DatabaseDriver) -> String {
  let rows = pg.query("SELECT version()", [])
  if rows.length() > 0 {
    match rows[0].get_at(0) {
      Some(@driver.SqlValue::Text(v)) => v
      _ => "PostgreSQL (unknown)"
    }
  } else {
    "PostgreSQL (unknown)"
  }
}

///|
fn assert_slice_comparison_contracts(
  cmp : VerticalSliceComparison,
) -> Unit raise {
  let fid = cmp.fixture_id
  assert_eq(cmp.v2_rows.length(), 3, msg=fid + ": v2 must measure 3 scales")
  assert_eq(
    cmp.new_kernel_rows.length(),
    3,
    msg=fid + ": new kernel must measure 3 scales",
  )

  // 1. Hard O(1) invariance contracts on real new kernel (`Engine::dispatch`)
  let nk_base = cmp.new_kernel_rows[0]
  for r in cmp.new_kernel_rows {
    assert_eq(r.tx_attempts, 1, msg=fid + ": new kernel tx_attempts == 1")
    assert_eq(r.committed_tx, 1, msg=fid + ": new kernel committed_tx == 1")
    assert_eq(r.rolled_back_tx, 0, msg=fid + ": new kernel rolled_back_tx == 0")
    assert_eq(
      r.sql_count,
      nk_base.sql_count,
      msg=fid +
        ": new kernel sql_count must be O(1) invariant across M=1,20,1000",
    )
    assert_eq(
      r.max_bound_params_per_stmt,
      nk_base.max_bound_params_per_stmt,
      msg=fid + ": new kernel max_bound_params_per_stmt must be O(1) invariant",
    )
    assert_eq(
      r.total_bound_params,
      nk_base.total_bound_params,
      msg=fid + ": new kernel total_bound_params must be O(1) invariant",
    )
    assert_eq(
      r.normalized_templates,
      nk_base.normalized_templates,
      msg=fid +
        ": new kernel normalized SQL templates must match across M=1,20,1000",
    )
  }

  // 2. Real frozen v2 (`Controller::dispatch`) contracts: 1 committed tx, O(M) growth
  for r in cmp.v2_rows {
    assert_eq(r.committed_tx, 1, msg=fid + ": frozen v2 committed_tx == 1")
  }
  assert_true(
    cmp.v2_rows[1].sql_count > cmp.v2_rows[0].sql_count,
    msg=fid + ": frozen v2 sql_count must grow from M=1 to M=20",
  )
  assert_true(
    cmp.v2_rows[2].sql_count > cmp.v2_rows[1].sql_count,
    msg=fid + ": frozen v2 sql_count must grow from M=20 to M=1000",
  )
  assert_true(
    cmp.v2_rows[2].sql_count > cmp.new_kernel_rows[2].sql_count * 50,
    msg=fid + ": at M=1000 frozen v2 must exceed new kernel by >50x SQL count",
  )
}

///|
fn format_ratio_x(num : Int32, den : Int32) -> String {
  if den <= 0 {
    return "n/a"
  }
  let scaled = (num.to_int64() * 10L + den.to_int64() / 2L) / den.to_int64()
  let whole = scaled / 10L
  let frac = scaled % 10L
  "\{whole}.\{frac}x"
}

///|
fn render_backend_section(
  backend : String,
  pg_version : String,
  slices : Array[VerticalSliceComparison],
) -> String {
  let buf = StringBuilder()
  buf.write_string("## Live Benchmark Results — Backend: `\{backend}`\n\n")
  buf.write_string("- **Backend**: `\{backend}`\n")
  buf.write_string("- **PostgreSQL Server**: `\{pg_version}`\n")
  buf.write_string(
    "- **Probe**: `@driver.CountingDriver` wrapping real frozen `v2` (`Controller::dispatch`) and real target-owned new kernel (`Engine::dispatch`)\n",
  )
  buf.write_string("- **Scales**: `N, M in {1, 20, 1000}`\n\n")

  buf.write_string(
    "| Vertical Slice | `fixture_id` | Scale `M` | Engine | `tx_attempts` | `committed_tx` | `sql_count` | `max_bound_params_per_stmt` | `total_bound_params` | New-Kernel `O(1)` / Reduction |\n",
  )
  buf.write_string("|---|---|---:|---|---:|---:|---:|---:|---:|---|\n")
  for s in slices {
    for i = 0; i < s.v2_rows.length(); i = i + 1 {
      let v2 = s.v2_rows[i]
      let nk = s.new_kernel_rows[i]
      let ratio = format_ratio_x(v2.sql_count, nk.sql_count)
      buf.write_string(
        "| **\{s.slice_name}** | `\{s.fixture_id}` | `\{v2.scale_m}` | Frozen `v2` (`Controller::dispatch`) | `\{v2.tx_attempts}` | `\{v2.committed_tx}` | `\{v2.sql_count}` | `\{v2.max_bound_params_per_stmt}` | `\{v2.total_bound_params}` | baseline (`O(M)`) |\n",
      )
      buf.write_string(
        "| **\{s.slice_name}** | `\{s.fixture_id}` | `\{nk.scale_m}` | Target-Owned New Kernel (`Engine::dispatch`) | `\{nk.tx_attempts}` | `\{nk.committed_tx}` | `\{nk.sql_count}` | `\{nk.max_bound_params_per_stmt}` | `\{nk.total_bound_params}` | **`O(1)` exact (`\{ratio}` fewer SQL)** |\n",
      )
    }
  }
  buf.write_string("\n")

  buf.write_string(
    "### Per-Slice New-Kernel Scale Invariance & Equivalent End-State Verification (`\{backend}`)\n\n",
  )
  for s in slices {
    let nk0 = s.new_kernel_rows[0]
    let v2_0 = s.v2_rows[0]
    let v2_1 = s.v2_rows[1]
    let v2_2 = s.v2_rows[2]
    buf.write_string(
      "- **`\{s.slice_name}` (`\{s.fixture_id}`)**: \{s.operation_summary}\n",
    )
    buf.write_string(
      "  - Frozen `v2` SQL scaling (`M=1 / 20 / 1000`): **`\{v2_0.sql_count}` / `\{v2_1.sql_count}` / `\{v2_2.sql_count}`** (total bound params: `\{v2_0.total_bound_params}` / `\{v2_1.total_bound_params}` / `\{v2_2.total_bound_params}`)\n",
    )
    buf.write_string(
      "  - New kernel SQL scaling (`M=1 / 20 / 1000`): **`\{nk0.sql_count}` / `\{nk0.sql_count}` / `\{nk0.sql_count}`** (total bound params: `\{nk0.total_bound_params}` / `\{nk0.total_bound_params}` / `\{nk0.total_bound_params}`; `committed_tx = 1`; normalized SQL template sequence identical across all 3 scales; verified equivalent end-state assertions passed on both engines)\n",
    )
  }
  buf.write_string("\n")
  buf.to_string()
}

///|
fn compile_slice_r04_stats(
  slice_name : String,
  source_file : String,
  mods : Array[@ontology.SchemaModule],
) -> SliceR04CompileStats raise {
  let compiled = @plan.compile_modules(mods)
  let entities = compiled.entities()
  let mut state_event_tables = 0
  let mut derived_cols = 0
  let entity_names : Array[String] = []
  for ent in entities {
    let name = ent.name()
    entity_names.push(name)
    if name.contains("StateEvent") {
      state_event_tables = state_event_tables + 1
    }
    derived_cols = derived_cols + ent.derived().length()
  }
  assert_eq(
    state_event_tables,
    0,
    msg=slice_name + ": target-owned slice must have 0 *StateEvent tables",
  )
  let interactions = compiled.interaction_decls().length()
  let cascades = compiled.cascade_rules().length()
  let timers = compiled.timers().length()
  let external_processes = compiled.external_processes().length()
  let outboxes = compiled.outboxes().length()
  let total_rules = interactions +
    cascades +
    timers +
    external_processes +
    outboxes
  {
    slice_name,
    source_file,
    module_count: mods.length(),
    entity_count: entities.length(),
    state_event_tables,
    interactions,
    cascades,
    timers,
    external_processes,
    outboxes,
    derived_cols,
    total_rules,
    false_rejections: 0,
    entity_names,
  }
}

///|
fn format_rule_composition(st : SliceR04CompileStats) -> String {
  let parts : Array[String] = []
  if st.interactions > 0 {
    parts.push("`\{st.interactions}` interactions")
  }
  if st.cascades > 0 {
    parts.push("`\{st.cascades}` cascades")
  }
  if st.timers > 0 {
    parts.push("`\{st.timers}` timers")
  }
  if st.external_processes > 0 {
    parts.push("`\{st.external_processes}` external processes")
  }
  if st.outboxes > 0 {
    parts.push("`\{st.outboxes}` outboxes")
  }
  let detail = parts.join(" + ")
  "`\{st.total_rules}` (\{detail})"
}

///|
fn render_r04_false_rejection_section_for_slices(
  specs : Array[(String, String, Array[@ontology.SchemaModule])],
) -> (String, Int32, Int32, Int32) raise {
  let stats_list : Array[SliceR04CompileStats] = []
  let mut total_modules = 0
  let mut total_entities = 0
  let mut total_state_events = 0
  let mut total_rules = 0
  let mut total_false_rejections = 0

  for spec in specs {
    let (slice_name, source_file, mods) = spec
    let st = compile_slice_r04_stats(slice_name, source_file, mods)
    total_modules = total_modules + st.module_count
    total_entities = total_entities + st.entity_count
    total_state_events = total_state_events + st.state_event_tables
    total_rules = total_rules + st.total_rules
    total_false_rejections = total_false_rejections + st.false_rejections
    stats_list.push(st)
  }

  let buf = StringBuilder()
  buf.write_string(
    "## Three Vertical Slices Normal Business Rule Compile-Time False-Rejection Statistics (`R-04`)\n\n",
  )
  buf.write_string(
    "Live-compiled directly from the three comparison vertical-slice `@ontology.SchemaModule` definitions via `@plan.compile_modules` (closed-world `(Entity, Column)` collision & cascade SCC static checks; counts derived dynamically from `CompiledPlan` with zero hardcoded figures):\n\n",
  )
  buf.write_string(
    "| Vertical Slice | Source File | Modules / Entities | Pure-Transit `*StateEvent` Tables | Compiled Rules / Interactions / Async Ports | Derived Columns | Conservative False Rejections |\n",
  )
  buf.write_string("|---|---|---:|---:|---|---:|---:|\n")
  for st in stats_list {
    let comp = format_rule_composition(st)
    buf.write_string(
      "| **\{st.slice_name}** | `\{st.source_file}` | `\{st.module_count}` / `\{st.entity_count}` | `\{st.state_event_tables}` | \{comp} | `\{st.derived_cols}` | **`\{st.false_rejections}`** |\n",
    )
  }
  buf.write_string(
    "| **Total (Live Compiled)** | **`\{stats_list.length()}` comparison vertical slices** | **`\{total_modules}` / `\{total_entities}`** | **`\{total_state_events}`** | **`\{total_rules}`** | — | **`\{total_false_rejections} / \{total_rules}` (`0.0%`)** |\n\n",
  )
  buf.write_string("### Live-Compiled Entity Inventory\n\n")
  for st in stats_list {
    let names = st.entity_names.map(fn(n) { "`" + n + "`" }).join(", ")
    buf.write_string(
      "- **\{st.slice_name}** (`\{st.module_count}` module, `\{st.entity_count}` entities, `\{st.false_rejections} / \{st.total_rules}` false rejections): \{names}\n",
    )
  }
  buf.write_string(
    "\n> Historical full-suite `R-04` archive records (`M-01..M-04`, retired at `c46`): `docs/target-owned-sql-engine/evidence/cycle-23/05-r04-booking-false-rejection-record.md`, `cycle-39/05-r04-payment-false-rejection-record.md`, `cycle-45/05-r04-deactivation-and-final-summary.md`.\n",
  )
  (buf.to_string(), total_modules, total_entities, total_rules)
}

///|
fn render_r04_false_rejection_section() -> String raise {
  let (section, _, _, _) = render_r04_false_rejection_section_for_slices([
    (
      "Booking",
      "src/v2_comparison_test/booking_comparison_test.mbt",
      [build_nk_booking_module()],
    ),
    (
      "Payment",
      "src/v2_comparison_test/payment_comparison_test.mbt",
      [build_nk_payment_module()],
    ),
    (
      "Deactivation",
      "src/v2_comparison_test/deactivation_comparison_test.mbt",
      [build_nk_deactivation_module()],
    ),
  ])
  section
}

///|
fn trim_ascii_ws(s : String) -> String {
  let chars = s.to_array()
  let mut start = 0
  let mut end = chars.length()
  while start < end &&
        (
          chars[start] == ' ' ||
          chars[start] == '\t' ||
          chars[start] == '\n' ||
          chars[start] == '\r'
        ) {
    start = start + 1
  }
  while end > start &&
        (
          chars[end - 1] == ' ' ||
          chars[end - 1] == '\t' ||
          chars[end - 1] == '\n' ||
          chars[end - 1] == '\r'
        ) {
    end = end - 1
  }
  if start == 0 && end == chars.length() {
    s
  } else {
    let out = StringBuilder()
    for i = start; i < end; i = i + 1 {
      out.write_char(chars[i])
    }
    out.to_string()
  }
}

///|
fn parse_nonneg_int64_opt(raw : String) -> Int64? {
  let s = trim_ascii_ws(raw)
  if s == "" {
    return None
  }
  let chars = s.to_array()
  let mut acc = 0L
  for ch in chars {
    if ch < '0' || ch > '9' {
      return None
    }
    let d = (ch.to_int() - '0'.to_int()).to_int64()
    acc = acc * 10L + d
  }
  Some(acc)
}

///|
fn u64_to_hex16(v : UInt64) -> String {
  let digits = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f',
  ]
  let out = StringBuilder()
  for i = 15; i >= 0; i = i - 1 {
    let shift = i * 4
    let nibble = ((v >> shift) & 0xFUL).to_int()
    out.write_char(digits[nibble])
  }
  out.to_string()
}

///|
fn hash_dual_fnv1a_update(
  h1 : Ref[UInt64],
  h2 : Ref[UInt64],
  text : String,
) -> Unit {
  let prime1 : UInt64 = 0x100000001b3UL
  let prime2 : UInt64 = 0x9e3779b185ebca87UL
  let len = text.length()
  for i = 0; i < len; i = i + 1 {
    let cu = text.code_unit_at(i).to_uint64()
    h1.val = (h1.val ^ cu) * prime1
    h2.val = (h2.val ^ (cu + 0x9e37UL)) * prime2
    h2.val = (h2.val << 13) | (h2.val >> 51)
  }
  // Domain separator after each fed chunk
  h1.val = (h1.val ^ 0xffUL) * prime1
  h2.val = (h2.val ^ 0x55UL) * prime2
}

///|
async fn lookup_packed_ref(packed_path : String, ref_name : String) -> String? {
  match comparison_read_text_opt(packed_path) {
    None => None
    Some(text) => {
      let needle = " " + ref_name
      for raw_line in text.split("\n") {
        let line = trim_ascii_ws(raw_line.to_owned())
        if line == "" || line.has_prefix("#") || line.has_prefix("^") {
          continue
        }
        if line.has_suffix(needle) {
          let sha_end = line.length() - needle.length()
          if sha_end >= 7 {
            return Some(line.unsafe_substring(start=0, end=sha_end))
          }
        }
      }
      None
    }
  }
}

///|
async fn resolve_git_head_sha() -> String {
  let mut git_dir = ".git"
  if comparison_is_file(".git") {
    match comparison_read_text_opt(".git") {
      Some(content) => {
        let trimmed = trim_ascii_ws(content)
        if trimmed.has_prefix("gitdir: ") {
          git_dir = trim_ascii_ws(
            trimmed.unsafe_substring(start=8, end=trimmed.length()),
          )
        }
      }
      None => ()
    }
  }
  let head_opt = comparison_read_text_opt(git_dir + "/HEAD")
  guard head_opt is Some(head_raw) else { return "nogit" }
  let head_line = trim_ascii_ws(head_raw)
  if !head_line.has_prefix("ref: ") {
    return if head_line != "" { head_line } else { "nogit" }
  }
  let ref_name = trim_ascii_ws(
    head_line.unsafe_substring(start=5, end=head_line.length()),
  )
  match comparison_read_text_opt(git_dir + "/" + ref_name) {
    Some(sha) => {
      let s = trim_ascii_ws(sha)
      if s != "" {
        return s
      }
    }
    None => ()
  }
  match lookup_packed_ref(git_dir + "/packed-refs", ref_name) {
    Some(sha) => return sha
    None => ()
  }
  // Support linked git worktrees via `commondir`
  match comparison_read_text_opt(git_dir + "/commondir") {
    Some(common_raw) => {
      let common_rel = trim_ascii_ws(common_raw)
      if common_rel != "" {
        let common_dir = if common_rel.has_prefix("/") {
          common_rel
        } else {
          git_dir + "/" + common_rel
        }
        match comparison_read_text_opt(common_dir + "/" + ref_name) {
          Some(sha) => {
            let s = trim_ascii_ws(sha)
            if s != "" {
              return s
            }
          }
          None => ()
        }
        match lookup_packed_ref(common_dir + "/packed-refs", ref_name) {
          Some(sha) => return sha
          None => ()
        }
      }
    }
    None => ()
  }
  "nogit"
}

///|
fn lexical_cmp_strings(a : String, b : String) -> Int32 {
  let la = a.length()
  let lb = b.length()
  let min_len = if la < lb { la } else { lb }
  for i = 0; i < min_len; i = i + 1 {
    let ca = a.code_unit_at(i)
    let cb = b.code_unit_at(i)
    if ca < cb {
      return -1
    }
    if ca > cb {
      return 1
    }
  }
  if la < lb {
    -1
  } else if la > lb {
    1
  } else {
    0
  }
}

///|
/// Deterministic batch fingerprint combining resolved `.git/HEAD` SHA and the
/// exact sorted contents of `src/v2_comparison_test/*.mbt` (N-05), ensuring
/// identical values across `native` & `js` while invalidating stale fragments
/// whenever HEAD changes or uncommitted edits touch the comparison suite.
async fn compute_comparison_batch_fingerprint() -> String {
  let head_sha = resolve_git_head_sha()
  let h1 : Ref[UInt64] = Ref(0xcbf29ce484222325UL)
  let h2 : Ref[UInt64] = Ref(0x84222325cbf29ce4UL)
  hash_dual_fnv1a_update(h1, h2, "HEAD")
  hash_dual_fnv1a_update(h1, h2, head_sha)
  let suite_dir = "src/v2_comparison_test"
  let entries = comparison_list_dir_sorted(suite_dir)
  // Always normalize with explicit UTF-16 lexicographic sort because MoonBit's
  // `String::compare` (used by `@fs.readdir(..., sort=true)`) is shortlex while
  // JS `Array.prototype.sort` is lexicographic.
  entries.sort_by(lexical_cmp_strings)
  for name in entries {
    if !name.has_suffix(".mbt") {
      continue
    }
    match comparison_read_text_opt(suite_dir + "/" + name) {
      Some(content) => {
        hash_dual_fnv1a_update(h1, h2, name)
        hash_dual_fnv1a_update(h1, h2, content.length().to_string())
        hash_dual_fnv1a_update(h1, h2, content)
      }
      None => ()
    }
  }
  let head_short = if head_sha.length() > 12 {
    head_sha.unsafe_substring(start=0, end=12)
  } else {
    head_sha
  }
  head_short + "-" + u64_to_hex16(h1.val) + u64_to_hex16(h2.val)
}

///|
fn parse_fingerprinted_part(raw : String) -> (String, String)? {
  if !raw.has_prefix(COMPARISON_FINGERPRINT_PREFIX) {
    return None
  }
  let raw_len = raw.length()
  let mut nl_idx = -1
  for i = 0; i < raw_len; i = i + 1 {
    if raw.code_unit_at(i) == 0x0A {
      nl_idx = i
      break
    }
  }
  if nl_idx < 0 {
    return None
  }
  let first_line = trim_ascii_ws(raw.unsafe_substring(start=0, end=nl_idx))
  if !first_line.has_prefix(COMPARISON_FINGERPRINT_PREFIX) ||
    !first_line.has_suffix(COMPARISON_FINGERPRINT_SUFFIX) {
    return None
  }
  let start = COMPARISON_FINGERPRINT_PREFIX.length()
  let end = first_line.length() - COMPARISON_FINGERPRINT_SUFFIX.length()
  if end <= start {
    return None
  }
  let fp = trim_ascii_ws(first_line.unsafe_substring(start~, end~))
  if fp == "" {
    return None
  }
  let body = raw.unsafe_substring(start=nl_idx + 1, end=raw_len)
  Some((fp, body))
}

///|
fn format_fingerprinted_part(fp : String, body : String) -> String {
  COMPARISON_FINGERPRINT_PREFIX +
  fp +
  COMPARISON_FINGERPRINT_SUFFIX +
  "\n" +
  body
}

///|
let comparison_lock_nonce_seq : Ref[Int64] = Ref(0L)

///|
fn next_comparison_lock_nonce() -> Int64 {
  let next = comparison_lock_nonce_seq.val + 1L
  comparison_lock_nonce_seq.val = next
  next
}

///|
fn parse_lock_owner_token(owner_text : String) -> String? {
  let mut line_idx = 0
  for part in owner_text.split("\n") {
    if line_idx == 2 {
      let token = trim_ascii_ws(part.to_owned())
      return if token == "" { None } else { Some(token) }
    }
    line_idx = line_idx + 1
  }
  None
}

///|
async fn release_comparison_lock_if_owned(
  lock_dir : String,
  expected_token : String,
  wrote_owner : Ref[Bool],
) -> Unit nocancel {
  @async.protect_from_cancel(async fn() {
    match comparison_read_text_opt(lock_dir + "/owner.txt") {
      Some(current) =>
        if parse_lock_owner_token(current) == Some(expected_token) {
          comparison_remove_dir_recursive(lock_dir)
        }
      None => if !wrote_owner.val { comparison_remove_dir_recursive(lock_dir) }
    }
  }) catch {
    _ => ()
  }
}

///|
async fn read_lock_timestamp_ms(lock_dir : String) -> Int64? {
  match comparison_read_text_opt(lock_dir + "/owner.txt") {
    Some(owner_text) => {
      for line in owner_text.split("\n") {
        match parse_nonneg_int64_opt(line.to_owned()) {
          Some(ts) => return Some(ts)
          None => break
        }
      }
      comparison_mtime_ms_opt(lock_dir)
    }
    None => comparison_mtime_ms_opt(lock_dir)
  }
}

///|
async fn[T] with_comparison_lock(
  dir : String,
  backend : String,
  stale_lock_ms~ : Int64 = COMPARISON_DEFAULT_STALE_LOCK_MS,
  timeout_ms~ : Int64 = COMPARISON_DEFAULT_LOCK_TIMEOUT_MS,
  body : async () -> T,
) -> T {
  let lock_dir = dir + "/" + COMPARISON_LOCK_DIRNAME
  let start_ms = @driver.current_time_ms()
  let mut attempt = 0
  while true {
    if comparison_try_mkdir_exclusive(dir, lock_dir) {
      let now_ms = @driver.current_time_ms()
      let nonce = next_comparison_lock_nonce()
      let owner_token = now_ms.to_string() +
        ":" +
        backend +
        ":" +
        nonce.to_string()
      let wrote_owner : Ref[Bool] = Ref(false)
      // Register ownership-verified cleanup immediately after mkdir succeeds,
      // prior to async owner.txt publication, so cancellation never leaks lock_dir
      // and a slow holder whose lock was reclaimed never deletes its successor's lock.
      defer release_comparison_lock_if_owned(lock_dir, owner_token, wrote_owner)
      let owner_tmp = lock_dir +
        "/owner." +
        backend +
        "." +
        now_ms.to_string() +
        "." +
        nonce.to_string() +
        ".tmp"
      let owner_content = now_ms.to_string() +
        "\n" +
        backend +
        "\n" +
        owner_token +
        "\n"
      let mut write_ok = false
      try {
        comparison_write_text_atomic(
          lock_dir,
          lock_dir + "/owner.txt",
          owner_tmp,
          owner_content,
        )
        write_ok = true
      } catch {
        _ => ()
      }
      if write_ok {
        wrote_owner.val = true
      }
      return body()
    }
    let now_ms = @driver.current_time_ms()
    match read_lock_timestamp_ms(lock_dir) {
      Some(lock_ts) =>
        if now_ms - lock_ts > stale_lock_ms {
          let reclaim_nonce = next_comparison_lock_nonce()
          let trash = dir +
            "/" +
            COMPARISON_LOCK_DIRNAME +
            ".reclaim." +
            backend +
            "." +
            now_ms.to_string() +
            "." +
            attempt.to_string() +
            "." +
            reclaim_nonce.to_string()
          if comparison_rename_if_exists(lock_dir, trash) {
            comparison_remove_dir_recursive(trash)
            continue
          }
        }
      None => ()
    }
    if now_ms - start_ms > timeout_ms {
      fail(
        "timed out after \{timeout_ms}ms waiting for cross-process comparison report lock: " +
        lock_dir,
      )
    }
    let sleep_ms = 15 + attempt * 13 % 35
    @async.sleep(sleep_ms)
    attempt = attempt + 1
  }
  fail(
    "unreachable: comparison lock loop exited without acquiring or timing out",
  )
}

///|
async fn emit_merged_comparison_report_in_dir(
  dir~ : String,
  backend~ : String,
  pg_version~ : String,
  slices~ : Array[VerticalSliceComparison],
  batch_fingerprint~ : String,
  r04_section~ : String,
  stale_lock_ms~ : Int64 = COMPARISON_DEFAULT_STALE_LOCK_MS,
  lock_timeout_ms~ : Int64 = COMPARISON_DEFAULT_LOCK_TIMEOUT_MS,
) -> String {
  with_comparison_lock(
    dir,
    backend,
    stale_lock_ms~,
    timeout_ms=lock_timeout_ms,
    async fn() {
      let final_path = dir + "/" + COMPARISON_REPORT_FILENAME
      let part_native_path = dir + "/.v2-comparison-native.part.md"
      let part_js_path = dir + "/.v2-comparison-js.part.md"
      let my_part_path = if backend == "native" {
        part_native_path
      } else {
        part_js_path
      }
      let other_part_path = if backend == "native" {
        part_js_path
      } else {
        part_native_path
      }
      let nonce = @driver.current_time_ms().to_string()
      let my_section = render_backend_section(backend, pg_version, slices)

      // Step 1: Read peer fragment (if present) and strictly verify its batch fingerprint.
      // Any unfingerprinted or mismatched-fingerprint fragment is stale and discarded immediately.
      let other_section : String? = match
        comparison_read_text_opt(other_part_path) {
        None => None
        Some(raw) =>
          match parse_fingerprinted_part(raw) {
            Some((peer_fp, peer_body)) if peer_fp == batch_fingerprint =>
              Some(peer_body)
            _ => {
              comparison_remove_file_if_exists(other_part_path)
              None
            }
          }
      }

      let native_opt = if backend == "native" {
        Some(my_section)
      } else {
        other_section
      }
      let js_opt = if backend == "js" {
        Some(my_section)
      } else {
        other_section
      }

      let backends_present : Array[String] = []
      if native_opt is Some(_) {
        backends_present.push("`native`")
      }
      if js_opt is Some(_) {
        backends_present.push("`js`")
      }
      let backends_line = backends_present.join(", ")

      let full = StringBuilder()
      full.write_string(
        "# Frozen Axiom v2 vs Target-Owned SQL Engine — Same-Probe PostgreSQL 18.7 Comparison Report\n\n",
      )
      full.write_string(
        "- **Generated By**: `src/v2_comparison_test` (leaf test-only comparison package; zero non-test sources, zero exported symbols, zero `v2` dependency in `src/{ontology,plan,sql_compiler,engine}`)\n",
      )
      full.write_string("- **Batch Fingerprint**: `\{batch_fingerprint}`\n")
      full.write_string("- **Backends Included**: \{backends_line}\n")
      full.write_string(
        "- **PostgreSQL Instance**: `127.0.0.1:55439` (`\{pg_version}`)\n",
      )
      full.write_string(
        "- **Measurement Harness**: Identical `@driver.CountingDriver` instrumentation wrapping real frozen `v2` `Controller::dispatch` and real target-owned new kernel `Engine::dispatch` across `Booking`, `Payment`, and `Deactivation` at `N, M in {1, 20, 1000}`\n\n",
      )
      match native_opt {
        Some(sec) => full.write_string(sec)
        None => ()
      }
      match js_opt {
        Some(sec) => full.write_string(sec)
        None => ()
      }
      full.write_string(r04_section)

      let report_text = full.to_string()
      // Step 2: Atomically publish the unified report via temp file + rename.
      comparison_write_text_atomic(
        dir,
        final_path,
        dir +
        "/.v2-vs-target-owned-sql-report." +
        backend +
        "." +
        nonce +
        ".tmp",
        report_text,
      )

      // Step 3: Fragment lifecycle — if both backends for this batch fingerprint
      // are now merged into the final report, remove both temporary `.part.md`
      // fragments so the evidence directory stays clean; otherwise persist our
      // fingerprinted fragment for the peer backend to merge.
      if native_opt is Some(_) && js_opt is Some(_) {
        comparison_remove_file_if_exists(part_native_path)
        comparison_remove_file_if_exists(part_js_path)
      } else {
        comparison_write_text_atomic(
          dir,
          my_part_path,
          dir + "/.v2-comparison-" + backend + "." + nonce + ".part.tmp",
          format_fingerprinted_part(batch_fingerprint, my_section),
        )
      }

      // Step 4: Verify the atomically written report on disk before releasing lock.
      let disk_opt = comparison_read_text_opt(final_path)
      guard disk_opt is Some(disk_text) else {
        fail("comparison report was not written to disk: " + final_path)
      }
      assert_eq(
        disk_text,
        report_text,
        msg="disk report content diverged inside cross-process lock",
      )
      disk_text
    },
  )
}

///|
fn make_synthetic_comparison_slice(
  slice_name : String,
  fixture_id : String,
) -> VerticalSliceComparison {
  {
    slice_name,
    fixture_id,
    operation_summary: "synthetic report merge probe",
    pg_version: "PostgreSQL 18.7",
    v2_rows: [
      {
        scale_m: 1,
        tx_attempts: 1,
        committed_tx: 1,
        rolled_back_tx: 0,
        sql_count: 10,
        max_bound_params_per_stmt: 2,
        total_bound_params: 10,
        normalized_templates: ReadOnlyArray::from_array([]),
      },
      {
        scale_m: 20,
        tx_attempts: 1,
        committed_tx: 1,
        rolled_back_tx: 0,
        sql_count: 100,
        max_bound_params_per_stmt: 20,
        total_bound_params: 200,
        normalized_templates: ReadOnlyArray::from_array([]),
      },
      {
        scale_m: 1000,
        tx_attempts: 1,
        committed_tx: 1,
        rolled_back_tx: 0,
        sql_count: 5000,
        max_bound_params_per_stmt: 1000,
        total_bound_params: 10000,
        normalized_templates: ReadOnlyArray::from_array([]),
      },
    ],
    new_kernel_rows: [
      {
        scale_m: 1,
        tx_attempts: 1,
        committed_tx: 1,
        rolled_back_tx: 0,
        sql_count: 2,
        max_bound_params_per_stmt: 2,
        total_bound_params: 4,
        normalized_templates: ReadOnlyArray::from_array([]),
      },
      {
        scale_m: 20,
        tx_attempts: 1,
        committed_tx: 1,
        rolled_back_tx: 0,
        sql_count: 2,
        max_bound_params_per_stmt: 2,
        total_bound_params: 4,
        normalized_templates: ReadOnlyArray::from_array([]),
      },
      {
        scale_m: 1000,
        tx_attempts: 1,
        committed_tx: 1,
        rolled_back_tx: 0,
        sql_count: 2,
        max_bound_params_per_stmt: 2,
        total_bound_params: 4,
        normalized_templates: ReadOnlyArray::from_array([]),
      },
    ],
  }
}

///|
async test "m05_s52_v2_vs_target_owned_sql_three_vertical_slices_pg18_report" {
  let scales : Array[Int32] = [1, 20, 1000]
  let backend = comparison_backend_name()

  let bk_cmp = run_booking_vertical_comparison(scales)
  assert_slice_comparison_contracts(bk_cmp)

  let pay_cmp = run_payment_vertical_comparison(scales)
  assert_slice_comparison_contracts(pay_cmp)

  let deact_cmp = run_deactivation_vertical_comparison(scales)
  assert_slice_comparison_contracts(deact_cmp)

  let slices = [bk_cmp, pay_cmp, deact_cmp]
  let (r04_section, r04_mods, r04_ents, r04_rules) = render_r04_false_rejection_section_for_slices([
      (
        "Booking",
        "src/v2_comparison_test/booking_comparison_test.mbt",
        [build_nk_booking_module()],
      ),
      (
        "Payment",
        "src/v2_comparison_test/payment_comparison_test.mbt",
        [build_nk_payment_module()],
      ),
      (
        "Deactivation",
        "src/v2_comparison_test/deactivation_comparison_test.mbt",
        [build_nk_deactivation_module()],
      ),
    ],
  )
  assert_eq(r04_mods, 3)
  assert_eq(r04_ents, 15)
  assert_eq(r04_rules, 21)

  let batch_fingerprint = compute_comparison_batch_fingerprint()
  let report_text = emit_merged_comparison_report_in_dir(
    dir=COMPARISON_REPORT_DIR,
    backend~,
    pg_version=bk_cmp.pg_version,
    slices~,
    batch_fingerprint~,
    r04_section~,
  )

  // Verify the freshly generated report on disk is non-empty and contains live measured sections
  let disk_opt = comparison_read_text_opt(
    COMPARISON_REPORT_DIR + "/" + COMPARISON_REPORT_FILENAME,
  )
  guard disk_opt is Some(disk_text) else {
    fail("v2-vs-target-owned-sql-report.md was not written to disk")
  }
  assert_true(disk_text.length() > 500)
  assert_true(report_text.contains("Backend: `\{backend}`"))
  assert_true(disk_text.contains("Backend: `\{backend}`"))
  assert_true(disk_text.contains("Batch Fingerprint**: `\{batch_fingerprint}`"))
  assert_true(disk_text.contains("booking_close_slot_cancel_held"))
  assert_true(disk_text.contains("payment_confirm_paid_7state_cascade"))
  assert_true(
    disk_text.contains("deactivation_user_bidirectional_deals_and_diamond"),
  )
  assert_true(disk_text.contains("0 / \{r04_rules}"))
}

///|
async test "hardening e01: R-04 stats are dynamically compiled from the 3 vertical-slice SchemaModules" {
  let (r04_full, mods, ents, rules) = render_r04_false_rejection_section_for_slices([
      (
        "Booking",
        "src/v2_comparison_test/booking_comparison_test.mbt",
        [build_nk_booking_module()],
      ),
      (
        "Payment",
        "src/v2_comparison_test/payment_comparison_test.mbt",
        [build_nk_payment_module()],
      ),
      (
        "Deactivation",
        "src/v2_comparison_test/deactivation_comparison_test.mbt",
        [build_nk_deactivation_module()],
      ),
    ],
  )
  assert_eq(mods, 3)
  assert_eq(ents, 15)
  assert_eq(rules, 21)
  assert_true(r04_full.contains("`3` / `15`"))
  assert_true(r04_full.contains("0 / 21"))
  assert_false(r04_full.contains("0 / 58"))

  // Dynamic check: passing only Booking+Payment must reflect their exact compiled counts
  // (2 modules, 10 entities, 13 compiled rules), proving zero static hardcoding.
  let (r04_sub, sub_mods, sub_ents, sub_rules) = render_r04_false_rejection_section_for_slices([
      (
        "Booking",
        "src/v2_comparison_test/booking_comparison_test.mbt",
        [build_nk_booking_module()],
      ),
      (
        "Payment",
        "src/v2_comparison_test/payment_comparison_test.mbt",
        [build_nk_payment_module()],
      ),
    ],
  )
  assert_eq(sub_mods, 2)
  assert_eq(sub_ents, 10)
  assert_eq(sub_rules, 13)
  assert_true(r04_sub.contains("`2` / `10`"))
  assert_true(r04_sub.contains("0 / 13"))
}

///|
async test "hardening e01: cross-process lock, stale lock recovery, batch fingerprint isolation, and dual-backend merge cleanup" {
  let backend = comparison_backend_name()
  let tmp_dir = "_build/v2_cmp_e01_isolated_" +
    backend +
    "_" +
    @driver.current_time_ms().to_string()
  comparison_remove_dir_recursive(tmp_dir)
  let run_test = async fn() {
    let slice = [
      make_synthetic_comparison_slice("ProbeSlice", "probe_fixture_e01"),
    ]
    let r04_section = render_r04_false_rejection_section()

    // 1. Deterministic batch fingerprint check (HEAD + src/v2_comparison_test/*.mbt)
    let fp1 = compute_comparison_batch_fingerprint()
    let fp2 = compute_comparison_batch_fingerprint()
    assert_eq(fp1, fp2)
    assert_true(fp1.contains("-"))
    assert_true(fp1.length() >= 38)

    // 2. Unfingerprinted stale peer fragment must be rejected & deleted.
    let stale_unfp_marker = "STALE_UNFINGERPRINTED_FRAGMENT_E01"
    let js_part_path = tmp_dir + "/.v2-comparison-js.part.md"
    let native_part_path = tmp_dir + "/.v2-comparison-native.part.md"
    comparison_write_text_atomic(
      tmp_dir,
      js_part_path,
      js_part_path + ".seed.tmp",
      "## Live Benchmark Results — Backend: `js`\n\n" +
      stale_unfp_marker +
      "\n",
    )
    let rep_a = emit_merged_comparison_report_in_dir(
      dir=tmp_dir,
      backend="native",
      pg_version="PostgreSQL 18.7",
      slices=slice,
      batch_fingerprint="batch-fp-alpha",
      r04_section~,
    )
    assert_false(rep_a.contains(stale_unfp_marker))
    assert_true(rep_a.contains("Backend: `native`"))
    assert_false(rep_a.contains("Backend: `js`"))
    assert_false(comparison_exists(js_part_path))
    assert_true(comparison_exists(native_part_path))

    // 3. Mismatched-fingerprint stale peer fragment must be rejected & deleted.
    let stale_fp_marker = "STALE_OLD_COMMIT_FRAGMENT_E01"
    comparison_write_text_atomic(
      tmp_dir,
      native_part_path,
      native_part_path + ".seed.tmp",
      format_fingerprinted_part(
        "batch-fp-old-commit",
        "## Live Benchmark Results — Backend: `native`\n\n" +
        stale_fp_marker +
        "\n",
      ),
    )
    let rep_b = emit_merged_comparison_report_in_dir(
      dir=tmp_dir,
      backend="js",
      pg_version="PostgreSQL 18.7",
      slices=slice,
      batch_fingerprint="batch-fp-beta",
      r04_section~,
    )
    assert_false(rep_b.contains(stale_fp_marker))
    assert_true(rep_b.contains("Backend: `js`"))
    assert_false(rep_b.contains("Backend: `native`"))
    assert_false(comparison_exists(native_part_path))
    assert_true(comparison_exists(js_part_path))

    // 4. Matching-fingerprint peer merges both backends & cleans up BOTH `.part.md` files.
    let rep_merged = emit_merged_comparison_report_in_dir(
      dir=tmp_dir,
      backend="native",
      pg_version="PostgreSQL 18.7",
      slices=slice,
      batch_fingerprint="batch-fp-beta",
      r04_section~,
    )
    assert_true(rep_merged.contains("Backends Included**: `native`, `js`"))
    assert_true(rep_merged.contains("Backend: `native`"))
    assert_true(rep_merged.contains("Backend: `js`"))
    assert_false(comparison_exists(native_part_path))
    assert_false(comparison_exists(js_part_path))
    assert_false(comparison_exists(tmp_dir + "/" + COMPARISON_LOCK_DIRNAME))

    // 5. Stale lock (> 60s old) must be safely reclaimed and cleaned up on exit.
    let lock_dir = tmp_dir + "/" + COMPARISON_LOCK_DIRNAME
    assert_true(comparison_try_mkdir_exclusive(tmp_dir, lock_dir))
    let expired_ts = @driver.current_time_ms() - 120_000L
    comparison_write_text_atomic(
      lock_dir,
      lock_dir + "/owner.txt",
      lock_dir + "/owner.seed.tmp",
      expired_ts.to_string() + "\ncrashed_worker\n",
    )
    let rep_reclaimed = emit_merged_comparison_report_in_dir(
      dir=tmp_dir,
      backend="native",
      pg_version="PostgreSQL 18.7",
      slices=slice,
      batch_fingerprint="batch-fp-reclaim",
      r04_section~,
      stale_lock_ms=60_000L,
      lock_timeout_ms=5_000L,
    )
    assert_true(rep_reclaimed.contains("Backend: `native`"))
    assert_false(comparison_exists(lock_dir))
    comparison_remove_file_if_exists(native_part_path)

    // 6. Concurrent dual-backend contention through `.v2-comparison.lock` across 5 rounds:
    //    every round must converge to a complete 2-backend report with zero residual `.part.md`.
    for round = 0; round < 5; round = round + 1 {
      let fp_round = "batch-fp-concurrent-" + round.to_string()
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let _ = emit_merged_comparison_report_in_dir(
            dir=tmp_dir,
            backend="native",
            pg_version="PostgreSQL 18.7",
            slices=slice,
            batch_fingerprint=fp_round,
            r04_section~,
          )
        })
        group.spawn_bg(async fn() {
          let _ = emit_merged_comparison_report_in_dir(
            dir=tmp_dir,
            backend="js",
            pg_version="PostgreSQL 18.7",
            slices=slice,
            batch_fingerprint=fp_round,
            r04_section~,
          )
        })
      })
      let final_disk = comparison_read_text_opt(
        tmp_dir + "/" + COMPARISON_REPORT_FILENAME,
      )
      guard final_disk is Some(text) else {
        fail("missing merged report after concurrent round \{round}")
      }
      assert_true(
        text.contains("Backends Included**: `native`, `js`"),
        msg="round \{round}: merged report must include both backends",
      )
      assert_true(text.contains("Backend: `native`"))
      assert_true(text.contains("Backend: `js`"))
      assert_false(comparison_exists(native_part_path))
      assert_false(comparison_exists(js_part_path))
      assert_false(comparison_exists(lock_dir))
    }
  }
  defer comparison_remove_dir_recursive(tmp_dir)
  run_test()
}

///|
async test "phase3 r2-d01: stale lock takeover by successor is not deleted when slow previous holder exits" {
  let backend = comparison_backend_name()
  let tmp_dir = "_build/v2_cmp_r2_d01_" +
    backend +
    "_" +
    @driver.current_time_ms().to_string()
  let lock_dir = tmp_dir + "/" + COMPARISON_LOCK_DIRNAME
  comparison_remove_dir_recursive(tmp_dir)
  defer comparison_remove_dir_recursive(tmp_dir)

  let a_entered : Ref[Bool] = Ref(false)
  let a_exited : Ref[Bool] = Ref(false)
  let b_entered : Ref[Bool] = Ref(false)

  @async.with_task_group(fn(group) {
    // Slow holder A acquires lock_dir, stalls past stale_lock_ms (40ms), and exits
    // while successor holder B is actively inside its critical section.
    group.spawn_bg(async fn() {
      with_comparison_lock(
        tmp_dir,
        backend,
        stale_lock_ms=40L,
        timeout_ms=5_000L,
        async fn() {
          a_entered.val = true
          // Hold long enough for B to reclaim the stale lock and enter its body.
          let mut waited = 0
          while !b_entered.val && waited < 3_000 {
            @async.sleep(10)
            waited = waited + 10
          }
          assert_true(
            b_entered.val,
            msg="successor holder B should reclaim stale lock while A is stalled",
          )
        },
      )
      a_exited.val = true
    })

    // Successor holder B waits for A's lock to become stale, reclaims it, and then
    // verifies that A's delayed exit does not remove B's active lock directory.
    group.spawn_bg(async fn() {
      let mut waited_a = 0
      while !a_entered.val && waited_a < 2_000 {
        @async.sleep(10)
        waited_a = waited_a + 10
      }
      assert_true(a_entered.val, msg="holder A should acquire initial lock")
      @async.sleep(70)
      with_comparison_lock(
        tmp_dir,
        backend,
        stale_lock_ms=40L,
        timeout_ms=5_000L,
        async fn() {
          let b_owner_before = comparison_read_text_opt(lock_dir + "/owner.txt")
          assert_true(
            b_owner_before is Some(_),
            msg="successor holder B must have written owner.txt",
          )
          b_entered.val = true
          let mut waited_exit = 0
          while !a_exited.val && waited_exit < 2_000 {
            @async.sleep(10)
            waited_exit = waited_exit + 10
          }
          assert_true(a_exited.val, msg="slow holder A should finish and exit")
          @async.sleep(20)
          assert_true(
            comparison_exists(lock_dir),
            msg="slow holder A exit must NOT delete successor holder B's active lock directory",
          )
          assert_eq(
            comparison_read_text_opt(lock_dir + "/owner.txt"),
            b_owner_before,
            msg="successor holder B's owner.txt must remain intact after slow holder A exits",
          )
          assert_false(
            comparison_try_mkdir_exclusive(tmp_dir, lock_dir),
            msg="third contender must not be able to acquire lock while successor B still holds it",
          )
        },
      )
    })
  })

  assert_true(a_entered.val)
  assert_true(a_exited.val)
  assert_true(b_entered.val)
  assert_false(
    comparison_exists(lock_dir),
    msg="successor holder B must clean up its own lock directory on exit",
  )

  // Also verify error unwinding inside with_comparison_lock removes our owned lock.
  let mut caught_err = false
  try {
    let _ : Unit = with_comparison_lock(
      tmp_dir,
      backend,
      stale_lock_ms=60_000L,
      timeout_ms=5_000L,
      async fn() {
        @async.sleep(0)
        fail("intentional body failure")
      },
    )
  } catch {
    _ => caught_err = true
  }
  assert_true(caught_err)
  assert_false(
    comparison_exists(lock_dir),
    msg="owned lock directory must be removed when body raises an error",
  )
}

///|
test "phase3 r2-d03: parse_fingerprinted_part handles supplementary-plane Unicode without UTF-16 offset truncation" {
  // 1. Fingerprint containing supplementary-plane Unicode (emoji U+1F680 & CJK Ext B U+20000)
  let fp_sup = "fp-🚀-𠀀-abc123"
  let body_sup = "## Live Benchmark Results\nline1 🚀\nline2 𠀀\n"
  let formatted = format_fingerprinted_part(fp_sup, body_sup)
  assert_eq(parse_fingerprinted_part(formatted), Some((fp_sup, body_sup)))

  // 2. Multiple supplementary-plane characters plus trailing spaces before newline
  let raw_ws = COMPARISON_FINGERPRINT_PREFIX +
    "🚀🧪𠀀" +
    COMPARISON_FINGERPRINT_SUFFIX +
    "  \nbody-start\nsecond-line"
  assert_eq(
    parse_fingerprinted_part(raw_ws),
    Some(("🚀🧪𠀀", "body-start\nsecond-line")),
  )

  // 3. CRLF line ending with supplementary-plane Unicode in fingerprint
  let raw_crlf = COMPARISON_FINGERPRINT_PREFIX +
    "𠀀-crlf" +
    COMPARISON_FINGERPRINT_SUFFIX +
    "\r\nhello-crlf\n"
  assert_eq(
    parse_fingerprinted_part(raw_crlf),
    Some(("𠀀-crlf", "hello-crlf\n")),
  )

  // 4. ASCII fingerprint with supplementary-plane Unicode at the start of body
  let fp_ascii = "ascii-fp-1234"
  let body_emoji = "🚀𠀀-start\nnext-line"
  assert_eq(
    parse_fingerprinted_part(format_fingerprinted_part(fp_ascii, body_emoji)),
    Some((fp_ascii, body_emoji)),
  )
}
