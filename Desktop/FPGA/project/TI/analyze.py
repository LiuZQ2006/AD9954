import re
from collections import Counter

with open('claude_md/data.md', 'r', encoding='utf-8') as f:
    lines = f.readlines()

# 100kHz TOP_ALL (lines 1-22)
bins=[]; mags=[]
for i in range(0,22):
    s=lines[i].strip()
    if s.startswith('aa'):
        for p in s.split('aa '):
            if p.strip():
                bs=[int(b,16) for b in ('aa '+p).split()]
                if len(bs)==33:
                    for pk in range(3):
                        bo=1+pk*10
                        bins.append(bs[bo]|(bs[bo+1]<<8))
                        mags.append(bs[bo+2]|(bs[bo+3]<<8)|(bs[bo+4]<<16)|(bs[bo+5]<<24))
mset=set(mags)
print(f'100kHz TOP_ALL: {len(mags)//3} pkts, {len(bins)} peaks')
print(f'  Mag unique: {sorted([hex(m) for m in mset])}')
print(f'  Bins: {min(bins)}-{max(bins)}, top3: {Counter(bins).most_common(3)}')
print(f'  Expected bin=200 (100kHz)')
print()

# 100Hz TOP_ALL (lines 26-43)
bins=[]; mags=[]
for i in range(25,43):
    s=lines[i].strip()
    if s.startswith('aa'):
        for p in s.split('aa '):
            if p.strip():
                bs=[int(b,16) for b in ('aa '+p).split()]
                if len(bs)==33:
                    for pk in range(3):
                        bo=1+pk*10
                        bins.append(bs[bo]|(bs[bo+1]<<8))
                        mags.append(bs[bo+2]|(bs[bo+3]<<8)|(bs[bo+4]<<16)|(bs[bo+5]<<24))
mset=set(mags)
print(f'100Hz TOP_ALL: {len(mags)//3} pkts, {len(bins)} peaks')
print(f'  Mag unique: {sorted([hex(m) for m in mset])}')
print(f'  Bins: {min(bins)}-{max(bins)}, top3: {Counter(bins).most_common(3)}')
print(f'  Expected: bin=0 (100Hz<500Hz, in DC bin, EXCLUDED from search)')
print()

# 100Hz ADC_TEST (line 46)
vals=[int(b,16) for b in lines[45].strip().split()]
diffs=[abs(vals[j+1]-vals[j]) for j in range(len(vals)-1)]
print(f'100Hz ADC_TEST: {len(vals)} samples, {min(vals):#04x}-{max(vals):#04x}')
print(f'  avg diff={sum(diffs)/len(diffs):.1f}, max diff={max(diffs)}')
print(f'  Status: CLEAN')
print()

# 100kHz ADC_TEST (lines 49-71)
all_vals=[]
for i in range(48,71):
    s=lines[i].strip()
    if s and 'ADC_TEST' not in s:
        all_vals.extend([int(b,16) for b in s.split()])
diffs=[abs(all_vals[j+1]-all_vals[j]) for j in range(len(all_vals)-1)]
print(f'100kHz ADC_TEST: {len(all_vals)} samples, {min(all_vals):#04x}-{max(all_vals):#04x}')
print(f'  avg diff={sum(diffs)/len(diffs):.1f}, max diff={max(diffs)}')
print(f'  Status: GARBAGE (adjacent samples jump wildly)')