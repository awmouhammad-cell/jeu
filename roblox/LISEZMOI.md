# Coffre Infini — jeu incrémental Roblox

Ouvre **CoffreInfini.rbxlx** dans Roblox Studio (Fichier → Ouvrir), puis clique sur **Play**.
La map, le coffre, les panneaux et l'interface sont construits automatiquement au lancement.

- `src/Config.lua` : tout l'équilibrage (prix, améliorations, talents, runes, quêtes, ID Robux)
- `src/GameServer.server.lua` + `src/MapBuilder.lua` : serveur et construction de la map
- `src/GameClient.client.lua` : interface et effets
- `python3 build_rbxlx.py` : régénère le .rbxlx après une modification des scripts

Pour la sauvegarde en Studio : Paramètres du jeu → Sécurité → « Enable Studio Access to API Services ».
