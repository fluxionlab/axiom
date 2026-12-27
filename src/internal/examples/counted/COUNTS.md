# How many statements it takes

Written by `scripts/statement-counts.sh`; nothing is compared with it. In brackets: beginning and end of a
transaction, ids drawn, locks, reads, writes, the record of what was done. The same for 1, 20 and 150 rows.

| What is done | PostgreSQL | SQLite |
|---|---|---|
| a decision asks for many at once, found by it | 17 (6/0/4/5/1/1; 2 transactions) | 12 (2/0/0/7/2/1) |
| a decision asks for many at once, found by it, in a transaction of the application | 17 (5/0/5/5/1/1) | 12 (2/0/0/7/2/1) |
| a decision asks for many at once, told of them | 15 (6/0/2/5/1/1; 2 transactions) | 10 (2/0/0/5/2/1) |
| a decision asks for many at once, told of them, in a transaction of the application | 13 (5/0/2/4/1/1) | 10 (2/0/0/5/2/1) |
| a page on record | 4 (2/0/0/1/1/0) | 4 (2/0/0/1/1/0) |
| a report others have contradicted | 14 (2/0/4/6/2/0) | 12 (2/0/0/8/2/0) |
| a round in which so many timers wait | 8 (2/0/1/5/0/0) | 7 (2/0/0/5/0/0) |
| a rule changes so many, and each comes among those | 28 (6/0/5/13/3/1; 2 transactions) | 23 (2/0/0/14/6/1) |
| a rule goes through so many rows, and puts one more there for each | 28 (6/0/5/15/1/1; 2 transactions) | 22 (2/0/0/17/2/1) |
| a street is laid, and each house shows its last chamber | 17 (3/0/3/5/5/1) | 20 (2/0/0/7/10/1) |
| a street is shut, and each house | 22 (3/0/5/9/4/1) | 26 (2/0/0/15/8/1) |
| a timer behind reports nobody has seen to | 31 (7/0/4/16/3/1; 3 transactions) | 29 (6/0/0/18/4/1; 3 transactions) |
| a timer, each dispatch | 13 (3/0/2/6/1/1) | 13 (2/0/0/8/2/1) |
| a timer, one from first to last | 29 (7/0/4/14/3/1; 3 transactions) | 27 (6/0/0/16/4/1; 3 transactions) |
| alike, foretold | 16 (3/0/3/5/4/1) | 18 (2/0/0/8/7/1) |
| alike, foretold, tried first | 23 (6/0/3/9/4/1; 2 transactions) | 19 (2/0/0/9/7/1) |
| alike, not foretold | 17 (3/0/3/5/5/1) | 20 (2/0/0/8/9/1) |
| alike, not foretold, tried first | 24 (6/0/3/9/5/1; 2 transactions) | 21 (2/0/0/9/9/1) |
| an answer after others that say the same | 37 (9/0/5/19/4/0; 4 transactions) | 34 (8/0/0/22/4/0; 4 transactions) |
| an answer from outside, each dispatch | 15 (3/0/1/6/4/1) | 16 (2/0/0/8/5/1) |
| an answer from outside, one from first to last | 39 (9/0/4/16/9/1; 4 transactions) | 38 (8/0/0/19/10/1; 4 transactions) |
| apart, foretold | 19 (3/0/5/6/4/1) | 23 (2/0/0/13/7/1) |
| apart, foretold, tried first | 28 (6/0/5/12/4/1; 2 transactions) | 24 (2/0/0/14/7/1) |
| apart, not foretold | 20 (3/0/5/6/5/1) | 25 (2/0/0/13/9/1) |
| apart, not foretold, tried first | 29 (6/0/5/12/5/1; 2 transactions) | 26 (2/0/0/14/9/1) |
| as many houses more, each with a keeper of its own | 24 (6/0/5/11/1/1; 2 transactions) | 17 (2/0/0/12/2/1) |
| ask_prints | 10 (3/0/2/2/2/1) | 9 (2/0/0/3/3/1) |
| book | 13 (3/0/3/4/2/1) | 15 (2/0/0/8/4/1) |
| cascade | 24 (3/0/5/11/4/1) | 30 (2/0/0/19/8/1) |
| cleared, a third gone along | 19 (3/0/4/9/2/1) | 19 (2/0/0/12/4/1) |
| cleared, each with its turn | 19 (3/0/4/9/2/1) | 19 (2/0/0/12/4/1) |
| close | 15 (3/0/4/5/2/1) | 16 (2/0/0/9/4/1) |
| close, a thousand | 19 (3/0/4/5/6/1), every further thousand 6 | 24 (2/0/0/9/12/1), every further thousand 11 |
| drops, foretold | 18 (3/0/4/6/4/1) | 21 (2/0/0/11/7/1) |
| drops, foretold, tried first | 26 (6/0/4/11/4/1; 2 transactions) | 22 (2/0/0/12/7/1) |
| drops, not foretold | 19 (3/0/4/6/5/1) | 23 (2/0/0/11/9/1) |
| drops, not foretold, tried first | 27 (6/0/4/11/5/1; 2 transactions) | 24 (2/0/0/12/9/1) |
| each by what it points at, a third gone along | 14 (3/0/4/4/2/1) | 16 (2/0/0/9/4/1) |
| each by what it points at, each with its turn | 14 (3/0/4/4/2/1) | 16 (2/0/0/9/4/1) |
| each by what it points at, in turn, a third gone along | 18 (3/0/4/5/5/1) | 21 (2/0/0/10/8/1) |
| each by what it points at, in turn, each with its turn | 18 (3/0/4/5/5/1) | 21 (2/0/0/10/8/1) |
| each is made to point at another, looked at first | 19 (6/0/3/8/1/1; 2 transactions) | 13 (2/0/0/8/2/1) |
| each of many rows is made to point at another | 13 (3/0/3/5/1/1) | 13 (2/0/0/8/2/1) |
| erases, foretold | 22 (3/0/4/9/5/1) | 25 (2/0/0/14/8/1) |
| erases, foretold, tried first | 31 (6/0/4/15/5/1; 2 transactions) | 26 (2/0/0/15/8/1) |
| erases, not foretold | 23 (3/0/4/9/6/1) | 27 (2/0/0/14/10/1) |
| erases, not foretold, tried first | 32 (6/0/4/15/6/1; 2 transactions) | 28 (2/0/0/15/10/1) |
| follows, foretold | 19 (3/0/4/8/3/1) | 22 (2/0/0/13/6/1) |
| follows, foretold, tried first | 28 (6/0/4/14/3/1; 2 transactions) | 23 (2/0/0/14/6/1) |
| follows, not foretold | 20 (3/0/4/8/4/1) | 24 (2/0/0/13/8/1) |
| follows, not foretold, tried first | 29 (6/0/4/14/4/1; 2 transactions) | 25 (2/0/0/14/8/1) |
| is told | 51 (9/0/10/24/7/1; 4 transactions) | 43 (8/0/0/27/7/1; 4 transactions) |
| keys, foretold | 18 (3/0/5/6/3/1) | 19 (2/0/0/10/6/1) |
| keys, foretold, tried first | 26 (6/0/5/11/3/1; 2 transactions) | 20 (2/0/0/11/6/1) |
| keys, not foretold | 19 (3/0/5/6/4/1) | 21 (2/0/0/10/8/1) |
| keys, not foretold, tried first | 27 (6/0/5/11/4/1; 2 transactions) | 22 (2/0/0/11/8/1) |
| labels, foretold | 24 (3/0/5/10/5/1) | 24 (2/0/0/12/9/1) |
| labels, foretold, tried first | 34 (6/0/6/16/5/1; 2 transactions) | 25 (2/0/0/13/9/1) |
| labels, not foretold | 25 (3/0/5/10/6/1) | 26 (2/0/0/12/11/1) |
| labels, not foretold, tried first | 35 (6/0/6/16/6/1; 2 transactions) | 27 (2/0/0/13/11/1) |
| leave | 24 (3/0/4/11/5/1) | 27 (2/0/0/16/8/1) |
| leave, a thousand | 33 (3/0/5/11/13/1), every further thousand 13 | 44 (2/0/0/17/24/1), every further thousand 24 |
| leaves after that | 23 (3/0/4/9/6/1) | 26 (2/0/0/14/9/1) |
| lines, each with a code of its own | 9 (3/0/1/3/1/1) | 9 (2/0/0/4/2/1) |
| list | 1 (0/0/0/1/0/0) | 1 (0/0/0/1/0/0) |
| makes, foretold | 19 (3/0/4/8/3/1) | 20 (2/0/0/11/6/1) |
| makes, foretold, tried first | 28 (6/0/4/14/3/1; 2 transactions) | 21 (2/0/0/12/6/1) |
| makes, not foretold | 20 (3/0/4/8/4/1) | 22 (2/0/0/11/8/1) |
| makes, not foretold, tried first | 29 (6/0/4/14/4/1; 2 transactions) | 23 (2/0/0/12/8/1) |
| many come in behind doors, by a decision that has looked | 26 (6/0/5/12/2/1; 2 transactions) | 18 (2/0/0/11/4/1) |
| many come in, each behind a door that hangs on what is two rows away | 16 (3/0/4/6/2/1) | 16 (2/0/0/9/4/1) |
| many doors are shut, by a decision that has looked | 27 (6/0/4/13/3/1; 2 transactions) | 21 (2/0/0/12/6/1) |
| many doors are shut, by what is two rows away | 19 (3/0/4/8/3/1) | 21 (2/0/0/12/6/1) |
| many rows change that others are checked by, looked at first | 23 (6/0/5/10/1/1; 2 transactions) | 16 (2/0/0/11/2/1) |
| many rows change that others below them are checked by | 14 (3/0/4/5/1/1) | 14 (2/0/0/9/2/1) |
| memos, each of somebody erased before, behind a door | 15 (3/0/5/5/1/1) | 13 (2/0/0/8/2/1) |
| memos, each of somebody erased before, behind a door, looked at first | 23 (6/0/4/11/1/1; 2 transactions) | 14 (2/0/0/9/2/1) |
| memos, each too late but for what is left of it | 19 (3/0/5/9/1/1) | 17 (2/0/0/12/2/1) |
| memos, each too late but for what is left of it, looked at first | 31 (6/0/4/19/1/1; 2 transactions) | 18 (2/0/0/13/2/1) |
| notes, each of somebody erased before, by way of another row | 16 (3/0/4/6/2/1) | 16 (2/0/0/9/4/1) |
| notes, each somebody's by way of another row | 16 (3/0/4/6/2/1) | 16 (2/0/0/9/4/1) |
| number | 11 (3/0/3/2/2/1) | 11 (2/0/0/5/3/1) |
| numbered chits, a third gone along | 27 (3/0/4/14/5/1) | 28 (2/0/0/17/8/1) |
| numbered chits, each with its turn | 21 (3/0/4/10/3/1) | 21 (2/0/0/13/5/1) |
| post | 13 (3/0/3/4/2/1) | 14 (2/0/0/7/4/1) |
| removes, foretold | 24 (3/0/5/11/4/1) | 27 (2/0/0/16/8/1) |
| removes, foretold, tried first | 34 (6/0/5/18/4/1; 2 transactions) | 28 (2/0/0/17/8/1) |
| removes, not foretold | 25 (3/0/5/11/5/1) | 29 (2/0/0/16/10/1) |
| removes, not foretold, tried first | 35 (6/0/5/18/5/1; 2 transactions) | 30 (2/0/0/17/10/1) |
| repeat | 4 (3/0/0/1/0/0) | 3 (2/0/0/1/0/0) |
| rules of what has gone, a third gone along | 34 (3/0/5/18/7/1) | 38 (2/0/0/23/12/1) |
| rules of what has gone, each with its turn | 30 (3/0/5/14/7/1) | 34 (2/0/0/19/12/1) |
| seats | 15 (3/0/3/6/2/1) | 13 (2/0/0/6/4/1) |
| sends, foretold | 18 (3/0/5/5/4/1) | 22 (2/0/0/12/7/1) |
| sends, foretold, tried first | 27 (6/0/5/11/4/1; 2 transactions) | 23 (2/0/0/13/7/1) |
| sends, not foretold | 19 (3/0/5/5/5/1) | 24 (2/0/0/12/9/1) |
| sends, not foretold, tried first | 28 (6/0/5/11/5/1; 2 transactions) | 25 (2/0/0/13/9/1) |
| shares, foretold | 19 (3/0/4/8/3/1) | 20 (2/0/0/11/6/1) |
| shares, foretold, tried first | 28 (6/0/4/14/3/1; 2 transactions) | 21 (2/0/0/12/6/1) |
| shares, not foretold | 20 (3/0/4/8/4/1) | 22 (2/0/0/11/8/1) |
| shares, not foretold, tried first | 29 (6/0/4/14/4/1; 2 transactions) | 23 (2/0/0/12/8/1) |
| shut_out | 17 (3/0/4/6/3/1) | 19 (2/0/0/10/6/1) |
| shut_out, a thousand | 28 (3/0/5/8/11/1), every further thousand 17 | 37 (2/0/0/12/22/1), every further thousand 26 |
| sits, foretold | 22 (3/0/5/9/4/1) | 25 (2/0/0/14/8/1) |
| sits, foretold, tried first | 31 (6/0/5/15/4/1; 2 transactions) | 26 (2/0/0/15/8/1) |
| sits, not foretold | 23 (3/0/5/9/5/1) | 27 (2/0/0/14/10/1) |
| sits, not foretold, tried first | 32 (6/0/5/15/5/1; 2 transactions) | 28 (2/0/0/15/10/1) |
| so many causes, and a rule puts one more there for each | 27 (6/0/5/13/2/1; 2 transactions) | 20 (2/0/0/13/4/1) |
| stamps, foretold | 34 (6/0/8/12/7/1; 2 transactions) | 24 (2/0/0/10/11/1) |
| stamps, not foretold | 35 (6/0/8/12/8/1; 2 transactions) | 26 (2/0/0/10/13/1) |
| stays | 10 (4/0/2/2/1/1) | 8 (2/0/0/3/2/1) |
| tells, foretold | 19 (3/0/4/7/4/1) | 23 (2/0/0/12/8/1) |
| tells, foretold, tried first | 28 (6/0/4/13/4/1; 2 transactions) | 24 (2/0/0/13/8/1) |
| tells, not foretold | 20 (3/0/4/7/5/1) | 25 (2/0/0/12/10/1) |
| tells, not foretold, tried first | 29 (6/0/4/13/5/1; 2 transactions) | 26 (2/0/0/13/10/1) |
| the same seats | 13 (3/0/4/6/0/0) | 8 (2/0/0/6/0/0) |
| unsays, foretold | 20 (3/0/5/7/4/1) | 24 (2/0/0/13/8/1) |
| unsays, foretold, tried first | 29 (6/0/5/13/4/1; 2 transactions) | 25 (2/0/0/14/8/1) |
| unsays, not foretold | 21 (3/0/5/7/5/1) | 26 (2/0/0/13/10/1) |
| unsays, not foretold, tried first | 30 (6/0/5/13/5/1; 2 transactions) | 27 (2/0/0/14/10/1) |
| weighs, foretold | 15 (3/0/4/4/3/1) | 18 (2/0/0/9/6/1) |
| weighs, foretold, tried first | 23 (6/0/4/9/3/1; 2 transactions) | 19 (2/0/0/10/6/1) |
| weighs, not foretold | 16 (3/0/4/4/4/1) | 20 (2/0/0/9/8/1) |
| weighs, not foretold, tried first | 24 (6/0/4/9/4/1; 2 transactions) | 21 (2/0/0/10/8/1) |
| what is left over | 12 (4/0/1/7/0/0; 2 transactions) | 11 (4/0/0/7/0/0; 2 transactions) |
| what is made of many notes is sent again | 12 (2/0/1/6/3/0) | 12 (2/0/0/7/3/0) |
| wishes | 17 (3/0/6/5/2/1) | 16 (2/0/0/9/4/1) |
