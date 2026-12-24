///|
#derive(Eq)
priv enum MatchTv {
  T
  F
  U
}

///|
fn tv_not(v : MatchTv, corrupt_not_u : Bool) -> MatchTv {
  match v {
    MatchTv::T => MatchTv::F
    MatchTv::F => MatchTv::T
    MatchTv::U => if corrupt_not_u { MatchTv::T } else { MatchTv::U }
  }
}

///|
fn tv_and(a : MatchTv, b : MatchTv) -> MatchTv {
  match (a, b) {
    (MatchTv::F, _) | (_, MatchTv::F) => MatchTv::F
    (MatchTv::U, _) | (_, MatchTv::U) => MatchTv::U
    (MatchTv::T, MatchTv::T) => MatchTv::T
  }
}

///|
fn tv_or(a : MatchTv, b : MatchTv) -> MatchTv {
  match (a, b) {
    (MatchTv::T, _) | (_, MatchTv::T) => MatchTv::T
    (MatchTv::U, _) | (_, MatchTv::U) => MatchTv::U
    (MatchTv::F, MatchTv::F) => MatchTv::F
  }
}

///|
fn tv_of_bool(b : Bool) -> MatchTv {
  if b {
    MatchTv::T
  } else {
    MatchTv::F
  }
}

///|
/// Independent case-sensitive SQL `LIKE ... ESCAPE '\'` evaluator over Unicode chars.
fn eval_sql_like(text : String, pattern : String) -> Bool {
  let tchars : Array[Char] = []
  for ch in text {
    tchars.push(ch)
  }
  // Tokenize pattern: (kind, ch) where kind: 0 = literal, 1 = '_', 2 = '%'
  let pkind : Array[Int32] = []
  let pchar : Array[Char] = []
  let raw : Array[Char] = []
  for ch in pattern {
    raw.push(ch)
  }
  let mut i = 0
  while i < raw.length() {
    let ch = raw[i]
    if ch == '\\' && i + 1 < raw.length() {
      pkind.push(0)
      pchar.push(raw[i + 1])
      i = i + 2
    } else if ch == '%' {
      pkind.push(2)
      pchar.push('%')
      i = i + 1
    } else if ch == '_' {
      pkind.push(1)
      pchar.push('_')
      i = i + 1
    } else {
      pkind.push(0)
      pchar.push(ch)
      i = i + 1
    }
  }
  let n = tchars.length()
  let m = pkind.length()
  let mut dp : Array[Bool] = Array::make(n + 1, false)
  dp[0] = true
  for pi = 0; pi < m; pi = pi + 1 {
    let next_dp : Array[Bool] = Array::make(n + 1, false)
    let k = pkind[pi]
    if k == 2 {
      // '%' matches 0 or more chars
      let mut seen = false
      for ti = 0; ti <= n; ti = ti + 1 {
        if dp[ti] {
          seen = true
        }
        next_dp[ti] = seen
      }
    } else if k == 1 {
      // '_' matches any single char
      for ti = 0; ti < n; ti = ti + 1 {
        if dp[ti] {
          next_dp[ti + 1] = true
        }
      }
    } else {
      let lit = pchar[pi]
      for ti = 0; ti < n; ti = ti + 1 {
        if dp[ti] && tchars[ti] == lit {
          next_dp[ti + 1] = true
        }
      }
    }
    dp = next_dp
  }
  dp[n]
}

///|
#derive(Eq)
priv enum MatchOracleFault {
  NoFault
  CorruptNotUnknownToTrue
  CorruptInNullMatchesNull
  CorruptInvertRelationExist
  CorruptDecimalLexicographic
  CorruptHierarchyIgnoreMaxDepth
  CorruptHierarchyIgnoreCycle
  CorruptPaginationTotalCount
  CorruptPaginationPushdownSpy
}

///|
fn describe_match_exp(exp : @storage.MatchExp) -> String {
  match exp {
    @storage.MatchExp::All => "ALL"
    @storage.MatchExp::Eq(f, v) => f + " = " + fuzz_sql_value_str(v)
    @storage.MatchExp::Ne(f, v) => f + " != " + fuzz_sql_value_str(v)
    @storage.MatchExp::Gt(f, v) => f + " > " + fuzz_sql_value_str(v)
    @storage.MatchExp::Gte(f, v) => f + " >= " + fuzz_sql_value_str(v)
    @storage.MatchExp::Lt(f, v) => f + " < " + fuzz_sql_value_str(v)
    @storage.MatchExp::Lte(f, v) => f + " <= " + fuzz_sql_value_str(v)
    @storage.MatchExp::IsNull(f) => f + " IS NULL"
    @storage.MatchExp::IsNotNull(f) => f + " IS NOT NULL"
    @storage.MatchExp::In(f, vs) =>
      f + " IN (" + vs.map(fuzz_sql_value_str).join(", ") + ")"
    @storage.MatchExp::NotIn(f, vs) =>
      f + " NOT IN (" + vs.map(fuzz_sql_value_str).join(", ") + ")"
    @storage.MatchExp::Like(f, p) => f + " LIKE \"" + p + "\""
    @storage.MatchExp::NotLike(f, p) => f + " NOT LIKE \"" + p + "\""
    @storage.MatchExp::Contains(f, s) => f + " CONTAINS \"" + s + "\""
    @storage.MatchExp::StartsWith(f, s) => f + " STARTS_WITH \"" + s + "\""
    @storage.MatchExp::EndsWith(f, s) => f + " ENDS_WITH \"" + s + "\""
    @storage.MatchExp::Between(f, lo, hi) =>
      f +
      " BETWEEN " +
      fuzz_sql_value_str(lo) +
      " AND " +
      fuzz_sql_value_str(hi)
    @storage.MatchExp::FieldRef(l, op, r) => {
      let op_s = match op {
        @storage.FieldRefOp::Eq => "="
        @storage.FieldRefOp::Ne => "!="
        @storage.FieldRefOp::Gt => ">"
        @storage.FieldRefOp::Gte => ">="
        @storage.FieldRefOp::Lt => "<"
        @storage.FieldRefOp::Lte => "<="
      }
      l + " " + op_s + " ref(" + r + ")"
    }
    @storage.MatchExp::RelationMatch(p, inner) =>
      p + " EXIST (" + describe_match_exp(inner) + ")"
    @storage.MatchExp::RelationLinkMatch(p, l, t) =>
      p +
      " LINK_EXIST (" +
      describe_match_exp(l) +
      " | " +
      describe_match_exp(t) +
      ")"
    @storage.MatchExp::HierarchyMatch(
      parent_key~,
      root_id~,
      direction~,
      include_self~,
      max_depth~,
    ) => {
      let dir_s = match direction {
        @core.HierarchyDirection::Descendants => "DESCENDANTS"
        @core.HierarchyDirection::Ancestors => "ANCESTORS"
      }
      "HIERARCHY(" +
      parent_key +
      ", " +
      fuzz_sql_value_str(root_id) +
      ", " +
      dir_s +
      ", self=" +
      include_self.to_string() +
      ", max_depth=" +
      max_depth.to_string() +
      ")"
    }
    @storage.MatchExp::Exists(target_entity~, join_pairs~, filter~) =>
      "EXISTS(" +
      target_entity +
      ", [" +
      join_pairs
      .map(fn(p) { p.host_property + "=" + p.source_property })
      .join(", ") +
      "], " +
      describe_match_exp(filter) +
      ")"
    @storage.MatchExp::NotExists(target_entity~, join_pairs~, filter~) =>
      "NOT_EXISTS(" +
      target_entity +
      ", [" +
      join_pairs
      .map(fn(p) { p.host_property + "=" + p.source_property })
      .join(", ") +
      "], " +
      describe_match_exp(filter) +
      ")"
    @storage.MatchExp::CustomOp(f, op, v) =>
      f + " " + op + " " + fuzz_sql_value_str(v)
    @storage.MatchExp::And(l, r) =>
      "(" + describe_match_exp(l) + " AND " + describe_match_exp(r) + ")"
    @storage.MatchExp::Or(l, r) =>
      "(" + describe_match_exp(l) + " OR " + describe_match_exp(r) + ")"
    @storage.MatchExp::Not(inner) => "NOT(" + describe_match_exp(inner) + ")"
  }
}

///|
priv struct MsDeptRow {
  id : String
  region : String?
  budget : Int64?
  code : String?
  limit_amt : @core.DecimalValue?
}

///|
priv struct MsMemberRow {
  id : String
  role : String
  level : Int64?
}

///|
priv struct MsTeamRow {
  id : String
  kind : String
  size : Int64?
  owner_id : String?
  member_ids : Array[String]
}

///|
priv struct MsCollabEdge {
  user_id : String
  member_id : String
  weight : Int64?
  badge : String?
}

///|
priv struct MsFriendEdge {
  a_id : String
  b_id : String
  since : Int64?
}

///|
priv struct MsUserRow {
  id : String
  name : String
  rank : Int64?
  tag : String?
  balance : @core.DecimalValue?
  mut parent_id : String?
  dept_id : String?
}

///|
priv struct MsWorld {
  dept_by_id : Map[String, MsDeptRow]
  member_by_id : Map[String, MsMemberRow]
  teams : Array[MsTeamRow]
  team_by_id : Map[String, MsTeamRow]
  team_by_member_id : Map[String, String]
  users : Array[MsUserRow]
  user_by_id : Map[String, MsUserRow]
  collabs : Array[MsCollabEdge]
  friends : Array[MsFriendEdge]
}

///|
priv enum MsNodeRef {
  User(String)
  Dept(String)
  Team(String)
  Member(String)
  CollabLink(Int32)
  FriendLink(Int32)
}

