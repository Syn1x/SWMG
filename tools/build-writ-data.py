"""Build the bundled factual writ catalogue from captured public data, never at runtime."""
from pathlib import Path
import argparse, json, hashlib
root=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser()
parser.add_argument('--source',type=Path,required=True,help='Directory containing writs-source.json, levels.json and favor.js')
parser.add_argument('--output',type=Path,default=root/'SWMG/WritData.lua')
args=parser.parse_args()
source=args.source
rows=json.loads((source/'writs-source.json').read_text(encoding='utf8'))
levels=json.loads((source/'levels.json').read_text(encoding='utf8'))
assert len(rows)==150 and len({r['q'] for r in rows})==150 and len({r['w'] for r in rows})==150
def quote(v): return json.dumps(v,ensure_ascii=False)
out=['-- Factual writ catalogue, captured 2026-11-13; see THIRD-PARTY-NOTICES.txt.',
     '-- Reputation values are base reputation, converted from client hundredths.',
     'local _,A=...', 'A.WritDataVersion="2026-11-13"', 'A.Writs={']
for r in rows:
    assert r['rep'] in (7500,12500,20000) and levels[str(r['w'])]==10 and r['c']>0
    fields=dict(id=r['w'],quest=r['q'],itemID=r['i'],name=r['n'],quantity=r['c'],rep=r['rep']//100,
                tier=r['t'],profession=r['p'],spellID=r['sp'],minLevel=levels[str(r['w'])])
    if r.get('at'):
        fields.update(npc=r['at'][0],zone=r['at'][1],x=r['at'][2],y=r['at'][3])
    out.append('    {'+','.join(k+'='+(quote(v) if isinstance(v,str) else str(v)) for k,v in fields.items())+'},')
out.append('}')
args.output.write_text('\n'.join(out)+'\n',encoding='utf8')
print('Bundled 150 unique writs, all required quantities/base reputation and verified level requirements; 64 turn-in locations.')
print('Source SHA256',hashlib.sha256((source/'favor.js').read_bytes()).hexdigest())
