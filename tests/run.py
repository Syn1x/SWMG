"""Run offline Lua 5.1 tests with a Lua executable or a compatible shared library."""
import argparse
import ctypes
import os
from pathlib import Path
import shutil
import subprocess

parser = argparse.ArgumentParser()
runtime = parser.add_mutually_exclusive_group()
runtime.add_argument('--lua', help='Lua 5.1 or LuaJIT executable')
runtime.add_argument('--lua-dll', help='Compatible Lua 5.1 shared library')
parser.add_argument('--saved-variables', help='Read-only replay of an existing game SavedVariables file')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
os.chdir(root)

source = (root / 'tests' / 'test.lua').read_bytes()
replay = str(Path(args.saved_variables).resolve()) if args.saved_variables else None
if replay:
    source += b"\nassert(loadfile('tests/replay.lua'))(featureHarness, FA_REPLAY_PATH)\n"
executable = args.lua
if not executable and not args.lua_dll:
    executable = shutil.which('lua5.1') or shutil.which('luajit')
if executable:
    env = os.environ.copy()
    if replay:
        env['SWMG_REPLAY_PATH'] = replay
    prefix = b"assert(_VERSION == 'Lua 5.1', 'Tests require Lua 5.1 or LuaJIT')\n"
    if replay:
        prefix += b"FA_REPLAY_PATH = os.getenv('SWMG_REPLAY_PATH')\n"
    try:
        result = subprocess.run([executable, '-'], input=prefix + source, cwd=root, env=env)
    except OSError as error:
        raise SystemExit(f'Cannot start Lua runtime: {error}')
    raise SystemExit(result.returncode)

library = args.lua_dll or r'C:\Program Files\obs-studio\bin\64bit\lua51.dll'
if not Path(library).is_file():
    parser.error('Provide --lua with Lua 5.1/LuaJIT, or --lua-dll with a compatible shared library')
lua = ctypes.CDLL(library)
lua.luaL_newstate.restype = ctypes.c_void_p
lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
lua.luaL_loadbuffer.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t, ctypes.c_char_p]
lua.luaL_loadbuffer.restype = ctypes.c_int
lua.lua_pcall.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int]
lua.lua_pcall.restype = ctypes.c_int
lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.POINTER(ctypes.c_size_t)]
lua.lua_tolstring.restype = ctypes.c_char_p
lua.lua_close.argtypes = [ctypes.c_void_p]
lua.lua_pushstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
lua.lua_setfield.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p]
state = lua.luaL_newstate()
if not state:
    raise SystemExit('Unable to create Lua state')
try:
    lua.luaL_openlibs(state)
    if replay:
        lua.lua_pushstring(state, replay.encode('utf-8'))
        lua.lua_setfield(state, -10002, b'FA_REPLAY_PATH')
    source = b"assert(_VERSION == 'Lua 5.1', 'Tests require Lua 5.1 or LuaJIT')\n" + source
    status = lua.luaL_loadbuffer(state, source, len(source), b'@tests/test.lua')
    if not status:
        status = lua.lua_pcall(state, 0, 0, 0)
    if status:
        message = lua.lua_tolstring(state, -1, None)
        raise SystemExit(message.decode('utf-8', errors='replace') if message else 'Lua error')
finally:
    lua.lua_close(state)
