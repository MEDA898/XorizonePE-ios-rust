"""Verify recorded Linux Vulkan comparison evidence, not a live Metal test."""
from pathlib import Path
import csv,re
p=Path(__file__).resolve().parent/'proof'
frames=set()
for name,count in [('c42-main-frames-compare.csv',76),('c42-main-regression-compare.csv',96)]:
 rows=list(csv.DictReader((p/name).open()))
 assert len(rows)==count
 for x in rows:
  assert (name,x['frame']) not in frames and re.fullmatch('[a-f0-9]{64}',x['base_sha256']) and x['base_sha256']==x['candidate_sha256']
  frames.add((name,x['frame']))
assert len(frames)==172
for name in ['fps-integrated-proof-unit.log','fps-c42-baseline-unit.log']:
 assert '5 passed; 0 failed' in (p/name).read_text()
print('HPE_BUILD102_RECORDED_LINUX_VULKAN_172_IDENTICAL_FRAMES_PASS')