///|
fn MsWorld::read_direct_field(
  self : MsWorld,
  node : MsNodeRef,
  field : String,
) -> @driver.SqlValue {
  match node {
    MsNodeRef::User(uid) =>
      match self.user_by_id.get(uid) {
        None => @driver.SqlValue::Null
        Some(u) =>
          if field == "id" {
            @driver.SqlValue::Text(u.id)
          } else if field == "name" {
            @driver.SqlValue::Text(u.name)
          } else if field == "rank" {
            match u.rank {
              Some(v) => @driver.SqlValue::Int(v)
              None => @driver.SqlValue::Null
            }
          } else if field == "tag" {
            match u.tag {
              Some(v) => @driver.SqlValue::Text(v)
              None => @driver.SqlValue::Null
            }
          } else if field == "balance" {
            match u.balance {
              Some(v) => @driver.SqlValue::Decimal(v)
              None => @driver.SqlValue::Null
            }
          } else if field == "parent_id" {
            match u.parent_id {
              Some(v) => @driver.SqlValue::Text(v)
              None => @driver.SqlValue::Null
            }
          } else {
            @driver.SqlValue::Null
          }
      }
    MsNodeRef::Dept(did) =>
      match self.dept_by_id.get(did) {
        None => @driver.SqlValue::Null
        Some(d) =>
          if field == "id" {
            @driver.SqlValue::Text(d.id)
          } else if field == "region" {
            match d.region {
              Some(v) => @driver.SqlValue::Text(v)
              None => @driver.SqlValue::Null
            }
          } else if field == "budget" {
            match d.budget {
              Some(v) => @driver.SqlValue::Int(v)
              None => @driver.SqlValue::Null
            }
          } else if field == "code" {
            match d.code {
              Some(v) => @driver.SqlValue::Text(v)
              None => @driver.SqlValue::Null
            }
          } else if field == "limit_amt" {
            match d.limit_amt {
              Some(v) => @driver.SqlValue::Decimal(v)
              None => @driver.SqlValue::Null
            }
          } else {
            @driver.SqlValue::Null
          }
      }
    MsNodeRef::Team(tid) =>
      match self.team_by_id.get(tid) {
        None => @driver.SqlValue::Null
        Some(t) =>
          if field == "id" {
            @driver.SqlValue::Text(t.id)
          } else if field == "kind" {
            @driver.SqlValue::Text(t.kind)
          } else if field == "size" {
            match t.size {
              Some(v) => @driver.SqlValue::Int(v)
              None => @driver.SqlValue::Null
            }
          } else {
            @driver.SqlValue::Null
          }
      }
    MsNodeRef::Member(mid) =>
      match self.member_by_id.get(mid) {
        None => @driver.SqlValue::Null
        Some(m) =>
          if field == "id" {
            @driver.SqlValue::Text(m.id)
          } else if field == "role" {
            @driver.SqlValue::Text(m.role)
          } else if field == "level" {
            match m.level {
              Some(v) => @driver.SqlValue::Int(v)
              None => @driver.SqlValue::Null
            }
          } else {
            @driver.SqlValue::Null
          }
      }
    MsNodeRef::CollabLink(idx) => {
      let e = self.collabs[idx]
      if field == "weight" {
        match e.weight {
          Some(v) => @driver.SqlValue::Int(v)
          None => @driver.SqlValue::Null
        }
      } else if field == "badge" {
        match e.badge {
          Some(v) => @driver.SqlValue::Text(v)
          None => @driver.SqlValue::Null
        }
      } else {
        @driver.SqlValue::Null
      }
    }
    MsNodeRef::FriendLink(idx) => {
      let e = self.friends[idx]
      if field == "since" {
        match e.since {
          Some(v) => @driver.SqlValue::Int(v)
          None => @driver.SqlValue::Null
        }
      } else {
        @driver.SqlValue::Null
      }
    }
  }
}

///|
fn MsWorld::step_relation(
  self : MsWorld,
  node : MsNodeRef,
  seg : String,
) -> Array[(MsNodeRef?, MsNodeRef)] {
  let out : Array[(MsNodeRef?, MsNodeRef)] = []
  match (node, seg) {
    (MsNodeRef::User(uid), "dept") =>
      match self.user_by_id.get(uid) {
        Some(u) =>
          match u.dept_id {
            Some(did) => out.push((None, MsNodeRef::Dept(did)))
            None => ()
          }
        None => ()
      }
    (MsNodeRef::User(uid), "teams") =>
      for t in self.teams {
        match t.owner_id {
          Some(oid) if oid == uid => out.push((None, MsNodeRef::Team(t.id)))
          _ => ()
        }
      }
    (MsNodeRef::User(uid), "collabs") =>
      for i = 0; i < self.collabs.length(); i = i + 1 {
        let e = self.collabs[i]
        if e.user_id == uid {
          out.push(
            (Some(MsNodeRef::CollabLink(i)), MsNodeRef::Member(e.member_id)),
          )
        }
      }
    (MsNodeRef::User(uid), "friends") =>
      for i = 0; i < self.friends.length(); i = i + 1 {
        let e = self.friends[i]
        if e.a_id == uid {
          out.push((Some(MsNodeRef::FriendLink(i)), MsNodeRef::User(e.b_id)))
        } else if e.b_id == uid {
          out.push((Some(MsNodeRef::FriendLink(i)), MsNodeRef::User(e.a_id)))
        }
      }
    (MsNodeRef::Dept(did), "staff") =>
      for u in self.users {
        match u.dept_id {
          Some(udid) if udid == did => out.push((None, MsNodeRef::User(u.id)))
          _ => ()
        }
      }
    (MsNodeRef::Team(tid), "owner") =>
      match self.team_by_id.get(tid) {
        Some(t) =>
          match t.owner_id {
            Some(oid) => out.push((None, MsNodeRef::User(oid)))
            None => ()
          }
        None => ()
      }
    (MsNodeRef::Team(tid), "members") =>
      match self.team_by_id.get(tid) {
        Some(t) =>
          for mid in t.member_ids {
            out.push((None, MsNodeRef::Member(mid)))
          }
        None => ()
      }
    (MsNodeRef::Member(mid), "team") =>
      match self.team_by_member_id.get(mid) {
        Some(tid) => out.push((None, MsNodeRef::Team(tid)))
        None => ()
      }
    (MsNodeRef::Member(mid), "collabUsers") =>
      for i = 0; i < self.collabs.length(); i = i + 1 {
        let e = self.collabs[i]
        if e.member_id == mid {
          out.push((Some(MsNodeRef::CollabLink(i)), MsNodeRef::User(e.user_id)))
        }
      }
    _ => ()
  }
  out
}

///|
fn is_to_many_segment(seg : String) -> Bool {
  seg == "teams" ||
  seg == "members" ||
  seg == "collabs" ||
  seg == "friends" ||
  seg == "staff" ||
  seg == "collabUsers"
}

///|
fn split_dot_path(path : String) -> Array[String] {
  let parts : Array[String] = []
  for seg in path.split(".") {
    parts.push(seg.to_owned())
  }
  parts
}

///|
fn MsWorld::resolve_to_one_scalar(
  self : MsWorld,
  node : MsNodeRef,
  segs : Array[String],
) -> @driver.SqlValue {
  let mut cur : MsNodeRef? = Some(node)
  for i = 0; i < segs.length() - 1; i = i + 1 {
    match cur {
      None => return @driver.SqlValue::Null
      Some(n) => {
        let nexts = self.step_relation(n, segs[i])
        if nexts.length() == 0 {
          cur = None
        } else {
          cur = Some(nexts[0].1)
        }
      }
    }
  }
  match cur {
    None => @driver.SqlValue::Null
    Some(n) => self.read_direct_field(n, segs[segs.length() - 1])
  }
}

///|
fn cmp_sql_values(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
  fault : MatchOracleFault,
) -> Int32? {
  match (a, b) {
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) =>
      Some(if x < y { -1 } else if x > y { 1 } else { 0 })
    (@driver.SqlValue::Text(x), @driver.SqlValue::Text(y)) =>
      Some(if x < y { -1 } else if x > y { 1 } else { 0 })
    (@driver.SqlValue::Float(x), @driver.SqlValue::Float(y)) =>
      Some(if x < y { -1 } else if x > y { 1 } else { 0 })
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Decimal(y)) =>
      if fault == MatchOracleFault::CorruptDecimalLexicographic {
        Some(fuzz_cmp_decimal_lex(x, y))
      } else {
        Some(x.compare(y))
      }
    _ => None
  }
}

///|
fn eval_leaf_scalar_atom(
  lhs : @driver.SqlValue,
  exp : @storage.MatchExp,
  fault : MatchOracleFault,
) -> MatchTv {
  match exp {
    @storage.MatchExp::Eq(_, rhs) =>
      match rhs {
        @driver.SqlValue::Null => tv_of_bool(lhs.is_null())
        _ =>
          if lhs.is_null() {
            MatchTv::U
          } else {
            tv_of_bool(fuzz_sql_value_eq(lhs, rhs))
          }
      }
    @storage.MatchExp::Ne(_, rhs) =>
      match rhs {
        @driver.SqlValue::Null => tv_of_bool(!lhs.is_null())
        _ =>
          if lhs.is_null() {
            MatchTv::U
          } else {
            tv_of_bool(!fuzz_sql_value_eq(lhs, rhs))
          }
      }
    @storage.MatchExp::Gt(_, rhs) =>
      if lhs.is_null() || rhs.is_null() {
        MatchTv::U
      } else {
        match cmp_sql_values(lhs, rhs, fault) {
          Some(c) => tv_of_bool(c > 0)
          None => MatchTv::U
        }
      }
    @storage.MatchExp::Gte(_, rhs) =>
      if lhs.is_null() || rhs.is_null() {
        MatchTv::U
      } else {
        match cmp_sql_values(lhs, rhs, fault) {
          Some(c) => tv_of_bool(c >= 0)
          None => MatchTv::U
        }
      }
    @storage.MatchExp::Lt(_, rhs) =>
      if lhs.is_null() || rhs.is_null() {
        MatchTv::U
      } else {
        match cmp_sql_values(lhs, rhs, fault) {
          Some(c) => tv_of_bool(c < 0)
          None => MatchTv::U
        }
      }
    @storage.MatchExp::Lte(_, rhs) =>
      if lhs.is_null() || rhs.is_null() {
        MatchTv::U
      } else {
        match cmp_sql_values(lhs, rhs, fault) {
          Some(c) => tv_of_bool(c <= 0)
          None => MatchTv::U
        }
      }
    @storage.MatchExp::IsNull(_) => tv_of_bool(lhs.is_null())
    @storage.MatchExp::IsNotNull(_) => tv_of_bool(!lhs.is_null())
    @storage.MatchExp::In(_, values) => {
      if values.length() == 0 {
        return MatchTv::F
      }
      if fault == MatchOracleFault::CorruptInNullMatchesNull {
        if lhs.is_null() {
          for v in values {
            if v.is_null() {
              return MatchTv::T
            }
          }
          return MatchTv::U
        }
      }
      let mut acc = MatchTv::F
      for v in values {
        let eq_tv = if lhs.is_null() || v.is_null() {
          MatchTv::U
        } else {
          tv_of_bool(fuzz_sql_value_eq(lhs, v))
        }
        acc = tv_or(acc, eq_tv)
      }
      acc
    }
    @storage.MatchExp::NotIn(_, values) => {
      if values.length() == 0 {
        return MatchTv::T
      }
      let mut acc = MatchTv::F
      for v in values {
        let eq_tv = if lhs.is_null() || v.is_null() {
          MatchTv::U
        } else {
          tv_of_bool(fuzz_sql_value_eq(lhs, v))
        }
        acc = tv_or(acc, eq_tv)
      }
      tv_not(acc, false)
    }
    @storage.MatchExp::Like(_, pat) =>
      match lhs {
        @driver.SqlValue::Text(s) => tv_of_bool(eval_sql_like(s, pat))
        _ => MatchTv::U
      }
    @storage.MatchExp::NotLike(_, pat) =>
      match lhs {
        @driver.SqlValue::Text(s) => tv_of_bool(!eval_sql_like(s, pat))
        _ => MatchTv::U
      }
    @storage.MatchExp::Contains(_, needle) =>
      match lhs {
        @driver.SqlValue::Text(s) => tv_of_bool(s.contains(needle))
        _ => MatchTv::U
      }
    @storage.MatchExp::StartsWith(_, prefix) =>
      match lhs {
        @driver.SqlValue::Text(s) => tv_of_bool(s.has_prefix(prefix))
        _ => MatchTv::U
      }
    @storage.MatchExp::EndsWith(_, suffix) =>
      match lhs {
        @driver.SqlValue::Text(s) => tv_of_bool(s.has_suffix(suffix))
        _ => MatchTv::U
      }
    @storage.MatchExp::Between(_, lo, hi) =>
      if lhs.is_null() || lo.is_null() || hi.is_null() {
        MatchTv::U
      } else {
        match (cmp_sql_values(lhs, lo, fault), cmp_sql_values(lhs, hi, fault)) {
          (Some(c1), Some(c2)) => tv_of_bool(c1 >= 0 && c2 <= 0)
          _ => MatchTv::U
        }
      }
    _ => MatchTv::U
  }
}

