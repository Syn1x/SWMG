"""Regenerate the standalone recipe snapshot from an explicitly supplied local source.

Normal addon builds use the checked-in BuiltinRecipes.lua and do not need OneForAll.
This maintenance tool preserves the fields used by Craft -> DE, without executing
OneForAll's runtime or loading another addon in the game.
"""
import argparse
import ctypes
import hashlib
import json
from pathlib import Path

parser=argparse.ArgumentParser()
parser.add_argument('--source',type=Path,required=True)
parser.add_argument('--lua-dll',required=True)
parser.add_argument('--output',type=Path,help='Output addon directory; defaults to SWMG')
args=parser.parse_args()
root=Path(__file__).resolve().parents[1]
addon=args.output or root/'SWMG'
addon.mkdir(parents=True,exist_ok=True)
names=['Alchemy','Blacksmithing','Cooking','Enchanting','Engineering','FirstAid','Leatherworking','Tailoring']
files=[args.source/'Data'/'Professions'/f'{name}.lua' for name in names]
toc=(args.source/'OneForAll.toc').read_text(encoding='utf-8-sig')
if '## Version: 6.2.1' not in toc or '## X-License: GPL-3.0-or-later' not in toc:
    parser.error('This generator is pinned to GPL-3.0-or-later OneForAll 6.2.1. Supply that source snapshot; do not replace the bundled data with a different version without reviewing the schema and provenance.')
license_bytes=(args.source/'LICENSE.txt').read_bytes()
assert b'GNU GENERAL PUBLIC LICENSE' in license_bytes and b'Version 3, 29 June 2007' in license_bytes
header='''-- Bundled recipe snapshot for Shadow Wizard Money Gang.
-- Derived from OneForAll 6.2.1, Data/Professions/*.lua.
-- Copyright (C) 2026 Smoergi. SPDX-License-Identifier: GPL-3.0-or-later
-- Modified 2026-11-08: retained crafting/planning fields; packed as tab-separated
-- rows, decoded one at a time by RecipeCatalogue.lua. No external addon needed.
-- This data is provided WITHOUT ANY WARRANTY. See COPYING-RECIPES.txt and
-- THIRD-PARTY-NOTICES.txt for the license, attribution and upstream provenance.
-- Fields: spell, output item, name, count, quality, skill, recipe item, recipe name,
-- faction, followed by zero or more reagent item/count/name triples. Empty = nil.
-- Actual item level and disenchant eligibility still come from the game client.
local _, A = ...
A.BuiltinRecipeVersion = "2026-11-08 / OneForAll 6.2.1"
A.BuiltinRecipes = {
'''
quote=lambda s:json.dumps(str(s),ensure_ascii=False)
source='''local namespace = {}
local paths = {PATHS}
for _,path in ipairs(paths) do
    local loader=assert(loadfile(path));setfenv(loader,{});loader('OneForAll',namespace)
end
local fields={'s','i','n','c','q','req','ri','rn','side'}
local function cell(value)
    if value==nil then return '' end
    assert(type(value)=='number' or type(value)=='string','Unsupported catalogue scalar')
    local text=tostring(value);assert(not text:find('[\\t\\r\\n]'),'Unexpected field separator')
    return text
end
local output=assert(io.open(OUTPUT,'wb'));output:write(HEADER)
local professions={};for name in pairs(namespace.PROFESSION_RECIPES) do professions[#professions+1]=name end;table.sort(professions)
local count=0
for _,profession in ipairs(professions) do
    output:write('    [',string.format('%q',profession),'] = {\\n')
    for _,recipe in ipairs(namespace.PROFESSION_RECIPES[profession]) do
        local row={};for _,key in ipairs(fields)do row[#row+1]=cell(recipe[key]) end
        for _,reagent in ipairs(recipe.r or {})do
            for i=1,3 do row[#row+1]=cell(reagent[i]) end
        end
        output:write('        ',string.format('%q',table.concat(row,'\\t')),',\\n');count=count+1
    end
    output:write('    },\\n')
end
output:write('}\\n');output:close()
assert(count==2176,'Unexpected recipe count: '..count)
print('BUNDLED: '..count..' recipes in '..#professions..' professions')
'''.replace('PATHS',','.join(quote(p.as_posix()) for p in files)).replace('OUTPUT',quote((addon/'BuiltinRecipes.lua').as_posix())).replace('HEADER',quote(header))
lua=ctypes.CDLL(args.lua_dll)
lua.luaL_newstate.restype=ctypes.c_void_p
lua.luaL_openlibs.argtypes=[ctypes.c_void_p]
lua.luaL_loadbuffer.argtypes=[ctypes.c_void_p,ctypes.c_char_p,ctypes.c_size_t,ctypes.c_char_p]
lua.lua_pcall.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_int,ctypes.c_int]
lua.lua_tolstring.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_void_p]
lua.lua_tolstring.restype=ctypes.c_char_p
lua.lua_close.argtypes=[ctypes.c_void_p]
state=lua.luaL_newstate()
assert state
try:
    lua.luaL_openlibs(state);payload=source.encode('utf-8')
    status=lua.luaL_loadbuffer(state,payload,len(payload),b'@bundle-recipes')
    if not status:status=lua.lua_pcall(state,0,0,0)
    if status:raise RuntimeError(lua.lua_tolstring(state,-1,None).decode('utf-8'))
