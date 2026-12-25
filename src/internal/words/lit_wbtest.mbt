///|
test "no secret and no personal data written in the code is told" {
  let secret : @plan.TypePlan = Secret(Text(0, 9))
  let personal : @plan.TypePlan = Personal(Text(0, 9), false)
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