///|
fn rebuild_leaf_with_field(
  exp : @storage.MatchExp,
  leaf_field : String,
) -> @storage.MatchExp {
  match exp {
    @storage.MatchExp::Eq(_, v) => @storage.MatchExp::Eq(leaf_field, v)
    @storage.MatchExp::Ne(_, v) => @storage.MatchExp::Ne(leaf_field, v)
    @storage.MatchExp::Gt(_, v) => @storage.MatchExp::Gt(leaf_field, v)
    @storage.MatchExp::Gte(_, v) => @storage.MatchExp::Gte(leaf_field, v)
    @storage.MatchExp::Lt(_, v) => @storage.MatchExp::Lt(leaf_field, v)
    @storage.MatchExp::Lte(_, v) => @storage.MatchExp::Lte(leaf_field, v)
    @storage.MatchExp::IsNull(_) => @storage.MatchExp::IsNull(leaf_field)
    @storage.MatchExp::IsNotNull(_) => @storage.MatchExp::IsNotNull(leaf_field)
    @storage.MatchExp::In(_, vs) => @storage.MatchExp::In(leaf_field, vs)
    @storage.MatchExp::NotIn(_, vs) => @storage.MatchExp::NotIn(leaf_field, vs)
    @storage.MatchExp::Like(_, p) => @storage.MatchExp::Like(leaf_field, p)
    @storage.MatchExp::NotLike(_, p) =>
      @storage.MatchExp::NotLike(leaf_field, p)
    @storage.MatchExp::Contains(_, s) =>
      @storage.MatchExp::Contains(leaf_field, s)
    @storage.MatchExp::StartsWith(_, s) =>
      @storage.MatchExp::StartsWith(leaf_field, s)
    @storage.MatchExp::EndsWith(_, s) =>
      @storage.MatchExp::EndsWith(leaf_field, s)
    @storage.MatchExp::Between(_, lo, hi) =>
      @storage.MatchExp::Between(leaf_field, lo, hi)
    _ => exp
  }
}

///|
fn extract_scalar_field_path(exp : @storage.MatchExp) -> String? {
  match exp {
    @storage.MatchExp::Eq(f, _)
    | @storage.MatchExp::Ne(f, _)
    | @storage.MatchExp::Gt(f, _)
    | @storage.MatchExp::Gte(f, _)
    | @storage.MatchExp::Lt(f, _)
    | @storage.MatchExp::Lte(f, _)
    | @storage.MatchExp::IsNull(f)
    | @storage.MatchExp::IsNotNull(f)
    | @storage.MatchExp::In(f, _)
    | @storage.MatchExp::NotIn(f, _)
    | @storage.MatchExp::Like(f, _)
    | @storage.MatchExp::NotLike(f, _)
    | @storage.MatchExp::Contains(f, _)
    | @storage.MatchExp::StartsWith(f, _)
    | @storage.MatchExp::EndsWith(f, _)
    | @storage.MatchExp::Between(f, _, _) => Some(f)
    _ => None
  }
}

///|
fn MsWorld::eval_match(
  self : MsWorld,
  node : MsNodeRef,
  exp : @storage.MatchExp,
  fault : MatchOracleFault,
) -> MatchTv {
  match exp {
    @storage.MatchExp::All => MatchTv::T
    @storage.MatchExp::Not(inner) =>
      tv_not(
        self.eval_match(node, inner, fault),
        fault == MatchOracleFault::CorruptNotUnknownToTrue,
      )
    @storage.MatchExp::And(l, r) =>
      tv_and(self.eval_match(node, l, fault), self.eval_match(node, r, fault))
    @storage.MatchExp::Or(l, r) =>
      tv_or(self.eval_match(node, l, fault), self.eval_match(node, r, fault))
    @storage.MatchExp::FieldRef(lpath, op, rpath) => {
      let lv = self.resolve_to_one_scalar(node, split_dot_path(lpath))
      let rv = self.resolve_to_one_scalar(node, split_dot_path(rpath))
      if lv.is_null() || rv.is_null() {
        MatchTv::U
      } else {
        match op {
          @storage.FieldRefOp::Eq => tv_of_bool(fuzz_sql_value_eq(lv, rv))
          @storage.FieldRefOp::Ne => tv_of_bool(!fuzz_sql_value_eq(lv, rv))
          @storage.FieldRefOp::Gt =>
            match cmp_sql_values(lv, rv, fault) {
              Some(c) => tv_of_bool(c > 0)
              None => MatchTv::U
            }
          @storage.FieldRefOp::Gte =>
            match cmp_sql_values(lv, rv, fault) {
              Some(c) => tv_of_bool(c >= 0)
              None => MatchTv::U
            }
          @storage.FieldRefOp::Lt =>
            match cmp_sql_values(lv, rv, fault) {
              Some(c) => tv_of_bool(c < 0)
              None => MatchTv::U
            }
          @storage.FieldRefOp::Lte =>
            match cmp_sql_values(lv, rv, fault) {
              Some(c) => tv_of_bool(c <= 0)
              None => MatchTv::U
            }
        }
      }
    }
    @storage.MatchExp::RelationMatch(rel_path, inner) => {
      let segs = split_dot_path(rel_path)
      let mut frontier : Array[MsNodeRef] = [node]
      for seg in segs {
        let next_f : Array[MsNodeRef] = []
        for cur in frontier {
          for pair in self.step_relation(cur, seg) {
            next_f.push(pair.1)
          }
        }
        frontier = next_f
      }
      let mut matched = false
      for target in frontier {
        if self.eval_match(target, inner, fault) == MatchTv::T {
          matched = true
          break
        }
      }
      if fault == MatchOracleFault::CorruptInvertRelationExist {
        tv_of_bool(!matched)
      } else {
        tv_of_bool(matched)
      }
    }
    @storage.MatchExp::RelationLinkMatch(rel_path, link_exp, target_exp) => {
      let segs = split_dot_path(rel_path)
      let mut frontier : Array[MsNodeRef] = [node]
      for i = 0; i < segs.length() - 1; i = i + 1 {
        let next_f : Array[MsNodeRef] = []
        for cur in frontier {
          for pair in self.step_relation(cur, segs[i]) {
            next_f.push(pair.1)
          }
        }
        frontier = next_f
      }
      let last_seg = segs[segs.length() - 1]
      let mut matched = false
      for cur in frontier {
        for pair in self.step_relation(cur, last_seg) {
          let link_ok = match pair.0 {
            Some(link_node) =>
              self.eval_match(link_node, link_exp, fault) == MatchTv::T
            None => link_exp == @storage.MatchExp::All
          }
          if link_ok && self.eval_match(pair.1, target_exp, fault) == MatchTv::T {
            matched = true
            break
          }
        }
        if matched {
          break
        }
      }
      if fault == MatchOracleFault::CorruptInvertRelationExist {
        tv_of_bool(!matched)
      } else {
        tv_of_bool(matched)
      }
    }
    @storage.MatchExp::HierarchyMatch(
      parent_key~,
      root_id~,
      direction~,
      include_self~,
      max_depth~,
    ) => {
      let uid = match node {
        MsNodeRef::User(id) => id
        _ => return MatchTv::F
      }
      if parent_key != "parent_id" {
        return MatchTv::F
      }
      let root_str = match root_id {
        @driver.SqlValue::Text(s) => s
        _ => return MatchTv::F
      }
      if !self.user_by_id.contains(root_str) {
        return MatchTv::F
      }
      let eff_max_depth = if fault ==
        MatchOracleFault::CorruptHierarchyIgnoreMaxDepth {
        99
      } else {
        max_depth
      }
      let matched_set : Map[String, Bool] = Map([])
      if include_self {
        matched_set.set(root_str, true)
      }
      // Path-aware BFS matching SQL WITH RECURSIVE cycle guard
      let queue : Array[(String, Int32, Array[String])] = [
        (
          root_str,
          0,
          if fault == MatchOracleFault::CorruptHierarchyIgnoreCycle {
            []
          } else {
            [root_str]
          },
        ),
      ]
      let mut qhead = 0
      while qhead < queue.length() {
        let (cur_id, depth, path) = queue[qhead]
        qhead = qhead + 1
        if depth >= eff_max_depth {
          continue
        }
        let next_ids : Array[String] = []
        match direction {
          @core.HierarchyDirection::Descendants =>
            for u in self.users {
              match u.parent_id {
                Some(pid) if pid == cur_id => next_ids.push(u.id)
                _ => ()
              }
            }
          @core.HierarchyDirection::Ancestors =>
            match self.user_by_id.get(cur_id) {
              Some(cur_u) =>
                match cur_u.parent_id {
                  Some(pid) if self.user_by_id.contains(pid) =>
                    next_ids.push(pid)
                  _ => ()
                }
              None => ()
            }
        }
        for nid in next_ids {
          if !path.contains(nid) {
            matched_set.set(nid, true)
            let next_path = path.copy()
            next_path.push(nid)
            queue.push((nid, depth + 1, next_path))
          }
        }
      }
      tv_of_bool(matched_set.contains(uid))
    }
    _ =>
      match extract_scalar_field_path(exp) {
        None => MatchTv::U
        Some(field_path) => {
          let segs = split_dot_path(field_path)
          let mut has_many = false
          for i = 0; i < segs.length() - 1; i = i + 1 {
            if is_to_many_segment(segs[i]) {
              has_many = true
              break
            }
          }
          if has_many {
            let rel_parts : Array[String] = []
            for i = 0; i < segs.length() - 1; i = i + 1 {
              rel_parts.push(segs[i])
            }
            let leaf = rebuild_leaf_with_field(exp, segs[segs.length() - 1])
            let rel_path_str = rel_parts.join(".")
            self.eval_match(
              node,
              @storage.MatchExp::RelationMatch(rel_path_str, leaf),
              fault,
            )
          } else {
            let lhs = self.resolve_to_one_scalar(node, segs)
            eval_leaf_scalar_atom(lhs, exp, fault)
          }
        }
      }
  }
}

