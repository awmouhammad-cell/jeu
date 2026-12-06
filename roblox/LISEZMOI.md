# Coffre Infini — jeu incrémental Roblox

Ouvre **CoffreInfini.rbxlx** dans Roblox Studio (Fichier → Ouvrir), puis clique sur **Play**.
La map (hub + 6 parcelles), les coffres, les panneaux et l'interface se construisent au lancement.
Mets la taille de serveur à **6 joueurs** (Paramètres du jeu → Places) : une parcelle par joueur.

- `src/Config.lua` : équilibrage, talents, runes, événements, admins, musique, sons, ID Robux
- `src/GameServer.server.lua` + `src/MapBuilder.lua` : serveur et construction de la map
- `src/GameClient.client.lua` : interface, effets, musique
- `python3 build_rbxlx.py` : régénère le .rbxlx après une modification des scripts

Admins : liste `Config.Admins` (+ le créateur du jeu, + tout le monde dans Studio). Touche **K**.
Sauvegarde en Studio : Paramètres du jeu → Sécurité → « Enable Studio Access to API Services ».
