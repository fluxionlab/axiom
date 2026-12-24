"""Compare src/ between two commits: drop every line that is only a // comment, and
require every differing hunk of the raw diff to consist only of such lines."""
import subprocess,sys,re
a,b=sys.argv[1:3]
def g(*x): return subprocess.run(["git",*x],capture_output=True,text=True,check=True).stdout
raw=g("diff","--raw","--no-renames",a,b,"--","src","moon.mod","scripts")
bad=0;n=0
for l in raw.splitlines():
    st=l.split("\t")[0].split()[-1]; p=l.split("\t")[1]
    if st!="M": print("not a modification",l); bad+=1; continue
    n+=1
    A,B=[g("show",f"{c}:{p}").split("\n") for c in (a,b)]
    # a line that is only a comment, and not inside a multi-line string (#| lines start with #|)
    s=lambda L:[x for x in L if not re.match(r"\s*//",x)]
    if s(A)!=s(B): print("code differs",p); bad+=1
    # number of block separators unchanged
    if sum(x.startswith("///|") for x in A)!=sum(x.startswith("///|") for x in B): print("block marks",p); bad+=1
ls=lambda c:g("ls-tree","-r",c,"--","src","moon.mod","scripts").splitlines()
A=dict((x.split("\t")[1],x.split()[2]) for x in ls(a));B=dict((x.split("\t")[1],x.split()[2]) for x in ls(b))
print("files",len(A),len(B),"changed blobs",sum(A.get(k)!=B.get(k) for k in A|B),"compared",n,"bad",bad)