///|
fn build_match_fuzz_schema() -> @core.Schema raise @core.SchemaError {
  let dept = @core.Entity::new("MsDept", properties=[
    @core.Property::string("region", nullable=true),
    @core.Property::int("budget", nullable=true),
    @core.Property::string("code", nullable=true),
    @core.Property::decimal("limit_amt", precision=18, scale=6, nullable=true),
  ])
  let user = @core.Entity::new("MsUser", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int("rank", nullable=true),
    @core.Property::string("tag", nullable=true),
    @core.Property::decimal("balance", precision=18, scale=6, nullable=true),
    @core.Property::string("parent_id", nullable=true),
  ])
  let team = @core.Entity::new("MsTeam", properties=[
    @core.Property::string("kind", nullable=false),
    @core.Property::int("size", nullable=true),
  ])
  let member_ent = @core.Entity::new("MsMember", properties=[
    @core.Property::string("role", nullable=false),
    @core.Property::int("level", nullable=true),
  ])
  let active_user = @core.Entity::filtered(
    "MsActiveUser",
    base_entity="MsUser",
    match_exp=@core.BoolExp::atom("rank", @core.MatchOp::gt(Json::number(0.0))),
  )
  let rich_user = @core.Entity::filtered(
    "MsRichUser",
    base_entity="MsUser",
    match_exp=@core.BoolExp::atom(
      "dept.budget",
      @core.MatchOp::gte(Json::number(2.0)),
    ),
  )
  let nested_active_user = @core.Entity::filtered(
    "MsNestedActiveUser",
    base_entity="MsActiveUser",
    match_exp=@core.BoolExp::atom("tag", @core.MatchOp::IsNotNull),
  )
  let r_user_dept = @core.Relation::new(
    name=Some("MsUserDept"),
    source="MsUser",
    source_property="dept",
    target="MsDept",
    target_property="staff",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let r_user_teams = @core.Relation::new(
    name=Some("MsUserTeams"),
    source="MsUser",
    source_property="teams",
    target="MsTeam",
    target_property="owner",
    cardinality=@core.Cardinality::OneToMany,
  )
  let r_team_members = @core.Relation::new(
    name=Some("MsTeamMembers"),
    source="MsTeam",
    source_property="members",
    target="MsMember",
    target_property="team",
    cardinality=@core.Cardinality::OneToMany,
  )
  let r_user_collabs = @core.Relation::new(
    name=Some("MsUserCollabs"),
    source="MsUser",
    source_property="collabs",
    target="MsMember",
    target_property="collabUsers",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int("weight", nullable=true),
      @core.Property::string("badge", nullable=true),
    ],
  )
  let r_user_friends = @core.Relation::new(
    name=Some("MsUserFriends"),
    source="MsUser",
    source_property="friends",
    target="MsUser",
    target_property="friends",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
    properties=[@core.Property::int("since", nullable=true)],
  )
  @core.Schema::new(
    entities=[
      dept, user, team, member_ent, active_user, rich_user, nested_active_user,
    ],
    relations=[
      r_user_dept, r_user_teams, r_team_members, r_user_collabs, r_user_friends,
    ],
  )
}

///|
async fn populate_match_fuzz_world(
  rng : FuzzRng,
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
) -> MsWorld {
  @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    populate_match_fuzz_world_in_tx(rng, storage, tx)
  })
}

