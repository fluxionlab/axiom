///|
test "no secret and no personal data written in the code is told" {
  let secret : @plan.TypePlan = Secret(Text(0, 9))
  let personal : @plan.TypePlan = Personal(Text(0, 9), on_record=false)
  let told = (ty : @plan.TypePlan, v : @plan.Value) => lit(Of(ty, v))
  let v : @plan.Value = Many([Text("hush")])
  inspect(
    told(List(secret), v),
    content=(
      #|a secret written in the code
    ),
  )
  inspect(
    told(Edit(personal), v),
    content=(
      #|personal data written in the code
    ),
  )
  inspect(
    told(List(Text(0, 9)), v),
    content=(
      #|['hush']
    ),
  )
}

///|
test "a day and a time zone written in the code are told as they are read" {
  let told = (ty : @plan.TypePlan, v : @plan.Value) => lit(Of(ty, v))
  assert_eq(told(Date, Int(20_812L)), "2026-12-25")
  assert_eq(told(Zone, Text("Asia/Tokyo")), "'Asia/Tokyo'")
  assert_eq(
    told(Zone, Text("Asia/Calcutta")),
    "'Asia/Calcutta' (another name of Asia/Kolkata)",
  )
  assert_eq(
    told(Personal(Date, on_record=false), Int(20_812L)),
    "personal data written in the code",
  )
}
