#!/usr/bin/env python3
"""Catalog completeness and safe formatter signatures, independent of region."""
from pathlib import Path
import json,re
base=Path(__file__).resolve().parent.parent
syntax=re.compile(r'^\s*("(?:\\.|[^"\\])*")\s*=\s*("(?:\\.|[^"\\])*")\s*;\s*$')
def load(code):
 data={}
 path=base/'Resources'/f'{code}.lproj'/'Localizable.strings'
 for line in path.read_text().splitlines():
  if not line or line.startswith('//'):continue
  m=syntax.fullmatch(line)
  assert m,(code,line)
  k,v=map(json.loads,m.groups())
  assert k not in data and v,(code,k)
  data[k]=v
 return data
views=[base/'Sources'/f'{f}.m' for f in ('Localization','GlassPanel','main','PowerFlow')]
dynamic={'Mac','Wi-Fi','交流电源','内屏','充电','%@ 分钟','%@ 分钟（单数）','%@ 小时','%@ 小时（单数）',
         'IOReport · 芯片封装','IOReport · 芯片分项合计','IOReport · 部分芯片实测','电池放电估算',
         'SMC 输入减充电功率','IOKit / SMC 传感器','SMC / IOKit 整机功率','硬件未提供整机功率'}
keys=set(re.findall(r'PFL(?:Format)?\(@\"([^\"]+)',"\n".join(p.read_text() for p in views)))|dynamic
fmt=re.compile(r'%(?:([1-9]\d*)\$)?(@|lu|ld)')
def signature(text):
 return sorted((int(n) if n else i,typ) for i,(n,typ) in enumerate(fmt.findall(text),1))
catalogs=[load(code) for code in ('en','zh-Hans','zh-Hant')]
for c in catalogs:
 assert keys<=c.keys(),sorted(keys-c.keys())
 assert c.keys()==catalogs[0].keys()
 for k,v in c.items():
  assert signature(k)==signature(v),(k,v)
assert all('系统' not in v and '电源' not in v for v in catalogs[0].values())
print(f'{len(catalogs[0])} strings per locale; required keys, formatter positions and coverage OK')
