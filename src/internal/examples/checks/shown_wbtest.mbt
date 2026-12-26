// What a query may not let out, one example for each way.

///|
priv struct Look {
  most : @m.Field[Look, Int64, @m.Given]
  if_any : @m.Field[Look, Int64?, @m.Given]
  whom : @m.Field[Look, @m.Id[Shop]?, @m.Given]
}

///|
/// Whoever comes may see all bulbs by it, and of each what is said here.
fn bulb_grant(
  name : String,
  shows : (Bulb) -> Array[@m.See[Bulb]],
  only_by? : (Bulb) -> Array[@m.See[Bulb]],
) -> @m.Grant[Bulb] {
  @m.grant(
    name,
    of=bulb,
    to=@m.anyone,
    allows=(_, _) => @m.lit(true),
    shows~,
    only_by?,
  )
}

///|
let sees_times : @m.Grant[Bulb] = bulb_grant("sees_times", b => [b.times.see()])

///|
let sees_glow : @m.Grant[Bulb] = bulb_grant("sees_glow", b => {
  [b.glow.see(), b.times.see()]
})

///|
let counts_only : @m.Grant[Bulb] = bulb_grant("counts_only", _ => [])

///|
let has_times : @m.Grant[Bulb] = bulb_grant("has_times", b => [b.times.see()], only_by=b => {
  [b.times.see()]
})

///|
let shut : @m.Grant[Bulb] = bulb_grant("shut", _ => []).only_to_exclude()

///|
fn shop_grant(shows : (Shop) -> Array[@m.See[Shop]]) -> @m.Grant[Shop] {
  @m.grant(
    "sees_shop",
    of=shop,
    to=@m.anyone,
    allows=(_, _) => @m.lit(true),
    shows~,
  )
}

///|
/// A shop comes by itself, as long as it is in use.
let keeper : @m.Who[Shop] = @m.callers("keeper", of=shop, live=me => {
  [(me[shop.f.used].more(@m.lit(0)), @m.refusal("shut", status=403))]
})

///|
/// One query of the bulbs.
fn look(
  under : Array[@m.Grant[Bulb]],
  shows~ : (@m.Wants[Look, Bulb]) -> Unit = _ => (),
  where_? : (@m.Line[Bulb, Look], @m.QueryArgs[Bulb, Look], Look) -> @m.Expr[
    Bulb,
    Look,
    Bool,
  ],
  order~ : (@m.Line[Bulb, Look]) -> @m.Order[Bulb, Look] = _ => @m.sorted([]),
) -> @m.Query[Look] {
  @m.query(
    "look",
    of=bulb,
    under~,
    at_most=1,
    q => {
      shows(q)
      {
        most: q.arg("most", @m.int),
        if_any: q.arg("if_any", @m.opt(@m.int)),
        whom: q.arg_id_opt("whom", shop.name),
      }
    },
    where_?,
    order=(b, _, _) => order(b),
  )
}

///|
fn looks(query : @m.Query[Look]) -> Array[@m.Module] {
  bulbs([query.part()])
}

