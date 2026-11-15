"""Build factual Favor metadata; the running addon has no external dependency."""
from pathlib import Path
import argparse, ctypes, json, re, sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser()
inputs=parser.add_mutually_exclusive_group(required=True)
inputs.add_argument('--source',type=Path,help='Pinned OneForAll 6.2.1 source directory')
inputs.add_argument('--recipe-json',type=Path,help='Previously captured local-recipes.json from that snapshot')
parser.add_argument('--data-dir',type=Path,required=True,help='Directory containing captured commerce.html')
parser.add_argument('--lua-dll',help='Lua 5.1 library, required with --source')
parser.add_argument('--output',type=Path,default=ROOT/'SWMG/FavorData.lua')
args=parser.parse_args()
if args.source and not args.lua_dll:
    parser.error('--source requires --lua-dll')
DATA=args.data_dir

def lua_run(code):
    lua=ctypes.CDLL(args.lua_dll)
    lua.luaL_newstate.restype=ctypes.c_void_p
    lua.luaL_openlibs.argtypes=[ctypes.c_void_p]
    lua.luaL_loadstring.argtypes=[ctypes.c_void_p,ctypes.c_char_p]
    lua.lua_pcall.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_int,ctypes.c_int]
    lua.lua_tolstring.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_void_p]
    lua.lua_tolstring.restype=ctypes.c_char_p
    lua.lua_close.argtypes=[ctypes.c_void_p]
    state=lua.luaL_newstate();lua.luaL_openlibs(state)
    try:
        error=lua.luaL_loadstring(state,code.encode()) or lua.lua_pcall(state,0,0,0)
        if error: raise RuntimeError(lua.lua_tolstring(state,-1,None).decode())
    finally: lua.lua_close(state)

def export_source():
    source=args.source
    toc=(source/'OneForAll.toc').read_text(encoding='utf-8-sig')
    if '## Version: 6.2.1' not in toc or '## X-License: GPL-3.0-or-later' not in toc:
        parser.error('Expected the GPL-3.0-or-later OneForAll 6.2.1 source snapshot')
    paths=sorted((source/'Data/Professions').glob('*.lua'))
    code=r'''
local ns={}
for _,path in ipairs(PATHS) do local f=assert(loadfile(path));setfenv(f,{});f('OneForAll',ns) end
local function quote(s)return '"'..s:gsub('[%z\1-\31\\"]',function(c)return string.format('\\u%04x',c:byte())end)..'"'end
local function json(t)
 if type(t)=='string' then return quote(t) elseif type(t)~='table' then return tostring(t) end
 local parts={};local array=#t>0
 if array then for _,v in ipairs(t)do parts[#parts+1]=json(v)end
 else for k,v in pairs(t)do parts[#parts+1]=quote(tostring(k))..':'..json(v)end end
 return (array and '[' or '{')..table.concat(parts,',')..(array and ']' or '}')
end
local f=assert(io.open(OUTPUT,'wb'));f:write(json(ns.PROFESSION_RECIPES));f:close()
'''.replace('PATHS','{'+','.join(json.dumps(p.as_posix()) for p in paths)+'}').replace('OUTPUT',json.dumps((DATA/'local-recipes.json').as_posix()))
    lua_run(code)
    return json.loads((DATA/'local-recipes.json').read_text(encoding='utf-8'))

def page_records():
    html=(DATA/'commerce.html').read_text(encoding='utf-8')
    stream=''
    for _,script in re.findall(r'<script([^>]*)>(.*?)</script>',html,re.S):
        if not script.startswith('self.__next_f.push('): continue
        value=script[len('self.__next_f.push('):].rstrip(';')[:-1]
        try:
            record=json.loads(value)
            if len(record)>1 and isinstance(record[1],str): stream+=record[1]
        except ValueError: pass
    records={}
    def walk(value):
        if isinstance(value,dict):
            if 'favorCost' in value:
                records[json.dumps(value,sort_keys=True)]=value
            for child in value.values(): walk(child)
        elif isinstance(value,list):
            for child in value:walk(child)
    for line in stream.splitlines():
        try: walk(json.loads(line.split(':',1)[1]))
        except (ValueError,IndexError): pass
    rows=list(records.values())
    (DATA/'vendor-records.json').write_text(json.dumps(rows,ensure_ascii=False,indent=2),encoding='utf-8')
    return rows

def build(recipes,rows):
    by_item={r['ri']:(p,r) for p,rs in recipes.items() for r in rs if r.get('ri')}
    offers=[v for v in rows if v['itemTypeKey']=='recipes']
    assert len(offers)==311 and len({v['rewardItemId'] for v in offers})==311
    output=['-- Favor recipe metadata, checked 2026-11-12. See THIRD-PARTY-NOTICES.txt.',
        '-- Costs/standing: observed Kovarel commerce catalogue; identities/vendors: GPL OneForAll data.',
        '-- No runtime dependency or network lookup. Recipe fields: item, Favor, required skill, profession, standing.',
        'local _, A = ...','A.FavorDataVersion="2026-11-12"','A.FavorCurrencyID=3402','A.FavorVendors={']
    for p in sorted({by_item[v['rewardItemId']][0] for v in offers}):
        vendors={tuple(v) for r in recipes[p] if r.get('fav') for v in r.get('src',{}).get('v',[])}
        output.append('    ['+json.dumps(p)+']={')
        for id,name,zone in sorted(vendors):
            side='Horde' if zone=='The Barrens' else 'Alliance'
            camp='West of the Crossroads' if side=='Horde' else 'Three Corners'
            output.append('        ['+json.dumps(side)+']={'+','.join([str(id),json.dumps(name),json.dumps(zone),json.dumps(camp)])+'},')
        output.append('    },')
    output.extend(['}','A.FavorRecipes={'])
    for v in sorted(offers,key=lambda v:by_item[v['rewardItemId']][1]['s']):
        p,r=by_item[v['rewardItemId']]
        assert r.get('s') and r.get('rn') and v['favorCost']>0 and v['recipeSkillRequired']>0
        row=[v['rewardItemId'],v['favorCost'],v['recipeSkillRequired'],p,v['standingLabel']]
        if v['recipeSkillRequired']!=r.get('req'):row.append('Catalogue skill differs; verify the recipe tooltip.')
        output.append('    ['+str(r['s'])+']={'+','.join(json.dumps(x,ensure_ascii=False) for x in row)+'},')
    output.append('}')
    args.output.write_text('\n'.join(output)+'\n',encoding='utf-8')
    print('BUNDLED Favor metadata:',len(offers),'recipes; all mapped to bundled spell and recipe IDs')
    offered={v['rewardItemId'] for v in offers}
    print('Old flags absent from current vendor catalogue:',[(p,r['rn']) for p,rs in recipes.items() for r in rs if r.get('fav') and r.get('ri') not in offered])

if __name__=='__main__':
    recipes=json.loads(args.recipe_json.read_text(encoding='utf-8')) if args.recipe_json else export_source()
    rows=page_records()
    print('Local professions',[(p,len(r),sum(bool(x.get('fav')) for x in r)) for p,r in recipes.items()])
    print('Vendor records',len(rows))
    build(recipes,rows)
