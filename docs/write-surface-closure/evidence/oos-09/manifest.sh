#!/bin/bash
# The migration manifest of the same schemas, made by the tests of two commits: the bytes that are stored.
# usage (repository root): bash manifest.sh <rev> <scratch dir> <native|js>
# The first schema, with every kind of condition and JSON in it, is declared for js only.
R=$1; T=$3; W=$2/manifest-$R-$T
rm -rf "$W"; git clone -q --shared . "$W"; git -C "$W" checkout -q "$R"
m='.to_canonical_json_string())'; p='  println("MANIFEST " + @migration.build_migration_manifest('
{ printf '///|\ntest "zz manifest" {\n'
  [ "$T" = js ] && echo "${p}kmc_every_condition_schema())$m"
  echo "${p}kmc_conditions_schema())$m"
  echo "${p}sga_schema(sga_kept(), @core.AsyncConfig::new()))$m"
  echo '}'; } > "$W/src/zz_manifest_test.mbt"
(cd "$W" && moon test --target "$T" src/zz_manifest_test.mbt 2>&1) | grep '^MANIFEST' | while read -r l; do
  echo "$R $T $(printf '%s' "$l" | wc -c | tr -d ' ') bytes, sha1 $(printf '%s' "$l" | shasum | cut -c1-40)"; done
rm -rf "$W"