finally:lua.lua_close(state)
(addon/'COPYING-RECIPES.txt').write_bytes(license_bytes)
notice='''BUNDLED RECIPE DATA

BuiltinRecipes.lua is adapted from OneForAll 6.2.1 by Smoergi.
Copyright (C) 2026 Smoergi
License: GNU General Public License, version 3 or (at your option) any later version.
Full license: COPYING-RECIPES.txt.
This data is distributed WITHOUT ANY WARRANTY, including MERCHANTABILITY or
FITNESS FOR A PARTICULAR PURPOSE. See the license for details.

Source files: OneForAll/Data/Professions/{Alchemy,Blacksmithing,Cooking,
Enchanting,Engineering,FirstAid,Leatherworking,Tailoring}.lua.
Source snapshot: OneForAll 6.2.1.
OneForAll is not required to install, load, build or use this addon.

Modified for Shadow Wizard Money Gang on 2026-11-08: retained recipe spell IDs,
output item/count/name/quality, required skill, recipe item/name, faction and
all reagent IDs/quantities/names. Removed fields not consumed by Craft -> DE.
Packed records into readable tab-separated Lua strings, decoded incrementally
on demand. The addon contains all 2,176 source recipe records, including non-DE
recipes; eligibility and missing-price safeguards are applied when evaluating.
No OneForAll UI or runtime code is included. The transformation source is
tools/bundle-recipes.py in the source repository. Normal builds use the bundled
Lua source directly; no external source lookup is performed at runtime.

Upstream provenance stated in the source file headers:
All profession recipes extracted from the WoW Forever client database, build
1.60.1.70205, via wago.tools DB2 exports. Recipe sources (vendors, drops, quests)
from QuestieDB and Wowhead Forever. Season of Discovery leftovers excluded.
Updated against wowtbc.gg WoW Forever recipe data since 2026-11-08.
These attributions describe upstream's sources, not independent verification.

QuestieDB / Questie attribution retained from OneForAll:
QuestieDB Forever data is derived from Questie.
Sources: https://github.com/Questie/questiedb and https://github.com/Questie/Questie
License: GNU General Public License v3.0.
License text: https://www.gnu.org/licenses/gpl-3.0.html

SOURCE SNAPSHOT SHA256
'''
for path in files:
    notice+=hashlib.sha256(path.read_bytes()).hexdigest()+'  Data/Professions/'+path.name+'\n'
notice_path=addon/'THIRD-PARTY-NOTICES.txt'
existing=notice_path.read_text(encoding='utf-8') if notice_path.exists() else ''
marker="MERCHANT'S FAVOR METADATA"
if marker in existing:
    notice+='\n'+existing[existing.index(marker):]
notice_path.write_text(notice,encoding='utf-8')
print(f'Packed Lua: {(addon/"BuiltinRecipes.lua").stat().st_size:,} bytes; license and notices included.')