///|
let shown : Array[Example] = [
  no(
    "hands_over_hidden",
    "a column the policy does not show",
    looks(look([sees_times], shows=q => ignore(q.shows("glow", bulb.f.glow)))),
    [
      "C70 look: hands over Bulb.glow as glow, and the policy sees_times does not show it: show it there, or write shows_if_visible, which says whether he may see it, or leave it out",
    ],
  ),
  no(
    "hands_over_hidden_by_one",
    "one of two policies shows it, and he may come by the other",
    looks(
      look([sees_glow, sees_times], shows=q => {
        ignore(q.shows("glow", bulb.f.glow))
      }),
    ),
    [
      "C70 look: hands over Bulb.glow as glow, and the policy sees_times does not show it: show it there, or write shows_if_visible, which says whether he may see it, or leave it out",
    ],
  ),
  yes(
    "hands_over_if_visible",
    "the same, told whether he may",
    looks(
      look([sees_glow, sees_times], shows=q => {
        ignore(q.shows_if_visible("glow", bulb.f.glow))
      }),
    ),
  ),
  no(
    "hands_over_along",
    "a column of the row a reference leads to, and the version of that row",
    looks(
      look([sees_times], shows=q => {
        ignore(q.shows("tax", bulb.f.shop.then(shop.f.tax)))
        ignore(q.version_of("shop_version", bulb.f.shop))
      }),
    ),
    [
      "C70 look: hands over Bulb.shop_id.tax as tax, and the policy sees_times does not show it: show it there, or write shows_if_visible, which says whether he may see it, or leave it out",
      "C70 look: hands over the version of Bulb.shop_id as shop_version, and the policy sees_times does not show it: show it there, or leave it out",
    ],
  ),
  no(
    "hands_over_rows",
    "which rows there are, where they may only be counted",
    looks(look([sees_times, counts_only], shows=q => ignore(q.id()))),
    [
      "C70 look: hands over rows, and the policy counts_only shows nothing, so that they can only be counted: show something there, or count them by a query without shows",
    ],
  ),
  yes("counts_rows", "they are counted", looks(look([counts_only]))),
  no(
    "waits_for_hidden",
    "the query of a wait, which is in no module by itself",
    {
      let query = look([sees_times], shows=q => {
        ignore(q.shows("glow", bulb.f.glow))
      })
      let wait = @m.wait("on", on=query, until=_ => @m.lit(true))
      bulbs([wait.part()])
    },
    [
      "C70 look: hands over Bulb.glow as glow, and the policy sees_times does not show it: show it there, or write shows_if_visible, which says whether he may see it, or leave it out",
    ],
  ),
  no(
    "goes_by_hidden",
    "rows chosen by an argument, by a condition with a name and in an order, each by what he may not see",
    looks(
      look(
        [sees_times],
        where_=(b, q, f) => {
          b[bulb.f.shop.then(shop.f.used)].at_most(q[f.most]) & b.holds(dear)
        },
        order=b => @m.sorted([b[bulb.f.lit_at].asc()]),
      ),
    ),
    [
      "C70 look: chooses its rows by Bulb.shop_id.used, and the policy sees_times does not show it: he could tell it from what comes back. Where only such rows are for him, say it in allows(..) of the policy and not here; or show it there; or write visible_or, which says what counts where he may not see it",
      "C70 look: chooses its rows by Bulb.shop_id.tax, and the policy sees_times does not show it: he could tell it from what comes back. Where only such rows are for him, say it in allows(..) of the policy and not here; or show it there; or write visible_or, which says what counts where he may not see it",
      "C70 look: orders its rows by Bulb.lit_at, and the policy sees_times does not show it: he could tell it from what comes back. Show it there, or write visible_or, which says what counts where he may not see it",
    ],
  ),
  no(
    "goes_by_hidden_always",
    "only what is on, which nobody who asks can change: every row that comes back says so",
    looks(look([sees_times], where_=(b, _, _) => b[bulb.f.glow].among([On]))),
    [
      "C70 look: chooses its rows by Bulb.glow, and the policy sees_times does not show it: he could tell it from what comes back. Where only such rows are for him, say it in allows(..) of the policy and not here; or show it there; or write visible_or, which says what counts where he may not see it",
    ],
  ),
  yes(
    "goes_by_hidden_in_the_policy",
    "the same, said by the policy",
    looks(
      look([
        @m.grant(
          "sees_what_is_on",
          of=bulb,
          to=@m.anyone,
          allows=(b, _) => b[bulb.f.glow].among([On]),
          shows=b => [b.times.see()],
        ),
      ]),
    ),
  ),
  yes(
    "goes_by_seen",
    "by what he may see; by what counts where he may not; and by what the policies that apply to him are asked for when he gives it",
    looks(
      look(
        [sees_glow, sees_times],
        where_=(b, q, f) => {
          b[bulb.f.times].at_most(q[f.most]) &
          b.visible_or(bulb.f.glow, hidden=@m.named(Off)).among([Off]) &
          q.if_given(f.if_any, n => b[bulb.f.shop.then(shop.f.tax)].equals(n))
        },
        order=b => @m.sorted([b[bulb.f.times].asc()]),
      ),
    ),
  ),
  no(
    "asks_hidden_beside",
    "rows of another table by a column that is not shown there, given or not",
    looks(
      look([sees_times], where_=(b, q, f) => {
        let dearer = (n : @m.Expr[Bulb, Look, Int64]) => {
          b.has_visible([shop_grant(s => [s.used.see()])], s => {
            s[shop.f.tax].more(n)
          })
        }
        dearer(q[f.most]) & q.if_given(f.if_any, n => dearer(n))
      }),
    ),
    [
      "C70 look: asks for rows of Shop by Shop.tax, and the policy sees_shop does not show it: he could tell it from what comes back. Where only such rows are for him, say it in allows(..) of the policy and not here; or show it there",
    ],
  ),
  yes(
    "asks_seen_beside",
    "by one that is shown",
    looks(
      look([sees_times], where_=(b, q, f) => {
        b
        .count_visible([shop_grant(s => [s.tax.see()])], s => {
          s[shop.f.tax].more(q[f.most])
        })
        .more(@m.lit(0))
      }),
    ),
  ),
  no(
    "asks_who_counts",
    "whether somebody still counts, by what is not shown of him",
    looks(
      look(
        [bulb_grant("sees_shop_of", b => [b.shop.see()])],
        shows=q => ignore(q.id()),
        where_=(b, _, _) => keeper.is_live(b[bulb.f.shop]),
        order=_ => @m.sorted([]),
      ),
    ),
    [
      "C70 look: chooses its rows by Bulb.shop_id.used, and the policy sees_shop_of does not show it: he could tell it from what comes back. Where only such rows are for him, say it in allows(..) of the policy and not here; or show it there; or write visible_or, which says what counts where he may not see it",
    ],
  ),
  no(
    "asks_who_counts_named",
    "the same of whom he names, one after the other",
    looks(
      look([sees_times], where_=(_, q, f) => {
        q.if_given(f.whom, whom => keeper.is_live(whom))
      }),
    ),
    [
      "C70 look: asks with is_live(..) whether somebody still counts whom no column names: whoever asks could name one after the other. Ask it of a column that is shown, or say it in allows(..) of the policy",
    ],
  ),
  yes(
    "asks_who_counts_seen",
    "the same, where what that goes by is shown",
    looks(
      look(
        [
          bulb_grant("sees_shop_of", b => {
            [b.shop.see(), b.shop.then(shop.f.used).see()]
          }),
        ],
        where_=(b, _, _) => keeper.is_live(b[bulb.f.shop]),
      ),
    ),
  ),
  no(
    "value_not_asked",
    "a policy for whoever has the value, and nobody is asked for it, or only where he likes",
    looks(
      look([has_times], where_=(b, q, f) => {
        q.if_given(f.if_any, n => b[bulb.f.times].equals(n)) &
        b[bulb.f.times].at_most(q[f.most])
      }),
    ),
    [
      "C70 look: goes by the policy has_times, which is only for whoever has Bulb.times already (only_by), and does not ask that it equals an argument that is always given",
    ],
  ),
  yes(
    "value_asked",
    "he is",
    looks(
      look([has_times], where_=(b, q, f) => {
        q[f.most].equals(b[bulb.f.times]) & @m.lit(true)
      }),
    ),
  ),
  no(
    "value_not_asked_of_an_id",
    "he names the row, or asks whether there is one, without it",
    looks(
      look(
        [sees_times],
        shows=q => ignore(q.arg_id("one", bulb.name, visible_by=[has_times])),
        where_=(b, _, _) => {
          b.has_visible([has_times], x => x[bulb.f.times].more(@m.lit(1)))
        },
      ),
    ),
    [
      "C70 look: goes by the policy has_times, which is only for whoever has Bulb.times already (only_by), and does not ask that it equals an argument that is always given",
      "C70 look.one: goes by the policy has_times, which is only for whoever has Bulb.times already (only_by), and does not ask that it equals an argument that is always given",
    ],
  ),
  no(
    "excludes_nothing",
    "a policy that is there to leave rows out, and lets them in",
    looks(
      look(
        [shut],
        shows=q => ignore(q.arg_id("one", bulb.name, visible_by=[shut])),
        where_=(b, _, _) => b.has_visible([shut], _ => @m.lit(true)),
      ),
    ),
    [
      "C70 look: goes by the policy shut, which is only there to leave rows out (only_to_exclude): it stands in a has_visible(..) that is negated, and that asks nothing by an argument",
      "C70 look: asks by the policy shut, which is only there to leave rows out (only_to_exclude): it stands in a has_visible(..) that is negated, and that asks nothing by an argument",
      "C70 look.one: goes by the policy shut, which is only there to leave rows out (only_to_exclude): it stands in a has_visible(..) that is negated, and that asks nothing by an argument",
    ],
  ),
  no(
    "excludes_by_argument",
    "it is negated, and he can try one value after the other",
    looks(
      look([sees_times], where_=(b, q, f) => {
        b.has_visible([shut], x => x[bulb.f.times].equals(q[f.most])).negate()
      }),
    ),
    [
      "C70 look: asks by the policy shut, which is only there to leave rows out (only_to_exclude): it stands in a has_visible(..) that is negated, and that asks nothing by an argument",
    ],
  ),
  yes(
    "excludes",
    "it leaves out",
    looks(
      look([sees_times], where_=(b, _, _) => {
        b
        .has_visible([shut], x => {
          x.id().equals(b.id()) & x[bulb.f.glow].among([Off])
        })
        .negate()
      }),
    ),
  ),
]