///|
async fn populate_match_fuzz_world_in_tx(
  rng : FuzzRng,
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
) -> MsWorld {
  let regions = ["east", "west", "East_1", "north%2"]
  let codes = ["A_1", "a_1", "B%2", "C\\3", "zz"]
  let names = ["Alpha", "alpha_1", "beta%2", "g\\3"]
  let tags = ["VIP_1", "vip_1", "p%50", "x\\y", "plain"]
  let kinds = ["hot", "cold", "warm"]
  let roles = ["admin", "user", "guest"]
  let badges = ["gold", "Gold_1", "sil%ver"]

  let events : Array[@storage.RecordMutationEvent] = []
  let depts : Array[MsDeptRow] = []
  let dept_by_id : Map[String, MsDeptRow] = Map([])
  for _i = 0; _i < 3; _i = _i + 1 {
    let region : String? = if rng.chance(1, 4) {
      None
    } else {
      Some(rng.pick(regions))
    }
    let budget : Int64? = if rng.chance(1, 4) {
      None
    } else {
      Some(rng.next_int(5).to_int64())
    }
    let code : String? = if rng.chance(1, 4) {
      None
    } else {
      Some(rng.pick(codes))
    }
    let limit_amt : @core.DecimalValue? = if rng.chance(1, 4) {
      None
    } else {
      Some(fuzz_dec(rng.pick(fuzz_dec_pool())))
    }
    let data : Map[String, @driver.SqlValue] = Map([])
    data.set(
      "region",
      match region {
        Some(s) => @driver.SqlValue::Text(s)
        None => @driver.SqlValue::Null
      },
    )
    data.set(
      "budget",
      match budget {
        Some(v) => @driver.SqlValue::Int(v)
        None => @driver.SqlValue::Null
      },
    )
    data.set(
      "code",
      match code {
        Some(s) => @driver.SqlValue::Text(s)
        None => @driver.SqlValue::Null
      },
    )
    data.set(
      "limit_amt",
      match limit_amt {
        Some(d) => @driver.SqlValue::Decimal(d)
        None => @driver.SqlValue::Null
      },
    )
    let rec = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "MsDept",
      data,
      events,
    )
    let id = rec.id().unwrap()
    let row : MsDeptRow = { id, region, budget, code, limit_amt, }
    depts.push(row)
    dept_by_id.set(id, row)
  }

  let members : Array[MsMemberRow] = []
  let member_by_id : Map[String, MsMemberRow] = Map([])
  for _i = 0; _i < 7; _i = _i + 1 {
    let role = rng.pick(roles)
    let level : Int64? = if rng.chance(1, 4) {
      None
    } else {
      Some(rng.next_int(5).to_int64())
    }
    let data : Map[String, @driver.SqlValue] = Map([])
    data.set("role", @driver.SqlValue::Text(role))
    data.set(
      "level",
      match level {
        Some(v) => @driver.SqlValue::Int(v)
        None => @driver.SqlValue::Null
      },
    )
    let rec = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "MsMember",
      data,
      events,
    )
    let id = rec.id().unwrap()
    let row : MsMemberRow = { id, role, level, }
    members.push(row)
    member_by_id.set(id, row)
  }

  let avail_members : Array[String] = []
  for m in members {
    avail_members.push(m.id)
  }
  let teams : Array[MsTeamRow] = []
  let team_by_id : Map[String, MsTeamRow] = Map([])
  let team_by_member_id : Map[String, String] = Map([])
  for _i = 0; _i < 5; _i = _i + 1 {
    let kind = rng.pick(kinds)
    let size : Int64? = if rng.chance(1, 4) {
      None
    } else {
      Some(rng.next_int(5).to_int64())
    }
    let data : Map[String, @driver.SqlValue] = Map([])
    data.set("kind", @driver.SqlValue::Text(kind))
    data.set(
      "size",
      match size {
        Some(v) => @driver.SqlValue::Int(v)
        None => @driver.SqlValue::Null
      },
    )
    let rec = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "MsTeam",
      data,
      events,
    )
    let tid = rec.id().unwrap()
    let m_ids : Array[String] = []
    let m_cnt = rng.next_int(3)
    for _j = 0; _j < m_cnt && avail_members.length() > 0; _j = _j + 1 {
      let idx = rng.next_int(avail_members.length())
      let mid = avail_members.remove(idx)
      let _ = storage.create_relation_in_tx(
        @kernel.Cap::mint(),
        tx,
        "MsTeamMembers",
        tid,
        mid,
        events,
      )
      m_ids.push(mid)
      team_by_member_id.set(mid, tid)
    }
    let trow : MsTeamRow = {
      id: tid,
      kind,
      size,
      owner_id: None,
      member_ids: m_ids,
    }
    teams.push(trow)
    team_by_id.set(tid, trow)
  }

  let avail_team_indices : Array[Int32] = []
  for i = 0; i < teams.length(); i = i + 1 {
    avail_team_indices.push(i)
  }
  let users : Array[MsUserRow] = []
  let user_by_id : Map[String, MsUserRow] = Map([])
  let collabs : Array[MsCollabEdge] = []
  for _i = 0; _i < 8; _i = _i + 1 {
    let name = rng.pick(names)
    let rank : Int64? = if rng.chance(1, 4) {
      None
    } else {
      Some(rng.next_int(5).to_int64())
    }
    let tag : String? = if rng.chance(1, 3) {
      None
    } else {
      Some(rng.pick(tags))
    }
    let balance : @core.DecimalValue? = if rng.chance(1, 5) {
      None
    } else {
      Some(fuzz_dec(rng.pick(fuzz_dec_pool())))
    }
    let dept_id : String? = if rng.chance(1, 3) {
      None
    } else {
      Some(rng.pick(depts).id)
    }
    let data : Map[String, @driver.SqlValue] = Map([])
    data.set("name", @driver.SqlValue::Text(name))
    data.set(
      "rank",
      match rank {
        Some(v) => @driver.SqlValue::Int(v)
        None => @driver.SqlValue::Null
      },
    )
    data.set(
      "tag",
      match tag {
        Some(s) => @driver.SqlValue::Text(s)
        None => @driver.SqlValue::Null
      },
    )
    data.set(
      "balance",
      match balance {
        Some(d) => @driver.SqlValue::Decimal(d)
        None => @driver.SqlValue::Null
      },
    )
    let rec = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "MsUser",
      data,
      events,
    )
    let uid = rec.id().unwrap()
    match dept_id {
      Some(did) => {
        let _ = storage.create_relation_in_tx(
          @kernel.Cap::mint(),
          tx,
          "MsUserDept",
          uid,
          did,
          events,
        )
      }
      None => ()
    }
    let t_cnt = rng.next_int(3)
    for _j = 0; _j < t_cnt && avail_team_indices.length() > 0; _j = _j + 1 {
      let pick_pos = rng.next_int(avail_team_indices.length())
      let tidx = avail_team_indices.remove(pick_pos)
      let old_t = teams[tidx]
      let _ = storage.create_relation_in_tx(
        @kernel.Cap::mint(),
        tx,
        "MsUserTeams",
        uid,
        old_t.id,
        events,
      )
      let updated_t : MsTeamRow = {
        id: old_t.id,
        kind: old_t.kind,
        size: old_t.size,
        owner_id: Some(uid),
        member_ids: old_t.member_ids,
      }
      teams[tidx] = updated_t
      team_by_id.set(updated_t.id, updated_t)
    }
    let used_m : Map[String, Bool] = Map([])
    let c_cnt = rng.next_int(3)
    for _j = 0; _j < c_cnt; _j = _j + 1 {
      let mid = rng.pick(members).id
      if !used_m.contains(mid) {
        used_m.set(mid, true)
        let weight : Int64? = if rng.chance(1, 3) {
          None
        } else {
          Some(rng.next_int(5).to_int64())
        }
        let badge : String? = if rng.chance(1, 3) {
          None
        } else {
          Some(rng.pick(badges))
        }
        let props : Map[String, @driver.SqlValue] = Map([])
        props.set(
          "weight",
          match weight {
            Some(v) => @driver.SqlValue::Int(v)
            None => @driver.SqlValue::Null
          },
        )
        props.set(
          "badge",
          match badge {
            Some(s) => @driver.SqlValue::Text(s)
            None => @driver.SqlValue::Null
          },
        )
        let _ = storage.create_relation_in_tx(
          @kernel.Cap::mint(),
          tx,
          "MsUserCollabs",
          uid,
          mid,
          events,
          properties=props,
        )
        collabs.push({ user_id: uid, member_id: mid, weight, badge, })
      }
    }
    let urow : MsUserRow = {
      id: uid,
      name,
      rank,
      tag,
      balance,
      parent_id: None,
      dept_id,
    }
    users.push(urow)
    user_by_id.set(uid, urow)
  }

  // Wire MsUser hierarchy: depth-4+ chain/tree + explicit 2-node cycle on users[6] <-> users[7]
  // to exercise Descendants/Ancestors, max_depth truncation, and cycle protection every seed.
  if users.length() >= 8 {
    let assign_parent = async fn(child_idx : Int32, parent_idx : Int32) {
      let cid = users[child_idx].id
      let pid = users[parent_idx].id
      let _ = storage.update_in_tx(
        @kernel.Cap::mint(),
        tx,
        "MsUser",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
        Map([("parent_id", @driver.SqlValue::Text(pid))]),
        events,
      )
      users[child_idx].parent_id = Some(pid)
    }
    // Chain 0 -> 1 -> 2 -> 3 -> 4 (depth 4) + branch 1 -> 5
    assign_parent(1, 0)
    assign_parent(2, 1)
    assign_parent(3, 2)
    assign_parent(4, 3)
    assign_parent(5, if rng.chance(1, 2) { 1 } else { 2 })
    // Explicit 2-node cycle 6 <-> 7 for cycle-guard verification
    assign_parent(6, 7)
    assign_parent(7, 6)
  }

  let friends : Array[MsFriendEdge] = []
  let friend_pairs : Map[String, Bool] = Map([])
  for _i = 0; _i < 5; _i = _i + 1 {
    let a = rng.pick(users).id
    let b = rng.pick(users).id
    if a == b {
      continue
    }
    let k = if a < b { a + ":" + b } else { b + ":" + a }
    if friend_pairs.contains(k) {
      continue
    }
    friend_pairs.set(k, true)
    let since : Int64? = if rng.chance(1, 3) {
      None
    } else {
      Some((2020 + rng.next_int(5)).to_int64())
    }
    let props : Map[String, @driver.SqlValue] = Map([])
    props.set(
      "since",
      match since {
        Some(v) => @driver.SqlValue::Int(v)
        None => @driver.SqlValue::Null
      },
    )
    let _ = storage.create_relation_in_tx(
      @kernel.Cap::mint(),
      tx,
      "MsUserFriends",
      a,
      b,
      events,
      properties=props,
    )
    friends.push({ a_id: a, b_id: b, since, })
  }

  {
    dept_by_id,
    member_by_id,
    teams,
    team_by_id,
    team_by_member_id,
    users,
    user_by_id,
    collabs,
    friends,
  }
}

///|
priv struct MsFieldSpec {
  path : String
  is_int : Bool
  is_decimal : Bool
  nullable : Bool
  pool_str : Array[String]
}

///|
fn gen_decimal_atom(
  rng : FuzzRng,
  path : String,
  nullable : Bool,
) -> @storage.MatchExp {
  let pool = fuzz_dec_pool()
  let roll = rng.next_int(100)
  if nullable && roll < 14 {
    match rng.next_int(4) {
      0 => @storage.MatchExp::IsNull(path)
      1 => @storage.MatchExp::IsNotNull(path)
      2 => @storage.MatchExp::Eq(path, @driver.SqlValue::Null)
      _ => @storage.MatchExp::Ne(path, @driver.SqlValue::Null)
    }
  } else if roll < 36 {
    let shape = rng.next_int(4)
    let vals : Array[@driver.SqlValue] = []
    if shape == 0 {
      ()
    } else if shape == 1 {
      vals.push(@driver.SqlValue::Decimal(fuzz_dec(rng.pick(pool))))
      vals.push(@driver.SqlValue::Null)
    } else {
      let len = 1 + rng.next_int(3)
      for _i = 0; _i < len; _i = _i + 1 {
        vals.push(@driver.SqlValue::Decimal(fuzz_dec(rng.pick(pool))))
      }
    }
    if rng.chance(1, 2) {
      @storage.MatchExp::In(path, vals)
    } else {
      @storage.MatchExp::NotIn(path, vals)
    }
  } else if roll < 54 {
    let lo = @driver.SqlValue::Decimal(fuzz_dec(rng.pick(pool)))
    let hi = @driver.SqlValue::Decimal(fuzz_dec(rng.pick(pool)))
    @storage.MatchExp::Between(path, lo, hi)
  } else {
    let v = @driver.SqlValue::Decimal(fuzz_dec(rng.pick(pool)))
    match rng.next_int(6) {
      0 => @storage.MatchExp::Eq(path, v)
      1 => @storage.MatchExp::Ne(path, v)
      2 => @storage.MatchExp::Gt(path, v)
      3 => @storage.MatchExp::Gte(path, v)
      4 => @storage.MatchExp::Lt(path, v)
      _ => @storage.MatchExp::Lte(path, v)
    }
  }
}

///|
fn gen_hierarchy_atom(
  rng : FuzzRng,
  user_ids : Array[String],
) -> @storage.MatchExp {
  let root_val = if user_ids.length() == 0 || rng.chance(1, 10) {
    if rng.chance(1, 2) {
      @driver.SqlValue::Text("__nonexistent_root__")
    } else {
      @driver.SqlValue::Null
    }
  } else {
    @driver.SqlValue::Text(rng.pick(user_ids))
  }
  let direction = if rng.chance(1, 2) {
    @core.HierarchyDirection::Descendants
  } else {
    @core.HierarchyDirection::Ancestors
  }
  let include_self = rng.chance(1, 2)
  let max_depth = 1 + rng.next_int(4)
  @storage.MatchExp::HierarchyMatch(
    parent_key="parent_id",
    root_id=root_val,
    direction~,
    include_self~,
    max_depth~,
  )
}

///|
fn gen_int_atom(
  rng : FuzzRng,
  path : String,
  nullable : Bool,
) -> @storage.MatchExp {
  let roll = rng.next_int(100)
  if nullable && roll < 14 {
    match rng.next_int(4) {
      0 => @storage.MatchExp::IsNull(path)
      1 => @storage.MatchExp::IsNotNull(path)
      2 => @storage.MatchExp::Eq(path, @driver.SqlValue::Null)
      _ => @storage.MatchExp::Ne(path, @driver.SqlValue::Null)
    }
  } else if roll < 38 {
    // In / NotIn including empty list and lists containing Null!
    let shape = rng.next_int(5)
    let vals : Array[@driver.SqlValue] = []
    if shape == 0 {
      // empty list -> 1=0 / 1=1
      ()
    } else if shape == 1 {
      // list with Null + non-null -> strict Kleene 3VL
      vals.push(@driver.SqlValue::Int(rng.next_int(5).to_int64()))
      vals.push(@driver.SqlValue::Null)
    } else if shape == 2 {
      // list of only Null
      vals.push(@driver.SqlValue::Null)
    } else {
      let len = 1 + rng.next_int(3)
      for _i = 0; _i < len; _i = _i + 1 {
        vals.push(@driver.SqlValue::Int(rng.next_int(5).to_int64()))
      }
    }
    if rng.chance(1, 2) {
      @storage.MatchExp::In(path, vals)
    } else {
      @storage.MatchExp::NotIn(path, vals)
    }
  } else if roll < 54 {
    let lo = rng.next_int(5).to_int64()
    let hi = rng.next_int(5).to_int64()
    @storage.MatchExp::Between(
      path,
      @driver.SqlValue::Int(lo),
      @driver.SqlValue::Int(hi),
    )
  } else {
    let v = @driver.SqlValue::Int(rng.next_int(5).to_int64())
    match rng.next_int(6) {
      0 => @storage.MatchExp::Eq(path, v)
      1 => @storage.MatchExp::Ne(path, v)
      2 => @storage.MatchExp::Gt(path, v)
      3 => @storage.MatchExp::Gte(path, v)
      4 => @storage.MatchExp::Lt(path, v)
      _ => @storage.MatchExp::Lte(path, v)
    }
  }
}

