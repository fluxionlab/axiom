import random
R=[l.rstrip('\n').split('\t') for l in open('/private/tmp/claude-501/s/189661908435/scratchpad/step8-early/rows.tsv')][1:]
for nm,c,seed in (('broad',6,51),('strict',9,52)):
    random.seed(seed); y=sorted(r[0] for r in R if r[c]=='1'); n=sorted(r[0] for r in R if r[c]=='0')
    print(nm,'pass',random.sample(y,3),'fail',random.sample(n,2))
