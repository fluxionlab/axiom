import json,sys
m=json.load(open(sys.argv[1])); v=[x for x in m['variants'] if x['name'].startswith(sys.argv[2]+' ')][0]
for e in v['edits']:
    s=open(e['file']).read(); assert s.count(e['old'])==1; open(e['file'],'w').write(s.replace(e['old'],e['new']))