///|
fn gen_str_atom(
  rng : FuzzRng,
  path : String,
  nullable : Bool,
  pool : Array[String],
) -> @storage.MatchExp {
  let roll = rng.next_int(100)
  if nullable && roll < 14 {
    match rng.next_int(4) {
      0 => @storage.MatchExp::IsNull(path)
      1 => @storage.MatchExp::IsNotNull(path)
      2 => @storage.MatchExp::Eq(path, @driver.SqlValue::Null)
      _ => @storage.MatchExp::Ne(path, @driver.SqlValue::Null)
    }
  } else if roll < 34 {
    let shape = rng.next_int(4)
    let vals : Array[@driver.SqlValue] = []
    if shape == 0 {
      ()
    } else if shape == 1 {
      vals.push(@driver.SqlValue::Text(rng.pick(pool)))
      vals.push(@driver.SqlValue::Null)
    } else {
      let len = 1 + rng.next_int(2)
      for _i = 0; _i < len; _i = _i + 1 {
        vals.push(@driver.SqlValue::Text(rng.pick(pool)))
      }
    }
    if rng.chance(1, 2) {
      @storage.MatchExp::In(path, vals)
    } else {
      @storage.MatchExp::NotIn(path, vals)
    }
  } else if roll < 64 {
    // Like / NotLike / Contains / StartsWith / EndsWith (with escaping & case-sensitivity!)
    let like_pats = [
      "Alpha%", "alpha%", "%\\_1", "%\\%2", "%\\\\3", "_lpha%", "%50", "VIP\\_%",
      "East%", "gold%",
    ]
    let needles = ["_1", "%2", "\\3", "alpha", "Alpha", "VIP", "%", "_", "\\"]
    match rng.next_int(5) {
      0 => @storage.MatchExp::Like(path, rng.pick(like_pats))
      1 => @storage.MatchExp::NotLike(path, rng.pick(like_pats))
      2 => @storage.MatchExp::Contains(path, rng.pick(needles))
      3 => @storage.MatchExp::StartsWith(path, rng.pick(needles))
      _ => @storage.MatchExp::EndsWith(path, rng.pick(needles))
    }
  } else {
    let v = @driver.SqlValue::Text(rng.pick(pool))
    if rng.chance(1, 2) {
      @storage.MatchExp::Eq(path, v)
    } else {
      @storage.MatchExp::Ne(path, v)
    }
  }
}

///|
fn gen_field_atom(
  rng : FuzzRng,
  specs : Array[MsFieldSpec],
) -> @storage.MatchExp {
  let sp = rng.pick(specs)
  if sp.is_decimal {
    gen_decimal_atom(rng, sp.path, sp.nullable)
  } else if sp.is_int {
    gen_int_atom(rng, sp.path, sp.nullable)
  } else {
    gen_str_atom(rng, sp.path, sp.nullable, sp.pool_str)
  }
}

///|
fn gen_field_ref_atom(rng : FuzzRng) -> @storage.MatchExp {
  let pairs = [
    ("rank", "dept.budget"),
    ("dept.budget", "rank"),
    ("rank", "rank"),
    ("dept.budget", "dept.budget"),
    ("balance", "dept.limit_amt"),
    ("dept.limit_amt", "balance"),
    ("balance", "balance"),
  ]
  let (l, r) = rng.pick(pairs)
  let op = match rng.next_int(6) {
    0 => @storage.FieldRefOp::Eq
    1 => @storage.FieldRefOp::Ne
    2 => @storage.FieldRefOp::Gt
    3 => @storage.FieldRefOp::Gte
    4 => @storage.FieldRefOp::Lt
    _ => @storage.FieldRefOp::Lte
  }
  @storage.MatchExp::FieldRef(l, op, r)
}

///|
fn gen_bool_tree(
  rng : FuzzRng,
  depth : Int32,
  gen_leaf : (FuzzRng) -> @storage.MatchExp,
) -> @storage.MatchExp {
  if depth <= 0 || rng.chance(45, 100) {
    let leaf = gen_leaf(rng)
    if rng.chance(28, 100) {
      @storage.MatchExp::Not(leaf)
    } else {
      leaf
    }
  } else {
    let l = gen_bool_tree(rng, depth - 1, gen_leaf)
    let r = gen_bool_tree(rng, depth - 1, gen_leaf)
    let comb = if rng.chance(1, 2) {
      @storage.MatchExp::And(l, r)
    } else {
      @storage.MatchExp::Or(l, r)
    }
    if rng.chance(25, 100) {
      @storage.MatchExp::Not(comb)
    } else {
      comb
    }
  }
}

///|
fn gen_root_match_exp(
  rng : FuzzRng,
  user_ids : Array[String],
) -> @storage.MatchExp {
  let names = ["Alpha", "alpha_1", "beta%2", "g\\3", "zz"]
  let tags = ["VIP_1", "vip_1", "p%50", "x\\y", "plain"]
  let regions = ["east", "west", "East_1", "north%2"]
  let codes = ["A_1", "a_1", "B%2", "C\\3", "zz"]
  let kinds = ["hot", "cold", "warm"]
  let roles = ["admin", "user", "guest"]
  let badges = ["gold", "Gold_1", "sil%ver"]

  let user_scalar_specs : Array[MsFieldSpec] = [
    {
      path: "name",
      is_int: false,
      is_decimal: false,
      nullable: false,
      pool_str: names,
    },
    {
      path: "rank",
      is_int: true,
      is_decimal: false,
      nullable: true,
      pool_str: [],
    },
    {
      path: "tag",
      is_int: false,
      is_decimal: false,
      nullable: true,
      pool_str: tags,
    },
    {
      path: "balance",
      is_int: false,
      is_decimal: true,
      nullable: true,
      pool_str: [],
    },
    {
      path: "dept.region",
      is_int: false,
      is_decimal: false,
      nullable: true,
      pool_str: regions,
    },
    {
      path: "dept.budget",
      is_int: true,
      is_decimal: false,
      nullable: true,
      pool_str: [],
    },
    {
      path: "dept.code",
      is_int: false,
      is_decimal: false,
      nullable: true,
      pool_str: codes,
    },
    {
      path: "dept.limit_amt",
      is_int: false,
      is_decimal: true,
      nullable: true,
      pool_str: [],
    },
  ]
  let user_xn_dotted_specs : Array[MsFieldSpec] = [
    {
      path: "teams.kind",
      is_int: false,
      is_decimal: false,
      nullable: false,
      pool_str: kinds,
    },
    {
      path: "teams.size",
      is_int: true,
      is_decimal: false,
      nullable: true,
      pool_str: [],
    },
    {
      path: "teams.members.role",
      is_int: false,
      is_decimal: false,
      nullable: false,
      pool_str: roles,
    },
    {
      path: "teams.members.level",
      is_int: true,
      is_decimal: false,
      nullable: true,
      pool_str: [],
    },
    {
      path: "collabs.role",
      is_int: false,
      is_decimal: false,
      nullable: false,
      pool_str: roles,
    },
    {
      path: "collabs.level",
      is_int: true,
      is_decimal: false,
      nullable: true,
      pool_str: [],
    },
    {
      path: "friends.name",
      is_int: false,
      is_decimal: false,
      nullable: false,
      pool_str: names,
    },
    {
      path: "friends.rank",
      is_int: true,
      is_decimal: false,
      nullable: true,
      pool_str: [],
    },
    {
      path: "friends.balance",
      is_int: false,
      is_decimal: true,
      nullable: true,
      pool_str: [],
    },
  ]
  let team_specs : Array[MsFieldSpec] = [
    {
      path: "kind",
      is_int: false,
      is_decimal: false,
      nullable: false,
      pool_str: kinds,
    },
    {
      path: "size",
      is_int: true,
      is_decimal: false,
      nullable: true,
      pool_str: [],
    },
  ]
  let member_specs : Array[MsFieldSpec] = [
    {
      path: "role",
      is_int: false,
      is_decimal: false,
      nullable: false,
      pool_str: roles,
    },
    {
      path: "level",
      is_int: true,
      is_decimal: false,
      nullable: true,
      pool_str: [],
    },
  ]
  let user_local_specs : Array[MsFieldSpec] = [
    {
      path: "name",
      is_int: false,
      is_decimal: false,
      nullable: false,
      pool_str: names,
    },
    {
      path: "rank",
      is_int: true,
      is_decimal: false,
      nullable: true,
      pool_str: [],
    },
    {
      path: "tag",
      is_int: false,
      is_decimal: false,
      nullable: true,
      pool_str: tags,
    },
    {
      path: "balance",
      is_int: false,
      is_decimal: true,
      nullable: true,
      pool_str: [],
    },
  ]
  let collab_link_specs : Array[MsFieldSpec] = [
    {
      path: "weight",
      is_int: true,
      is_decimal: false,
      nullable: true,
      pool_str: [],
    },
    {
      path: "badge",
      is_int: false,
      is_decimal: false,
      nullable: true,
      pool_str: badges,
    },
  ]
  let friend_link_specs : Array[MsFieldSpec] = [
    {
      path: "since",
      is_int: true,
      is_decimal: false,
      nullable: true,
      pool_str: [],
    },
  ]
  let dept_specs : Array[MsFieldSpec] = [
    {
      path: "region",
      is_int: false,
      is_decimal: false,
      nullable: true,
      pool_str: regions,
    },
    {
      path: "budget",
      is_int: true,
      is_decimal: false,
      nullable: true,
      pool_str: [],
    },
    {
      path: "limit_amt",
      is_int: false,
      is_decimal: true,
      nullable: true,
      pool_str: [],
    },
  ]

  let gen_exist = fn(r : FuzzRng) -> @storage.MatchExp {
    match r.next_int(10) {
      0 =>
        @storage.MatchExp::RelationMatch(
          "teams",
          gen_bool_tree(r, 1, fn(rr) { gen_field_atom(rr, team_specs) }),
        )
      1 =>
        @storage.MatchExp::RelationMatch(
          "teams.members",
          gen_bool_tree(r, 1, fn(rr) { gen_field_atom(rr, member_specs) }),
        )
      2 =>
        @storage.MatchExp::RelationMatch(
          "collabs",
          gen_bool_tree(r, 1, fn(rr) { gen_field_atom(rr, member_specs) }),
        )
      3 =>
        @storage.MatchExp::RelationMatch(
          "collabs.team",
          gen_bool_tree(r, 0, fn(rr) { gen_field_atom(rr, team_specs) }),
        )
      4 =>
        @storage.MatchExp::RelationMatch(
          "dept.staff",
          gen_bool_tree(r, 0, fn(rr) { gen_field_atom(rr, user_local_specs) }),
        )
      5 =>
        @storage.MatchExp::RelationMatch(
          "friends",
          gen_bool_tree(r, 0, fn(rr) { gen_field_atom(rr, user_local_specs) }),
        )
      6 =>
        @storage.MatchExp::RelationMatch(
          "friends.dept",
          gen_bool_tree(r, 0, fn(rr) { gen_field_atom(rr, dept_specs) }),
        )
      7 =>
        // Nested RelationMatch inside RelationMatch
        @storage.MatchExp::RelationMatch(
          "teams",
          @storage.MatchExp::And(
            gen_field_atom(r, team_specs),
            @storage.MatchExp::RelationMatch(
              "members",
              gen_bool_tree(r, 0, fn(rr) { gen_field_atom(rr, member_specs) }),
            ),
          ),
        )
      8 =>
        // RelationLinkMatch on n:n collabs (link props + target props)
        @storage.MatchExp::RelationLinkMatch(
          "collabs",
          gen_bool_tree(r, 0, fn(rr) { gen_field_atom(rr, collab_link_specs) }),
          gen_bool_tree(r, 0, fn(rr) { gen_field_atom(rr, member_specs) }),
        )
      _ =>
        // RelationLinkMatch on symmetric friends (link prop + target props)
        @storage.MatchExp::RelationLinkMatch(
          "friends",
          gen_bool_tree(r, 0, fn(rr) { gen_field_atom(rr, friend_link_specs) }),
          gen_bool_tree(r, 0, fn(rr) { gen_field_atom(rr, user_local_specs) }),
        )
    }
  }

  gen_bool_tree(rng, 2, fn(r) {
    let roll = r.next_int(100)
    if roll < 34 {
      gen_field_atom(r, user_scalar_specs)
    } else if roll < 44 {
      gen_field_ref_atom(r)
    } else if roll < 58 {
      gen_field_atom(r, user_xn_dotted_specs)
    } else if roll < 76 {
      gen_hierarchy_atom(r, user_ids)
    } else {
      gen_exist(r)
    }
  })
}

