import sys,re,json; sys.path.insert(0,'/private/tmp/claude-501/s/189661908435/scratchpad')
from tl import *
from collections import Counter,defaultdict
# background jobs by agent: (start,end,category), from logs/mtimes
D='2026-12-22T'
BG={
'aa8190428681ae161':[('08:04:09','08:07:30','红绿'),('08:08:28','08:09:52','全量'),('08:10:18','08:13:00','红绿'),('08:11:17','08:29:31','变体'),('08:29:31','08:43:50','变体'),('08:43:53','08:46:30','ci'),('08:46:30','08:55:00','门禁')],
'a1fba4010d9c66342':[('09:10:57','09:13:42','ci'),('09:11:31','09:14:58','红绿'),('09:16:20','09:24:34','变体'),('09:19:01','09:21:18','门禁')],
'a8301e4c55d9215e3':[('14:51:00','14:52:25','全量'),('15:02:02','15:04:35','全量'),('15:07:48','15:15:24','变体'),('15:16:45','15:19:50','变体'),('15:19:57','15:26:19','变体'),
  ('15:30:02','15:32:54','ci'),('15:32:54','15:34:27','门禁'),('15:35:36','15:37:38','红绿'),('15:37:38','15:44:29','变体'),('15:44:41','15:51:57','门禁'),('15:51:57','16:29:24','旧变体集'),
  ('16:35:40','16:38:11','ci'),('16:38:11','16:38:56','红绿'),('16:38:56','16:46:04','变体')],
'aef0176dc7850f15a':[('13:28:20','13:30:59','红绿'),('13:32:00','13:44:55','变体'),('13:45:05','13:47:44','ci'),('13:48:01','13:52:23','红绿'),('13:52:23','14:03:26','变体'),('14:03:26','14:05:16','门禁'),('14:05:16','14:13:16','旧变体集'),('14:14:04','14:20:30','旧变体集'),('14:21:34','14:25:20','红绿'),('14:25:20','14:31:10','门禁')],
'a5583f993d0eed236':[('16:48:56','16:51:40','ci'),('16:52:26','16:54:44','红绿'),('16:55:03','16:57:06','门禁'),('16:57:14','17:02:57','旧变体集'),('17:02:57','17:41:57','变体'),('17:41:57','17:47:37','门禁'),('17:47:37','17:58:34','旧变体集')],
'a846344c74b1f8c61':[('11:58:30','12:01:05','ci'),('12:01:29','12:30:10','变体'),('12:07:10','12:28:03','门禁'),('12:29:13','13:12:10','变体重跑'),('12:07:10','12:13:30','门禁'),('13:12:10','13:15:22','门禁')],
'a9efd05386095c17b':[('10:47:05','10:49:24','ci'),('10:42:11','10:44:10','红绿'),('10:52:34','10:58:00','门禁'),('10:59:30','11:01:03','门禁'),('11:01:03','11:09:10','旧变体集'),('11:09:10','11:11:53','门禁'),('11:04:17','11:25:00','变体'),('11:28:31','11:30:58','ci'),('11:38:13','11:55:20','变体'),('11:48:41','11:51:10','ci'),('11:38:28','11:48:30','门禁')],
}
T=lambda s:d.datetime.fromisoformat(D+s+'+08:00')
def cat(cmd,dt,c0=()):
    if c0 and '变体重跑' in c0: return '变体重跑'
    if c0 and '旧变体集' in c0 and '变体' not in c0 and '门禁' not in c0: return '旧变体集'
    if re.search(r'mut-|mut5\d|mut48|mutS|mutC|mutations\.(py|txt)|mut50 part|mut51',cmd): return '变体'
    if re.search(r'scripts/ci\.sh|ci3|ci\.txt|ci2',cmd): return 'ci'
    if re.search(r'red\.sh|green\.sh|escape-proof|redgreen',cmd): return '红绿'
    if re.search(r'run-gates|gates\.log|closure|chain|controls|outsider',cmd): return '门禁'
    return None
for a,bg in BG.items():
    ev,p,last=load(a); s=ev[0][0]
    if a.startswith('aa81'): s=T('07:54:04'); ev=[e for e in ev if e[0]>=s]
    calls=[e for e in ev if e[2] not in('SAY','TEXT')]
    bgi=[(T(x),T(y),c) for x,y,c in bg]
    t=s; sec=Counter(); idle=Counter(); N=int((last-s).total_seconds())
    # per second
    lab=[None]*N; heavy=[False]*N
    for e in calls:
        i,j=int((e[0]-s).total_seconds()),int((e[1]-s).total_seconds())
        dt=j-i; poll=bool(re.search(r'sleep |until |while ',e[3]))
        for k in range(max(0,i),min(N,j)):
            now=s+d.timedelta(seconds=k)
            act=[c for x,y,c in bgi if x<=now<y]
            c=cat(e[3],dt,act)
            if dt<12: c2='短命令'
            elif act:
                c2=c if c in act else ('变体' if '变体' in act else act[-1])
            else: c2=c if (c and dt>=12) else '其它命令(编译/单文件测试等)'
            pr={'短命令':0}.get(c2,1)
            if lab[k] is None or (lab[k]=='短命令' and pr): lab[k]=c2
    model=0; modelbg=0; shortbg=0
    for k in range(N):
        now=s+d.timedelta(seconds=k); act=any(x<=now<y for x,y,c in bgi)
        if lab[k] is None:
            model+=1; modelbg+=act
        else:
            sec[lab[k]]+=1; shortbg+=(act and lab[k]=='短命令')
    bgu=sum(any(x<=s+d.timedelta(seconds=k)<y for x,y,c in bgi) for k in range(N))
    print(a,'wall',round(N/60,1),'model',round(model/60,1),{k:round(v/60,1) for k,v in sec.most_common()},'| bg job union',round(bgu/60,1),'of which model/short work overlaps',round((modelbg+shortbg)/60,1))
