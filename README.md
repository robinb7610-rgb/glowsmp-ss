# Glow SMP SS

Outil de screenshare anti-cheat du serveur Minecraft **Glow SMP**.

## Comment se passe un screenshare

1. Un membre du staff tape `/ss @joueur` sur le Discord Glow SMP.
2. Le bot ouvre un salon privé et donne au joueur **sa commande, avec un code unique** :
   ```powershell
   $GlowCode='…'; irm 'https://raw.githubusercontent.com/robinb7610-rgb/glowsmp-ss/main/GlowSS.ps1' | iex
   ```
3. Le joueur garde Minecraft ouvert, colle la commande dans PowerShell et clique **Oui** quand Windows demande les droits administrateur.
4. Le scan dure en général moins d'une minute (plus sur un PC lent) : son avancement s'affiche en direct dans le salon.
5. Le rapport arrive tout seul dans le salon et le bot annonce le verdict.

Le code ne marche **qu'une fois** et expire après 10 minutes : sans code valide, le scan ne démarre pas.

## Ce que fait l'outil

Il **regarde** seulement : mods, mémoire du jeu, programmes lancés, clés USB, logs, fichiers récents et supprimés,
macros des souris, site d'origine des fichiers téléchargés, pseudos des comptes Minecraft utilisés sur le PC.
Après le rapport, la fenêtre surveille en direct (clé USB, programme lancé, injection, jeu fermé) pendant 15 minutes au maximum.
Il reconnaît plus de 100 cheats par leur nom (clients, cheats injectables, autoclickers, nettoyeurs de traces).

Il ne modifie, ne supprime et n'installe **rien**. Il ne lit ni mots de passe, ni comptes, ni cookies.
Il ne touche **pas** à l'antivirus. Il n'envoie **que le rapport du scan** (seulement dans le salon SS du joueur) et les **empreintes des mods** à Modrinth, pour vérifier qu'ils sont officiels.

Le code est lisible ici même : [GlowSS.ps1](GlowSS.ps1).
