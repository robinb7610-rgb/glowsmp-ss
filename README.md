# Glow SMP SS

Outil de screenshare anti-cheat du serveur Minecraft **Glow SMP**.

## Lancer un scan (joueur)

Minecraft **ouvert**, puis dans PowerShell :

```powershell
irm 'https://raw.githubusercontent.com/robinb7610-rgb/glowsmp-ss/main/GlowSS.ps1' | iex
```

Windows demande les droits administrateur : cliquer **Oui**. Une fenêtre s'ouvre avec le résultat.

## Ce que fait l'outil

Il **regarde** seulement : mods, mémoire du jeu, programmes lancés, clés USB, logs, fichiers récents.
Il reconnaît plus de 100 cheats par leur nom (clients, cheats injectables, autoclickers, nettoyeurs de traces).

Il ne modifie, ne supprime, n'installe et n'envoie **rien**. Il ne touche **pas** à l'antivirus.
Seul fichier créé : le rapport `.txt` sur le Bureau.

Le code est lisible ici même : [GlowSS.ps1](GlowSS.ps1).
