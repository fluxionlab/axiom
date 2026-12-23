import re,subprocess
R=lambda rev:{l.split(' | ')[0][2:]:l for l in subprocess.run(['git','show',rev+':docs/write-surface-closure/population.md'],capture_output=True,text=True).stdout.split('\n') if re.match(r'\| [A-Z]{2}-\d+ \|',l)}
new=R('4544d9f4'); row=None; miss=[]; n=0; none=[]
for l in open('/private/tmp/claude-501/s/189661908435/scratchpad/c55bd-acceptor/map.txt'):
    m=re.match(r'===== (\S+)',l)
    if m: row=m[1]; continue
    m=re.match(r'\S*\s+(\S+) (\d+) -> (\S+)',l)
    if not m: continue
    n+=1
    if m[3]=='None': none.append((row,m[1],m[2])); continue
    if ':'+m[3] not in new[row]: miss.append((row,m[1],m[2],m[3]))
print(n,'positions; mapped line not in the new row:',miss,'; unmapped',none)
