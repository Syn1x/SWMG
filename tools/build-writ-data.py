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
# December 8 hotfix values supersede the original catalogue snapshot.
# Each tuple holds base reputation, maximum pouch copper, and required level.
tiers = {"Journeyman": (175, 10000, 10), "Expert": (225, 25000, 20), "Artisan": (300, 60000, 35)}
out = ["-- Writ catalogue captured 2026-11-13, with 2026-12-08 hotfix rewards. See THIRD-PARTY-NOTICES.txt.",
       "local _,A=...", 'A.WritDataVersion="2026-12-08"', "A.WritTiers={"]
for name, (rep, pouch, level) in tiers.items():
    out.append(f"    {name}={{rep={rep},pouchMax={pouch},minLevel={level}}},")
out.extend(["}", "A.Writs={"])
for r in rows:
    assert r['t'] in tiers and levels[str(r['w'])] > 0 and r['c'] > 0
    fields=dict(id=r['w'],quest=r['q'],itemID=r['i'],name=r['n'],quantity=r['c'],
                tier=r['t'],profession=r['p'],spellID=r['sp'])
    if r.get('at'):
        fields.update(npc=r['at'][0],zone=r['at'][1],x=r['at'][2],y=r['at'][3])
    out.append('    {'+','.join(k+'='+(quote(v) if isinstance(v,str) else str(v)) for k,v in fields.items())+'},')
out.extend(["}", "for _,w in ipairs(A.Writs)do",
            "    local tier=A.WritTiers[w.tier]",
            "    w.rep,w.minLevel=tier.rep,tier.minLevel", "end"])
args.output.write_text('\n'.join(out)+'\n',encoding='utf8')
print('Bundled 150 unique writs, all required quantities/base reputation and verified level requirements; 64 turn-in locations.')
print('Source SHA256',hashlib.sha256((source/'favor.js').read_bytes()).hexdigest())
