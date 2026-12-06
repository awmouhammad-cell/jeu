# Génère CoffreInfini.rbxlx (place Roblox à ouvrir dans Studio) à partir de src/
import os, itertools
here = os.path.dirname(os.path.abspath(__file__))
src = lambda f: open(os.path.join(here, "src", f), encoding="utf-8").read()
ref = itertools.count(1)

def item(cls, name, children=(), source=None):
    props = f'<string name="Name">{name}</string>'
    if source is not None:
        assert "]]>" not in source
        props += f'<ProtectedString name="Source"><![CDATA[{source}]]></ProtectedString>'
        if cls == "Script":
            props += '<bool name="Disabled">false</bool>'
    inner = "".join(children)
    return f'<Item class="{cls}" referent="RBX{next(ref)}"><Properties>{props}</Properties>{inner}</Item>'

xml = '<roblox version="4">' + "".join([
    item("ReplicatedStorage", "ReplicatedStorage", [
        item("Folder", "Shared", [item("ModuleScript", "Config", source=src("Config.lua"))]),
    ]),
    item("ServerScriptService", "ServerScriptService", [
        item("Script", "GameServer", [item("ModuleScript", "MapBuilder", source=src("MapBuilder.lua"))],
             source=src("GameServer.server.lua")),
    ]),
    item("StarterPlayer", "StarterPlayer", [
        item("StarterPlayerScripts", "StarterPlayerScripts", [
            item("LocalScript", "GameClient", source=src("GameClient.client.lua")),
        ]),
    ]),
]) + "</roblox>"
out = os.path.join(here, "..", "CoffreInfini.rbxlx")
open(out, "w", encoding="utf-8").write(xml)
print("OK ->", os.path.normpath(out))
