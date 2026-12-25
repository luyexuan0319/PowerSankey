#!/usr/bin/env python3
"""Every SF Symbol used must exist on the minimum macOS the app declares."""
from pathlib import Path
import plistlib,re
base=Path(__file__).resolve().parent.parent
table=Path('/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist')
if not table.exists():
 print('SF Symbol availability table not found; check skipped')
 raise SystemExit
catalog=plistlib.loads(table.read_bytes())
number=lambda v:tuple(map(int,v.split('.')))
minimum=number(plistlib.loads((base/'Resources/Info.plist').read_bytes())['LSMinimumSystemVersion'])
source=(base/'Sources/GlassPanel.m').read_text()
# Only code that names an icon; dictionary keys such as "left" are also symbol names.
icons=source[source.index('static NSString *railIcon('):source.index('static NSView *glass(')]
icons+="\n".join(l for l in source.splitlines() if re.search(r'SystemSymbolName:|\bsym\(|NSString \*image=',l))
# Only the values of the action-to-symbol map name SF Symbols.
menu=source.split('NSDictionary *icons=@{',1)[1].split('};',1)[0]
icons+=" "+re.sub(r'@"[a-z]+"\s*:',"",menu)
icons+=" ".join(re.findall(r'icon=(@"[a-z0-9.]+")',source))
icons+=source.split('static NSString *PFBatterySymbol(',1)[1].split('}',1)[0]
used=set(re.findall(r'@"([a-z0-9.]+)"',icons))
unknown=used-catalog['symbols'].keys()
assert not unknown,unknown
assert {'battery.75','battery.100.bolt','powerplug.fill','cpu'}<=used,sorted(used)
late={n:v for n in used if number(v:=catalog['year_to_release'][catalog['symbols'][n]]['macOS'])>minimum}
assert not late,late
print(f'{len(used)} SF Symbols exist on macOS {".".join(map(str,minimum))}')
