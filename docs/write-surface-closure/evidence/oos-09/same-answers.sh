#!/bin/bash
# Every operator of a condition that takes JSON, on every kind of value and of JSON, at the five places that judge one row: the answers of two trees.
# usage (repository root): bash same-answers.sh <scratch dir> <rev before>; the other tree is the working tree.
D=$1/same; rm -rf "$D"; mkdir -p "$D"
body() { cat <<'T'
///|
test "same answers" {
  let jsons : Array[Json] = [Json::null(), Json::boolean(true), Json::boolean(false), Json::number(0.0), Json::number(1.0), Json::number(1.5), Json::number(2.0, repr="2.00"), Json::string("1"), Json::string("1.5"), Json::string("a"), Json::string("b"), Json::string("[]"),
    Json::array([]), Json::array([Json::number(1.0)]), Json::object(Map([])), Json::object(Map([("a", Json::string("a"))]))]
  let values : Array[(String, @driver.SqlValue?)] = [("none", None), ("null", Some(Null)), ("true", Some(Bool(true))), ("false", Some(Bool(false))), ("0", Some(Int(0L))), ("1", Some(Int(1L))), ("2", Some(Int(2L))), ("1.5f", Some(Float(1.5))),
    ("1.50d", Some(Decimal(@core.DecimalValue::from_string("1.50")))), ("'1'", Some(Text("1"))), ("'a'", Some(Text("a"))), ("'[]'", Some(Text("[]"))), ("bytes", Some(Bytes(b"a")))]
  let lists : Array[Array[Json]] = [[], ..jsons.map(json => [json]), jsons, jsons[1:].to_owned(), [Json::null(), Json::string("a"), Json::array([])], [Json::object(Map([])), Json::number(1.0), Json::null()]]
  let ops : Array[@core.MatchOp] = []
  for json in jsons { ops.push(EQ(json)); ops.push(NE(json)); ops.push(GT(json)); ops.push(GTE(json)); ops.push(LT(json)); ops.push(LTE(json)) }
  for list in lists { ops.push(IN(list)); ops.push(NOT_IN(list)) }
  let mut n = 0
  for value in values {
    let line = StringBuilder()
    for op in ops { line.write_string(JUDGE); n += 1 }
    println("ANSWER PLACE \{value.0} \{line.to_string()}")
  }
  println("ANSWER PLACE \{n} answers")
}
T
}
tri='match TRI(value.1, op) { True => "t"; False => "f"; Unknown => "u" }'
for r in "$2" tree; do
  git clone -q --shared . "$D/$r"; if [ "$r" = tree ]; then rsync -a --delete --exclude _build src/ "$D/$r/src/"; else git -C "$D/$r" checkout -q "$r"; fi
  if [ -f "$D/$r/src/core/json_literal.mbt" ]; then m='s/NOT_IN\(/\@core.MatchOp::not_in(/;s/\bIN\(/\@core.MatchOp::in_(/;s/EQ\(/\@core.MatchOp::eq(/;s/NE\(/\@core.MatchOp::ne(/;s/GTE\(/\@core.MatchOp::gte(/;s/GT\(/\@core.MatchOp::gt(/;s/LTE\(/\@core.MatchOp::lte(/;s/LT\(/\@core.MatchOp::lt(/'
  else m='s/NOT_IN\(/\@core.MatchOp::NotIn(/;s/\bIN\(/\@core.MatchOp::In(/;s/EQ\(/\@core.MatchOp::Eq(/;s/NE\(/\@core.MatchOp::Ne(/;s/GTE\(/\@core.MatchOp::Gte(/;s/GT\(/\@core.MatchOp::Gt(/;s/LTE\(/\@core.MatchOp::Lte(/;s/LT\(/\@core.MatchOp::Lt(/'; fi
  put() { body | perl -pe "$m" | J="$3" P="$1" perl -pe 's/JUDGE/$ENV{J}/; s/PLACE/$ENV{P}/' > "$D/$r/src/$2/zz_same_wbtest.mbt"; }
  fields='(match value.1 { Some(v) => Map([("k", v)]); None => Map([]) })'
  put count computations "${tri/TRI/eval_match_op_tri}"
  put initial-state runtime "${tri/TRI/rsm_init_eval_match_op_tri}"
  body | perl -pe "$m" | J="if eval_payload_bool_exp(@core.BoolExp::atom(\"k\", op), InteractionContext::new(payload=$fields)) { \"t\" } else { \"f\" }" perl -pe 's/JUDGE/$ENV{J}/; s/PLACE/condition/; s/same answers/same answers of a condition/' > "$D/$r/src/runtime/zz_same2_wbtest.mbt"
  put outbox async_computations "if eval_bool_exp_on_fields(@core.BoolExp::atom(\"k\", op), OUTBOX_FIELDS) { \"t\" } else { \"f\" }"
  put check storage "if eval_constraint_bool_exp(@core.BoolExp::atom(\"k\", op), CHECK_FIELDS) { \"t\" } else { \"f\" }"
  sed -i '' "s/OUTBOX_FIELDS/$fields/; s/CHECK_FIELDS/$fields/" "$D/$r"/src/*/zz_same_wbtest.mbt
  for t in native js; do for p in computations runtime async_computations storage; do for f in "$D/$r/src/$p"/zz_same*; do
    (cd "$D/$r" && moon test --target $t "src/$p/$(basename "$f")" 2>&1) | grep -aE '^ANSWER|rror|failed:|╰─' ; done; done > "$D/$r.$t"; done
done
for t in native js; do echo "# $t: $(grep -c ' answers$' "$D/tree.$t") places, $(awk '/ answers$/{n+=$3}END{print n}' "$D/tree.$t") answers, $(awk '$2!~/x/&&!/ answers$/{s+=gsub(/t/,"t",$4)}END{print s}' "$D/tree.$t") of them true; lines that differ from $2: $(diff "$D/$2.$t" "$D/tree.$t" | grep -c '^[<>]')"; done
