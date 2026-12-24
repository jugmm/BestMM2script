"""Build the public bundle. Never executes Roblox source or touches autoexec."""
from pathlib import Path
import hashlib
import json
import re

ROOT = Path(__file__).resolve().parents[1]
MODULES = ('Scope', 'Catalog', 'Context', 'Movement', 'Combat', 'Farm', 'Boxes','Blink', 'Optimizer', 'Guard', 'SkinDb', 'SkinChanger', 'EspStyle', 'Chams', 'ESP', 'StyleEditor','ColorAnim','Search','SearchBar', 'Visuals', 'World','KillIcons', 'SkinExtras', 'EspPreview', 'SkinPreview', 'SkinInventory', 'HubUI', 'Runtime')


def digest(body):
    return hashlib.sha256(body).hexdigest()


def read(path):
    return path.read_text(encoding='utf-8-sig')


def module(path):
    return '(function()\n' + read(path) + '\nend)()'


def build():
    source = read(ROOT / 'baseline/monitor-v5.2.luau')

    def edit(old, new, expected=1):
        nonlocal source
        count = source.count(old)
        if count != expected:
            raise ValueError(f'Expected {expected} occurrences, found {count}: {old[:90]}')
        source = source.replace(old, new)

    edit('public server hopper v5.2', 'public server hopper v6.0')
    edit('Version="5.2"', 'Version="6.0"')
    edit('''if env[key] and type(env[key].Stop) == "function" then
    warn("[MM2] Already running. Use " .. key .. ".Stop() before restarting.")
    return
end''', '''if env[key] and type(env[key].Stop) == "function" then
    env[key].Stop() -- release owned resources before a deliberate rerun
end''')
    edit('    local function toast(kind,title,body,duration)\n        if not preferences.values.Notifications then return end\n',
         '    local function toast(kind,title,body,duration)\n        if not preferences.values.Notifications then return end\n        if state.HubNotify and state.HubNotify(kind,title,body)then return end -- v6: the hub draws these\n')
    edit('". Reviewing for "..CONFIG.CheatConfirm.." eligible s."', '". Reviewing for "..CONFIG.CheatConfirm.." more eligible seconds."')
    edit('        launch.Visible=not black.Visible\n', '        launch.Visible=false -- v6: the hub Floor Plan option replaces this button\n')
    edit('    local ok,err=pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId,candidate.id,me) end)',
         '    if state.HubNotify then pcall(state.HubNotify,"info","Server hop","Joining a public server with "..(candidate.maxPlayers-candidate.playing).." free slots") end\n    local ok,err=pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId,candidate.id,me) end)')
    edit('''    local function toggle()
        black.Visible=not black.Visible
        apply()
    end''', '''    local function toggle()
        black.Visible=not black.Visible
        apply()
        if state.MapToggled then pcall(state.MapToggled,black.Visible) end
    end''')
    # The new menu owns these controls. Persisted legacy preferences must not hide the world.
    edit('setSaver(stats.saver)', 'setSaver(false) -- v6 hub owns the FPS cap')
    edit('local function setSaver(on)\n', '''local function setSaver(on)
    local hub=env.MM2_MONITOR_HUB
    if hub and hub.Set then hub.Set("BackgroundSaver",on);return end
''')
    edit('local function set3D(on)\n', '''local function set3D(on)
    local hub=env.MM2_MONITOR_HUB
    if hub and hub.Context.values.No3D then on=false end
''')
    edit('    local function applyPreferences(v)\n', '''    local function applyPreferences(v)
        CONFIG.Pause3D=false -- the full-screen dashboard is optional in v6
        CONFIG.AntiIdle=false -- one owned anti-idle connection in the new hub
''')
    start = source.index('    local settingsPanel=(function()')
    last = '    connections[#connections+1]={Disconnect=function()settingsPanel.Destroy()end}'
    finish = source.index(last, start) + len(last)
    source = source[:start] + '''    state.OpenMap=function()black.Visible=true;apply();if state.MapToggled then pcall(state.MapToggled,true)end end
    state.CloseMap=function()black.Visible=false;apply();if state.MapToggled then pcall(state.MapToggled,false)end end
    state.IsMapOpen=function()return black.Visible end
    state.SetPreference=function(k,v)return preferences:set(k,v)end
    state.GetPreferences=function()return table.clone(preferences.values)end
    black.Visible=false;apply()
''' + source[finish:]

    # Repair inherited UTF-8 decoded as Windows-1252 only where the inverse is exact.
    # Never run text through an implicit platform codec again.
    fixed = []
    for line in source.splitlines(keepends=True):
        if any(marker in line for marker in ('Ã', 'â€', 'Â')):
            try:
                line = line.encode('cp1252').decode('utf-8')
            except (UnicodeEncodeError, UnicodeDecodeError):
                pass
        fixed.append(line)
    source = ''.join(fixed)

    library = read(ROOT / 'src/Snowfall.luau')
    if 'loadstring(' in library:
        raise ValueError('Unreviewed executable dependency remains in the UI library')

    factories = '\n'.join(f'modules.{name}={module(ROOT / "src" / (name + ".luau"))}' for name in MODULES)
    hub = '''
-- v6 owned hub, original adapters; archived references are never loaded here.
local function startHub()
 local modules={}
FACTORIES
 local Library=LIBRARY
 return modules.Runtime.start(modules,Library,state)
end
if not VALIDATION then
 local ok,result=xpcall(startHub,debug.traceback)
 if not ok then warn("[MM2 v6] Hub initialization failed: "..tostring(result));state.HubError=tostring(result)end
end
'''.replace('FACTORIES', factories).replace('LIBRARY', '(function()\n' + library + '\nend)()')
    source += hub
    # This repository's baseline is already public. Do not apply the multiline
    # private-list replacement a second time to its single-line empty table.
    assert 'local NAMES = {} -- Optional personal blocklist.' in source
    public = source
    versions = {'public': public}
    (ROOT / 'dist').mkdir(parents=True, exist_ok=True)
    for edition, body in versions.items():
        target = ROOT / 'dist/MM2-Monitor.luau'
        target.write_text(body, encoding='utf-8', newline='\n')
        assert target.read_bytes() == body.encode('utf-8'), 'Written bytes differ from the artifact manifest input'
    manifest = {'version': '6.0', 'execution': 'Not executed in Roblox during this review',
                'baseline_sha256': digest((ROOT / 'baseline/monitor-v5.2.luau').read_bytes()),
                'artifacts': {key: {'sha256': digest(body.encode('utf-8')), 'bytes': len(body.encode('utf-8'))}
                              for key, body in versions.items()},
                'modules': {name: digest((ROOT / 'src' / (name + '.luau')).read_bytes()) for name in MODULES},
                'ui': {'Snowfall': digest((ROOT / 'src/Snowfall.luau').read_bytes())},
                'reference_sources_executed': False}
    (ROOT / 'dist/build.json').write_text(json.dumps(manifest, indent=2) + '\n', encoding='utf-8', newline='\n')
    print(json.dumps(manifest['artifacts'], indent=2))


if __name__ == '__main__':
    build()
