import re,sys
t=open(sys.argv[1]).read()
sec=t[t.index('## 1. '):t.index('## 2. ')]
b=re.findall(r'```moonbit\n(.*?)```',sec,re.S)
open(sys.argv[2],'w').write(b[0])
open(sys.argv[3],'w').write('///|\nasync fn example(db : &@axiom.DatabaseDriver, schema : @axiom.Schema) -> Int {\n'+b[1]+'\nleft.length()\n}\n\n///|\nasync test "example compiles" { ignore(example) }\n')
