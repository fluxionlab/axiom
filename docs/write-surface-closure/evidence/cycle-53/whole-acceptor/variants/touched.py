# variants whose edited declaration, or whose named test files, differ between <old> and 0ce7c06
import json,subprocess,sys,re
R="/private/tmp/claude-501/s/189661908435/scratchpad/c53c-acceptor/ci-clone"
def show(c,f):
    p=subprocess.run(["git","-C",R,"show",f"{c}:{f}"],capture_output=True,text=True); return p.stdout if p.returncode==0 else ""
def decls(t): return ["///|\n"+d.strip("\n") for d in t.split("///|\n")]
old,man,out=sys.argv[1:4]; m=json.load(open(man)); keep=[]; drop=[]
for v in m["variants"]:
    why=[]
    for e in v.get("edits") or [v]:
        prior=set(decls(show(old,e["file"])))
        ds=[d for d in decls(show("0ce7c06",e["file"])) if e["old"].strip("\n") in d]
        if not ds or any(d not in prior for d in ds): why.append("declaration")
    for k in (v.get("killers") or m["files"]):
        k=k if k.startswith("src/") else "src/"+k
        if show(old,k)!=show("0ce7c06",k): why.append(k.split("/")[-1])
    (keep if why else drop).append((v["name"],sorted(set(why))))
print(man.split("/")[-1],"since",old,"keep",len(keep),"drop",len(drop))
for n,w in keep: print("  keep",n[:80],w)
json.dump({**m,"variants":[v for v in m["variants"] if v["name"] in {n for n,_ in keep}]},open(out,"w"),ensure_ascii=False)
