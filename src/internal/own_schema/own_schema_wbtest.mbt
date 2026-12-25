///|
test "whether a schema is the own one by the name of the user alone" {
  let told = []
  for
    path in [
      "\"$user\", public", "$user,public", "axiom,\"$user\",public", "\"$user\",axiom",
      "\"axiom\"", " AXIOM , \"$user\"", "\"a,\"\"$user\"\"\",\"$user\",axiom", "nowhere, \"Axiom\", \"$user\"",
    ] {
    told.push("\{path}: \{is_by_name_of_user(path, "axiom")}")
  }
  inspect(
    told.join("\n"),
    content=(
      #|"$user", public: true
      #|$user,public: true
      #|axiom,"$user",public: false
      #|"$user",axiom: true
      #|"axiom": false
      #| AXIOM , "$user": false
      #|"a,""$user""","$user",axiom: true
      #|nowhere, "Axiom", "$user": true
    ),
  )
}