///|
fn ms_compare_users_by_balance_and_id(
  a : MsUserRow,
  b : MsUserRow,
  desc : Bool,
  fault : MatchOracleFault,
) -> Int32 {
  let bal_cmp = match (a.balance, b.balance) {
    (None, None) => 0
    (None, Some(_)) => 1 // NULLS LAST
    (Some(_), None) => -1 // NULLS LAST
    (Some(x), Some(y)) => {
      let c = if fault == MatchOracleFault::CorruptDecimalLexicographic {
        fuzz_cmp_decimal_lex(x, y)
      } else {
        x.compare(y)
      }
      if desc {
        -c
      } else {
        c
      }
    }
  }
  if bal_cmp != 0 {
    bal_cmp
  } else if a.id < b.id {
    -1
  } else if a.id > b.id {
    1
  } else {
    0
  }
}

///|
async fn run_match_fuzz_seed(
  backend_label : String,
  seed : Int32,
  queries_per_seed : Int32,
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  fault : MatchOracleFault,
) -> Unit {
  let rng = FuzzRng::new(seed)
  let world = populate_match_fuzz_world(rng, storage, driver)
  let user_ids : Array[String] = []
  for u in world.users {
    user_ids.push(u.id)
  }
  let (spy_drv, spy_log) = FuzzSqlSpyDriver::wrap(driver)
  let active_pred = @storage.MatchExp::Gt("rank", @driver.SqlValue::Int(0L))
  let rich_pred = @storage.MatchExp::Gte(
    "dept.budget",
    @driver.SqlValue::Int(2L),
  )
  let nested_active_pred = @storage.MatchExp::And(
    active_pred,
    @storage.MatchExp::IsNotNull("tag"),
  )

  for step = 0; step < queries_per_seed; step = step + 1 {
    // Guarantee deterministic hierarchy probes (depth truncation & cycle guard) on early steps
    // plus full random Kleene/Decimal/Hierarchy/Relation trees across all steps.
    let exp = if step == 0 && user_ids.length() >= 8 {
      @storage.MatchExp::HierarchyMatch(
        parent_key="parent_id",
        root_id=@driver.SqlValue::Text(user_ids[0]),
        direction=@core.HierarchyDirection::Descendants,
        include_self=false,
        max_depth=2,
      )
    } else if step == 1 && user_ids.length() >= 8 {
      @storage.MatchExp::HierarchyMatch(
        parent_key="parent_id",
        root_id=@driver.SqlValue::Text(user_ids[6]),
        direction=@core.HierarchyDirection::Descendants,
        include_self=false,
        max_depth=4,
      )
    } else {
      gen_root_match_exp(rng, user_ids)
    }

    // 1. Base entity MsUser
    let rows = storage.find(
      driver,
      "MsUser",
      match_exp=exp,
      query=@storage.AttributeQuery::Fields(["id"]),
    )
    let seen : Map[String, Bool] = Map([])
    let actual_ids : Array[String] = []
    for row in rows {
      let id = row.id().unwrap()
      if seen.contains(id) {
        fail(
          "[match_semantics_fuzz backend=" +
          backend_label +
          " seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          "] duplicate root id '" +
          id +
          "' returned for MsUser; exp=" +
          describe_match_exp(exp),
        )
      }
      seen.set(id, true)
      actual_ids.push(id)
    }
    let expected_ids : Array[String] = []
    for u in world.users {
      if world.eval_match(MsNodeRef::User(u.id), exp, fault) == MatchTv::T {
        expected_ids.push(u.id)
      }
    }
    let act_sorted = fuzz_sort_strings(actual_ids)
    let exp_sorted = fuzz_sort_strings(expected_ids)
    if act_sorted != exp_sorted {
      fail(
        "[match_semantics_fuzz backend=" +
        backend_label +
        " seed=" +
        seed.to_string() +
        " step=" +
        step.to_string() +
        "] MsUser mismatch: expected=" +
        fuzz_join_strings(exp_sorted) +
        " actual=" +
        fuzz_join_strings(act_sorted) +
        " exp=" +
        describe_match_exp(exp),
      )
    }

    // 2. Filtered entity root MsActiveUser (rank > 0)
    let f_rows = storage.find(
      driver,
      "MsActiveUser",
      match_exp=exp,
      query=@storage.AttributeQuery::Fields(["id"]),
    )
    let f_seen : Map[String, Bool] = Map([])
    let f_actual : Array[String] = []
    for row in f_rows {
      let id = row.id().unwrap()
      if f_seen.contains(id) {
        fail(
          "[match_semantics_fuzz backend=" +
          backend_label +
          " seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          "] duplicate root id '" +
          id +
          "' returned for MsActiveUser",
        )
      }
      f_seen.set(id, true)
      f_actual.push(id)
    }
    let f_expected : Array[String] = []
    let combined_active = @storage.MatchExp::And(active_pred, exp)
    for u in world.users {
      if world.eval_match(MsNodeRef::User(u.id), combined_active, fault) ==
        MatchTv::T {
        f_expected.push(u.id)
      }
    }
    let fa_s = fuzz_sort_strings(f_actual)
    let fe_s = fuzz_sort_strings(f_expected)
    if fa_s != fe_s {
      fail(
        "[match_semantics_fuzz backend=" +
        backend_label +
        " seed=" +
        seed.to_string() +
        " step=" +
        step.to_string() +
        "] MsActiveUser mismatch: expected=" +
        fuzz_join_strings(fe_s) +
        " actual=" +
        fuzz_join_strings(fa_s) +
        " exp=" +
        describe_match_exp(exp),
      )
    }

    // 3. Every 4th query also verify cross-entity FilteredEntity (MsRichUser) and nested FilteredEntity (MsNestedActiveUser)
    if step % 4 == 0 {
      let r_rows = storage.find(
        driver,
        "MsRichUser",
        match_exp=exp,
        query=@storage.AttributeQuery::Fields(["id"]),
      )
      let r_actual : Array[String] = []
      for row in r_rows {
        r_actual.push(row.id().unwrap())
      }
      let r_expected : Array[String] = []
      let combined_rich = @storage.MatchExp::And(rich_pred, exp)
      for u in world.users {
        if world.eval_match(MsNodeRef::User(u.id), combined_rich, fault) ==
          MatchTv::T {
          r_expected.push(u.id)
        }
      }
      let ra_s = fuzz_sort_strings(r_actual)
      let re_s = fuzz_sort_strings(r_expected)
      if ra_s != re_s {
        fail(
          "[match_semantics_fuzz backend=" +
          backend_label +
          " seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          "] MsRichUser mismatch: expected=" +
          fuzz_join_strings(re_s) +
          " actual=" +
          fuzz_join_strings(ra_s) +
          " exp=" +
          describe_match_exp(exp),
        )
      }

      let n_rows = storage.find(
        driver,
        "MsNestedActiveUser",
        match_exp=exp,
        query=@storage.AttributeQuery::Fields(["id"]),
      )
      let n_actual : Array[String] = []
      for row in n_rows {
        n_actual.push(row.id().unwrap())
      }
      let n_expected : Array[String] = []
      let combined_nested = @storage.MatchExp::And(nested_active_pred, exp)
      for u in world.users {
        if world.eval_match(MsNodeRef::User(u.id), combined_nested, fault) ==
          MatchTv::T {
          n_expected.push(u.id)
        }
      }
      let na_s = fuzz_sort_strings(n_actual)
      let ne_s = fuzz_sort_strings(n_expected)
      if na_s != ne_s {
        fail(
          "[match_semantics_fuzz backend=" +
          backend_label +
          " seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          "] MsNestedActiveUser mismatch: expected=" +
          fuzz_join_strings(ne_s) +
          " actual=" +
          fuzz_join_strings(na_s) +
          " exp=" +
          describe_match_exp(exp),
        )
      }
    }

    // 4. Every 3rd step: verify SQL pushdown pagination (Offset + COUNT(*) OVER() & Keyset)
    //    ordered by Decimal(18,6) `balance` (NULLS LAST) + `id ASC`, reconciled against the
    //    independent reference oracle + SQL spy asserting single-query LIMIT pushdown.
    if step % 3 == 0 {
      let step_tag = "[match_semantics_fuzz backend=" +
        backend_label +
        " seed=" +
        seed.to_string() +
        " step=" +
        step.to_string() +
        "]"
      let matching_users : Array[MsUserRow] = []
      for u in world.users {
        if world.eval_match(MsNodeRef::User(u.id), exp, fault) == MatchTv::T {
          matching_users.push(u)
        }
      }
      let desc = rng.chance(1, 2)
      let sorted_oracle = matching_users.copy()
      sorted_oracle.sort_by(fn(a, b) {
        ms_compare_users_by_balance_and_id(a, b, desc, fault)
      })
      let order_by : Array[@storage.OrderBy] = [
        if desc {
          @storage.OrderBy::desc(
            "balance",
            nulls=Some(@storage.NullsOrder::NullsLast),
          )
        } else {
          @storage.OrderBy::asc(
            "balance",
            nulls=Some(@storage.NullsOrder::NullsLast),
          )
        },
        @storage.OrderBy::asc("id"),
      ]
      let page_limit = 1 + rng.next_int(3)
      let page_offset = rng.next_int(4)

      spy_log.clear()
      let page = storage.find_page(
        spy_drv,
        "MsUser",
        match_exp=exp,
        query=@storage.AttributeQuery::Fields(["id", "balance"]),
        order_by~,
        page=@storage.PageRequest::Offset(limit=page_limit, offset=page_offset),
        include_total=true,
      )
      let select_count = spy_log.count_kind("SELECT")
      let max_rows = if fault == MatchOracleFault::CorruptPaginationPushdownSpy {
        page_limit + 50
      } else {
        spy_log.max_select_rows()
      }
      let max_expected_selects = if page.items.length() == 0 { 2 } else { 1 }
      if select_count > max_expected_selects ||
        !spy_log.has_select_containing("LIMIT") ||
        !spy_log.has_select_containing("OVER()") ||
        max_rows > page_limit {
        fail(
          step_tag +
          " [pagination-pushdown] expected <= " +
          max_expected_selects.to_string() +
          " LIMIT/OVER() SELECT with rows<=" +
          page_limit.to_string() +
          ", got selects=" +
          select_count.to_string() +
          " max_rows=" +
          max_rows.to_string(),
        )
      }
      let expected_total = sorted_oracle.length().to_int64()
      let eff_expected_total = if fault ==
        MatchOracleFault::CorruptPaginationTotalCount {
        expected_total + 1L
      } else {
        expected_total
      }
      if page.total_count != Some(eff_expected_total) {
        let actual_total_str = match page.total_count {
          Some(n) => n.to_string()
          None => "None"
        }
        fail(
          step_tag +
          " [pagination-total] expected total=" +
          eff_expected_total.to_string() +
          " actual=" +
          actual_total_str,
        )
      }
      let exp_slice : Array[String] = []
      let mut idx = page_offset
      while idx < sorted_oracle.length() && exp_slice.length() < page_limit {
        exp_slice.push(sorted_oracle[idx].id)
        idx = idx + 1
      }
      let act_slice : Array[String] = []
      for item in page.items {
        act_slice.push(item.id().unwrap())
      }
      if act_slice != exp_slice {
        fail(
          step_tag +
          " [pagination-offset-order] mismatch (desc=" +
          desc.to_string() +
          " limit=" +
          page_limit.to_string() +
          " offset=" +
          page_offset.to_string() +
          "): expected=" +
          fuzz_join_strings(exp_slice) +
          " actual=" +
          fuzz_join_strings(act_slice) +
          " exp=" +
          describe_match_exp(exp),
        )
      }
      let exp_has_more = page_offset + exp_slice.length() <
        sorted_oracle.length()
      if page.has_more != exp_has_more {
        fail(
          step_tag +
          " [pagination-has-more] expected=" +
          exp_has_more.to_string() +
          " actual=" +
          page.has_more.to_string(),
        )
      }

      // Walk Keyset pagination end-to-end and verify exact concatenation matches sorted_oracle
      let keyset_ids : Array[String] = []
      let mut cursor : String? = None
      let mut pages_walked = 0
      while pages_walked <= world.users.length() + 2 {
        pages_walked = pages_walked + 1
        spy_log.clear()
        let kp = storage.find_page(
          spy_drv,
          "MsUser",
          match_exp=exp,
          query=@storage.AttributeQuery::Fields(["id", "balance"]),
          order_by~,
          page=@storage.PageRequest::Keyset(limit=2, cursor~),
          include_total=false,
        )
        if spy_log.count_kind("SELECT") != 1 ||
          !spy_log.has_select_containing("LIMIT") ||
          spy_log.max_select_rows() > 3 {
          fail(
            step_tag +
            " [keyset-pushdown] expected 1 LIMIT SELECT with <=3 rows, got selects=" +
            spy_log.count_kind("SELECT").to_string() +
            " max_rows=" +
            spy_log.max_select_rows().to_string(),
          )
        }
        for item in kp.items {
          keyset_ids.push(item.id().unwrap())
        }
        if !kp.has_more {
          break
        }
        match kp.next_cursor {
          Some(nc) => cursor = Some(nc)
          None =>
            fail(
              step_tag +
              " [keyset-cursor] has_more=true but next_cursor was None",
            )
        }
      }
      let full_oracle_ids = sorted_oracle.map(fn(u) { u.id })
      if keyset_ids != full_oracle_ids {
        fail(
          step_tag +
          " [keyset-concat] mismatch (desc=" +
          desc.to_string() +
          "): expected=" +
          fuzz_join_strings(full_oracle_ids) +
          " actual=" +
          fuzz_join_strings(keyset_ids) +
          " exp=" +
          describe_match_exp(exp),
        )
      }
    }
  }
}

