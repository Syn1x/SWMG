"""Bundle factual crate identities, alternative fills and known base rewards."""
from pathlib import Path
import argparse,hashlib,json,re
root=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser()
parser.add_argument('--source',type=Path,required=True,help='Captured favor.js containing GD_CRATES')
parser.add_argument('--output',type=Path,default=root/'SWMG/CrateData.lua')
args=parser.parse_args()
source=args.source
rows=json.loads(re.search(r'window\.GD_CRATES\s*=\s*(.*?);(?:\n|$)',source.read_text()).group(1))
assert len(rows)==30 and len({r['id'] for r in rows})==30
out=['-- Factual catalogue checked 2026-11-14; see THIRD-PARTY-NOTICES.txt.',
     '-- Favor is the repeatable base reward. Unknown rewards remain nil.',
     'local _,A=...', 'A.CrateDataVersion="2026-11-14"','A.Crates={']
for r in rows:
    assert r['lv'] in (10,20,35) and r['k'] in (0,1) and r['f'] in (None,5,10,15,20,30)
    fills=[]
    for item,name,quantity,*unused in r['fills']:
        assert item>0 and quantity>0
        fills.append('{id=%d,name=%s,quantity=%d}'%(item,json.dumps(name),quantity))
    fields='id=%d,name=%s,tier=%s,quality=%d,minLevel=%d,favor=%s,fills={%s}'%(r['id'],json.dumps(r['n']),json.dumps(r['t']),r['k']+1,r['lv'],r['f'] or 'nil',','.join(fills))
    out.append('    {'+fields+'},')
out.append('}')
args.output.write_text('\n'.join(out)+'\n',encoding='utf8')
print('Bundled',len(rows),'crates;',sum(r['f'] is not None for r in rows),'known base rewards;',sum(len(r['fills']) for r in rows),'alternative bundles.')
print('Source SHA256:',hashlib.sha256(source.read_bytes()).hexdigest())