///|
async test "match_semantics_fuzz SQLite (Kleene 3VL + Decimal + HierarchyMatch + SQL pushdown pagination)" {
  let seeds = fuzz_seed_count()
  let schema = build_match_fuzz_schema()
  let mut ran = 0
  for seed = 1; seed <= seeds; seed = seed + 1 {
    let db = @driver.SqliteDriver::open_memory()
    let drv : &@driver.DatabaseDriver = db
    let storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
    storage.setup(drv)
    run_match_fuzz_seed(
      "sqlite",
      seed,
      36,
      storage,
      drv,
      MatchOracleFault::NoFault,
    )
    drv.close()
    ran = ran + 1
  }
  assert_eq(ran, seeds)
  println(
    "[fuzz-seeds] suite=match_semantics_fuzz backend=sqlite seeds=" +
    ran.to_string(),
  )
}

///|
async test "match_semantics_fuzz Postgres (Kleene 3VL + Decimal + HierarchyMatch + SQL pushdown pagination)" {
  let seeds = fuzz_seed_count()
  let schema = build_match_fuzz_schema()
  @driver.with_isolated_pg_db("match_fuzz", async fn(pg) {
    let drv : &@driver.DatabaseDriver = pg
    let storage = @storage.ERStorage::new(schema, @driver.Dialect::Postgres)
    storage.setup(drv)
    let mut ran = 0
    for seed = 1; seed <= seeds; seed = seed + 1 {
      if seed > 1 {
        let _ = drv.execute(
          "TRUNCATE \"MsUser\", \"MsDept\", \"MsTeam\", \"MsMember\", \"rel_MsUserCollabs\", \"rel_MsUserFriends\" CASCADE",
          [],
        )
      }
      run_match_fuzz_seed(
        "postgres",
        seed,
        36,
        storage,
        drv,
        MatchOracleFault::NoFault,
      )
      ran = ran + 1
    }
    assert_eq(ran, seeds)
    println(
      "[fuzz-seeds] suite=match_semantics_fuzz backend=postgres seeds=" +
      ran.to_string(),
    )
  })
}

///|
async test "match_semantics_fuzz bad-truth sensitivity (3VL, Decimal lex, Hierarchy depth/cycle, Pagination total/pushdown)" {
  let schema = build_match_fuzz_schema()
  let faults : Array[(String, MatchOracleFault)] = [
    ("not_unknown_to_true", MatchOracleFault::CorruptNotUnknownToTrue),
    ("in_null_matches_null", MatchOracleFault::CorruptInNullMatchesNull),
    ("invert_relation_exist", MatchOracleFault::CorruptInvertRelationExist),
    ("decimal_lexicographic", MatchOracleFault::CorruptDecimalLexicographic),
    (
      "hierarchy_ignore_max_depth",
      MatchOracleFault::CorruptHierarchyIgnoreMaxDepth,
    ),
    ("hierarchy_ignore_cycle", MatchOracleFault::CorruptHierarchyIgnoreCycle),
    ("pagination_total_count", MatchOracleFault::CorruptPaginationTotalCount),
    ("pagination_pushdown_spy", MatchOracleFault::CorruptPaginationPushdownSpy),
  ]
  for entry in faults {
    let (fault_name, fault) = entry
    let mut caught = false
    let mut err_msg = ""
    for seed = 1; seed <= 12 && !caught; seed = seed + 1 {
      let db = @driver.SqliteDriver::open_memory()
      let drv : &@driver.DatabaseDriver = db
      let storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
      storage.setup(drv)
      run_match_fuzz_seed("sqlite-bad-truth", seed, 36, storage, drv, fault) catch {
        err => {
          caught = true
          err_msg = err.to_string()
        }
      }
      drv.close()
    }
    assert_true(
      caught,
      msg="bad-truth fault '" +
        fault_name +
        "' was NOT caught by match_semantics_fuzz",
    )
    assert_true(
      err_msg.contains("seed=") && err_msg.contains("step="),
      msg="bad-truth fault '" +
        fault_name +
        "' error lacked seed=/step= context: " +
        err_msg,
    )
  }
}
