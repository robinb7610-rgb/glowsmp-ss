# =====================================================================
#  GlowSS v3 - outil de screenshare Minecraft (LECTURE SEULE)
#
#  Lancement (PowerShell en administrateur, Minecraft OUVERT) :
#    commande donnee par le bot Discord (/ss) : $GlowCode='...'; irm 'URL' | iex
#
#  Ce que fait l'outil : il REGARDE seulement (fichiers, registre, memoire du jeu),
#  affiche ce qui est suspect dans une fenetre et envoie le rapport dans le salon SS du joueur.
#  Ce qu'il ne fait PAS :
#    - il ne modifie, ne supprime, ne lance et n'installe RIEN
#    - il n'envoie RIEN d'autre que le rapport, et seulement au salon SS (code unique du bot /ss)
#    - il ne touche PAS a l'antivirus (ni lecture, ni exclusion, ni desactivation)
#    - il ne lit ni mots de passe, ni tokens, ni cookies
#  Fichiers crees : le rapport .txt sur le Bureau (+ une copie temporaire pour la relance admin, supprimee a la fin).
#
#  Garder ce fichier en UTF-8 SANS BOM (un BOM casse "irm | iex").
# =====================================================================

$GS_Version = '3.1'
# Adresse "raw" GitHub de ce fichier : sert a se relancer tout seul en administrateur.
$GS_Url = 'https://raw.githubusercontent.com/robinb7610-rgb/glowsmp-ss/main/GlowSS.ps1'
# Code unique donne par le bot Discord (/ss) dans la commande : $GlowCode='...'; irm ... | iex
# C'est la cle du salon SS du joueur : le rapport y est envoye, puis le bot detruit le code (une seule utilisation).
$GS_Code = "$GlowCode".Trim()
$GS_Webhook = $null

# =====================================================================
#  CODE DU SCAN (tourne en arriere-plan pendant que la fenetre s'affiche)
# =====================================================================
$GS_CodeScan = {
$ErrorActionPreference = 'SilentlyContinue'

$GS_Heures     = 48   # fenetre "recent"
$GS_MinutesUsb = 30   # cle debranchee moins de X min avant le scan = alerte rouge
$GS_Depuis     = (Get-Date).AddHours(-$GS_Heures)
$GS_Admin      = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

function Add-Res {
    param([string]$Cat, [string]$Niveau, [string]$Titre, [string]$Detail = '', [string]$Chemin = '', [string]$Cheat = '')
    $o = [pscustomobject]@{ Cat = $Cat; Niveau = $Niveau; Titre = $Titre; Detail = $Detail; Chemin = $Chemin; Cheat = $Cheat }
    if ($GS_Sync) { $GS_Sync.Queue.Enqueue($o); return }
    $c = @{ ROUGE = 'Red'; ORANGE = 'Yellow'; OK = 'Green'; INFO = 'Gray' }[$Niveau]
    Write-Host ("  [{0,-6}] {1}{2}" -f $Niveau, $(if ($Cheat) { "<$Cheat> " }), $Titre) -ForegroundColor $c
    if ($Detail) { Write-Host "           $Detail" -ForegroundColor DarkGray }
}
function Set-Etape([int]$Pct, [string]$Txt) {
    if ($GS_Sync) { $GS_Sync.Pct = $Pct; $GS_Sync.Etape = $Txt } else { Write-Host ''; Write-Host "=== $Txt ===" -ForegroundColor Cyan }
}
function Set-Stat([string]$Cle, $Valeur) { if ($GS_Sync) { $GS_Sync.Stats[$Cle] = $Valeur } }
function Format-Date($d) { if ($d) { '{0:dd/MM/yyyy HH:mm}' -f $d } else { '?' } }
function Format-Duree([TimeSpan]$t) {
    if ($t.TotalHours -lt 1) { return ('{0} min' -f [int]$t.TotalMinutes) }
    if ($t.TotalDays -lt 1) { return ('{0} h {1} min' -f [int][Math]::Floor($t.TotalHours), $t.Minutes) }
    '{0} j {1} h' -f $t.Days, $t.Hours
}

# =====================================================================
#  BASE DE CHEATS CONNUS
#  S 'Nom' 'Type' 'regex du nom de fichier' @('traces dans le code / la memoire')
#  Les traces viennent des projets open source grind-scanner, GprzSS, OpenOcean
#  (licence MIT) et des chemins de classes publics des clients.
#  hex:... = empreinte binaire. -PasMemoire = cherche seulement dans les fichiers.
# =====================================================================
$GS_Sigs = New-Object System.Collections.Generic.List[object]
function S {
    param([string]$Nom, [string]$Type, [string]$Fichier, [string[]]$Motifs = @(), [switch]$PasMemoire)
    $GS_Sigs.Add([pscustomobject]@{ Nom = $Nom; Type = $Type; Fichier = $Fichier; Motifs = $Motifs; Memoire = -not $PasMemoire })
}
# --- Cheats injectables (exe / dll, souvent sur cle USB) ---
S 'Vape Lite' Injection '(?i)vape.?lite' @('Vape Lite', '144.217.241.181')
S 'Vape V4' Injection '(?i)vape' @('vape.gg', 'Vape V4 Launcher', 'Vape V4 Loader', 'Vape4/Launcher', 'vape.gg/app-auth', '.vapeclient', 'Vape421Native', 'cn/gov/vape', 'Failed to find Vape jar', 'Vape Launcher', 'Allows the autoclicker to work within the inventory', 'Enables the use of a different autoclicker randomization', 'How many jitter events should I call per tick', 'hex:52 69 63 68 3E AD 76 C3')
S 'Vape (ancienne version)' Injection '' @('com/sun/jna/z/Main', '74.91.125.194')
S 'Slinky' Injection '(?i)slinky' @('slinky.gg', 'slinkyhook.dll', 'slinky_library.dll')
S 'Doomsday' Injection '(?i)doomsday' @('hex:18 f9 55 95 4e e4 58 64 86 2d 32 98 21 9e 8f 25 b7 36 10 05 4f dd cf 5c 5f e8 c5 d4 c7 92 33 2d d3 67 7d b8 82 68 38 73 86 3c 1a c2 00 30 1b 80', 'hex:43 00 fb 82 21 94 50 23 02 bb f1 c4 9b b8 e4 67 7f ea 03 c2 d7 4c 49 d3 41 3a c6 f9 6b 49 b9 c2 33 ba 48 c8 8c 33 30 33 1d 18 06 79 1c 3b 3e 04', 'hex:39 ff 32 b7 c5 72 17 eb d6 5a 6e 6c cc 14 40 d5 51 58 6d 2b dd c2 35 af ca 67 01 91 ac f9 2a ac c0 51 3d 35 f9 77 f5 a2 ed 3f 20 93 c8 f2 eb ec', 'hex:b2 0b 03 f5 1c d7 46 30 ce 0a 5f 8f 70 a1 b7 f7 9b 73 3c 25 f0 86 f6 dc 23 9f 08 b5 d5 2e 30 2f 60 a8 15 4d f5 00 09 8f 30 28 a0 9f af 82 08 26')
S 'Prestige' Injection '(?i)prestige' @('dev/zprestige', 'prestigeclient.vip', 'filename=prestige.jar', 'Prestige Client theme', 'Rolls this chance on each extended-reach hit', 'Rolls this chance on each Breach swap opportunity', '/injectorNewDownload', 'hex:52 69 63 68 6C 71 F1 AB')
S 'Koid' Injection '(?i)koid' @('www.koid.es', 'koid.es/')
S 'Exodus' Injection '' @('Exodus.codes', 'client-top\x64\Release\top-external.pdb', 'client-top\x64\Release\top-internal.pdb')
S 'Breeze' Injection '' @('breeze.rip', 'breeze.dll')
S 'Lithium Client (cheat)' Injection '(?i)lithium.?client' @('lithiumclient.wtf')
S 'Monolith Lite' Injection '(?i)monolith.?lite' @('Monolith Lite')
S 'Unicorn Client' Injection '(?i)unicorn.?client' @('UNICORN CLIENT')
S 'UwU Client' Injection '(?i)uwu.?client' @('UwU Client')
S 'Drip Lite' Injection '(?i)drip.?(lite|client)' @()
S 'Entropy' Injection '(?i)entropy.?client' @()
S 'Whiteout' Injection '(?i)whiteout' @()
S 'Krypton' Injection '(?i)krypton.?client' @()
S 'Dream Injector' Injection '(?i)dream.?inject' @('dream-injector', 'Gebruiker.EGON\source\repos\Injector') -PasMemoire
S 'Crim' Injection '(?i)\bcrim\b' @('sugma-cheat.pdb', 'Crim v1.01', 'sugma-launcher') -PasMemoire
S 'Skript.gg' Injection '(?i)skript\.gg' @('skript.gg', 'skript.dll') -PasMemoire
S 'TZX' Injection '' @('Projets\TZX\x64\Release\Module.pdb') -PasMemoire
S 'Moon DLL' Injection '' @('StarDLL\x64\Release\MoonDLL.pdb') -PasMemoire
S 'Fox' Injection '' @('Fox v2\x64\Release\Fox.pdb') -PasMemoire
S 'IceTea' Injection '' @('icetea_dx9_final.pdb') -PasMemoire
S 'Kangaroo (crack)' Injection '' @('Cracked by Kangaroo')
S 'Augustus' Client '(?i)augustus' @('nick/AugustusClassLoader')
S 'Rise' Client '(?i)rise.?client' @('com/riseclient', 'riseclient.xyz')
S 'Haru' Client '' @('assets/minecraft/haru/')
S 'Sakura' Client '' @('assets/minecraft/sakura/')
S 'Bape (1.8)' Injection '' @('trumpclientftw_bape')
S 'Drek (1.8)' Injection '' @('dg82fo.pw')
S 'Gucci (1.8)' Injection '' @('G0ttaDipMen.java')
S 'Incognito (1.8)' Injection '' @('czaarek99')
S 'Spooky (1.8)' Injection '' @('bspkrs.IlIIIlIlIllIIlllIllIllIII')
S 'Zuiy (1.8)' Injection '' @('0SO1Lk2KASxzsd')
S 'Vea (1.8)' Injection '' @('/tcpnodelaymod/COM1')
S 'AVIX (1.8)' Injection '' @('/AVIX-Config')
# --- Clients de triche (jar / mod) ---
S 'Meteor Client' Client '(?i)meteor' @('meteordevelopment/meteorclient', 'meteordevelopment.meteorclient', 'meteorclient.com', 'key.meteor-client', 'meteor-client.mixins.json', '"meteor-client"')
S 'Wurst' Client '(?i)wurst' @('net/wurstclient', 'net.wurstclient', 'wurstclient.net')
S 'LiquidBounce' Client '(?i)liquid.?bounce' @('net/ccbluex', 'net.ccbluex', 'liquidbounce.net', 'LiquidChat')
S 'RusherHack' Client '(?i)rusher.?hack' @('org/rusherhack', 'rusherhack.org')
S 'Future' Client '(?i)future.?client' @('net/futureclient', 'futureclient.net')
S 'Impact' Client '(?i)impact.?client' @('net/impactclient', 'impactclient.net')
S 'Aristois' Client '(?i)aristois' @('me/aristois', 'net/aristois', 'aristois.net')
S 'Novoline' Client '(?i)novoline' @('cc/novoline', 'novoline.cc')
S 'Astolfo' Client '(?i)astolfo' @('com/astolfo', 'astolfo.dev')
S 'Konas' Client '(?i)konas' @('client/konas', 'konasclient', 'konas.cc')
S 'KAMI / Lambda' Client '(?i)kami.?blue|lambda.?client' @('me/zeroeightsix/kami', 'wtf/kamiblue', 'com/lambda/client')
S 'BleachHack' Client '(?i)bleach.?hack' @('org/bleachhack', 'bleach/hack')
S 'ThunderHack' Client '(?i)thunder.?hack' @('thunder/hack', 'com/thunderhack', 'thunderhack.cc')
S 'Boze' Client '(?i)boze' @('dev/boze')
S 'OyVey / Phobos' Client '(?i)oyvey|phobos' @('me/alpha432/oyvey')
S 'Earthhack' Client '(?i)earthhack' @('me/earth/earthhack')
S 'Sigma' Client '(?i)sigma.?client' @('sigmaclient.net')
S 'Tenacity' Client '(?i)tenacity' @('tenacity.dev', 'tenacityclient')
S 'Pandaware' Client '(?i)pandaware' @('dev/pandaware', 'pandaware.cc')
S 'MatHax' Client '(?i)mathax' @('me/mathax')
S 'Argon' Client '(?i)argon' @('dev/lvstrng/argon', 'dev.lvstrng.argon', 'wtf/argon', 'argonclient')
S 'Sober Client' Client '(?i)sober.?client' @('dev/sober/', 'soberclient.mixins.json', 'discord.gg/soberclient')
S 'Astral' Client '(?i)astral' @('epstein_house/', 'epstein.client.mixins.json', 'epstein/killaura_circle')
S 'Calcium (DClient)' Client '(?i)calcium|dclient' @('com/dclient/', 'dclient.mixins.json', 'key.dclient.opengui')
S 'Dqrkis' Client '(?i)dqrkis' @('com/target/mod/compat/a/b/d', 'TrilliumSolutions', 'I''m getting SS''ed')
S 'Evhate' Client '(?i)evhate' @('juxxl/evhate')
S 'Grim Client (cheat)' Client '' @('ignoreItemSlowdownInAiStep', 'ignoreSprintHunger')
S 'Marlow' Client '(?i)marlow' @('com/eclipseware/imnotcheatingyouare', 'Marlowwww Client')
S 'Noxx' Client '(?i)noxx' @('com/example/NoxxClient', 'Noxx Client')
S 'Orchard' Client '(?i)orchard' @('$orchard$', 'orchard_subversion', 'orchardclient')
S 'Pulse' Client '(?i)pulse.?client' @('cc/pulse/PulseClient', 'PulseEventBus')
S '22qq (CubesWithoutBorders)' Client '' @('dev/kir/cubeswithoutborders')
S 'Vengeance' Client '(?i)vengeance' @('com/vengeance/vengeanceclient', 'vengeance-client.mixins.json', 'vengeance-auth.vercel.app')
S 'VoilLoader' Client '(?i)voil.?loader' @('lol/lwes/voilloader', 'lol/lwes/voil/')
S 'Water Client' Client '(?i)water.?client' @('COMBAT/Auto Crystal/', 'COMBAT/Hover Totem/', 'COMBAT/Anchor Macro/', 'COMBAT/Double Anchor/')
S 'Xenon' Client '(?i)xenon.?client' @('xenonclient')
S 'Hellion' Client '(?i)hellion' @('hellionclient', 'fun/hellion')
S 'Asteria' Client '(?i)asteria' @('asteriaclient', 'fun/asteria')
S 'x1r Client' Client '(?i)x1r' @('x1rclient')
# --- Autoclickers et macros ---
S 'OP Auto Clicker' Autoclick '(?i)op.?auto.?click' @('OP Auto Clicker') -PasMemoire
S 'GS Auto Clicker' Autoclick '(?i)gs.?auto.?click' @('GS Auto Clicker') -PasMemoire
S 'Speed AutoClicker' Autoclick '(?i)speed.?auto.?click' @() -PasMemoire
S 'Murgee Auto Clicker' Autoclick '(?i)murgee' @() -PasMemoire
S 'Klicker' Autoclick '(?i)klicker' @() -PasMemoire
S 'Sapphire Lite Clicker' Autoclick '(?i)sapphire.?(lite|click)' @('Sapphire LITE Clicker') -PasMemoire
S 'Vroom Clicker' Autoclick '(?i)vroom' @('VROOMCLICKER') -PasMemoire
S 'Dope Clicker' Autoclick '(?i)dope.?click' @('DopeClicker') -PasMemoire
S 'Adidas / Kattinto Clicker' Autoclick '' @('kattinto', 'AdidasClicker') -PasMemoire
S 'PP Clicker' Autoclick '' @('ppclicker') -PasMemoire
S 'b1scoito Clicker' Autoclick '' @('b1scoito') -PasMemoire
S 'Autoclicker (inconnu)' Autoclick '(?i)auto.?click|clicker' @('Autoclicker Delay', 'Set autoclicker toggle key', 'Left mouse clicker', 'Right mouse clicker', 'Jitter force', 'Blockhit chance', 'Hide from OBS', 'Destructed Succesfully') -PasMemoire
S 'Autoclicker Java (JNativeHook)' Macro '(?i)jnativehook' @('JNativeHook')
S 'TinyTask' Macro '(?i)tinytask' @() -PasMemoire
S 'AutoHotkey' Macro '(?i)autohotkey' @() -PasMemoire
S 'Pulover Macro Creator' Macro '(?i)pulover|macro.?creator' @() -PasMemoire
S 'X-Mouse Button Control' Macro '(?i)xmouse' @() -PasMemoire
S 'Jitbit Macro Recorder' Macro '(?i)jitbit' @() -PasMemoire
# --- Nettoyeurs de traces anti-SS ---
S 'String Cleaner' Nettoyeur '(?i)string.?clean|stringless' @('String Cleaner', 'stringlessLogoScanning', 'Cleaner-main\obj\x64\Release') -PasMemoire
S 'Logiciel de nettoyage' Nettoyage '(?i)bleachbit|ccleaner|privazer|eraser' @() -PasMemoire
# --- Outils (pas forcement de la triche, a demander) ---
S 'Cheat Engine' Outil '(?i)cheat.?engine' @('Cheat Engine') -PasMemoire
S 'Process Hacker / System Informer' Outil '(?i)process.?hacker|system.?informer' @() -PasMemoire
S 'Recaf (editeur de jar)' Outil '(?i)recaf' @() -PasMemoire
S 'Clumsy (lag switch)' Outil '(?i)clumsy' @('clumsy-master') -PasMemoire
S 'KeyAuth (protection de cheat payant)' Outil '' @('keyauth.win', 'keyauth.cc') -PasMemoire
# --- Mods interdits (triche) ---
S 'Baritone (bot)' Interdit '(?i)baritone' @('baritone/')
S 'Freecam' Interdit '(?i)freecam' @('net/xolt/freecam')
S 'X-Ray' Interdit '(?i)x-?ray' @()
S 'Seed Cracker' Interdit '(?i)seed.?crack' @('kaptainwutax/seedcracker')
S 'AutoTotem (mod)' Interdit '(?i)auto.?totem' @()
S 'Elytra Fly (mod)' Interdit '(?i)elytra.?fly' @()
S 'Tweakeroo (freecam integre)' Outil '(?i)tweakeroo' @('fi/dy/masa/tweakeroo')

$GS_TypeNiveau = @{ Client = 'ROUGE'; Injection = 'ROUGE'; Autoclick = 'ROUGE'; Nettoyeur = 'ROUGE'; Macro = 'ORANGE'; Outil = 'ORANGE'; Interdit = 'ROUGE'; Nettoyage = 'ORANGE' }
$GS_TypeTexte  = @{ Client = 'client de triche'; Injection = 'cheat injectable (clé USB / injection)'; Autoclick = 'autoclicker'; Nettoyeur = 'nettoyeur de traces anti-SS'; Macro = 'logiciel de macro'; Outil = 'outil à demander au joueur'; Interdit = 'mod interdit (triche)'; Nettoyage = 'logiciel de nettoyage' }

# Generique (cheat pas encore dans la base)
$GS_NomsModules    = 'KillAura', 'TriggerBot', 'AimAssist', 'AimBot', 'AutoClicker', 'CrystalAura', 'AutoCrystal', 'AnchorAura', 'AutoAnchor', 'AutoTotem', 'HoverTotem', 'Scaffold', 'Nuker', 'Reach', 'Velocity', 'AntiKnockback', 'NoFall', 'Flight', 'Criticals', 'XRay', 'SelfDestruct', 'AutoPot', 'ElytraFly', 'ClickGui', 'FastPlace', 'Tracers', 'ShieldDisabler', 'AutoDoubleHand'  # suivis ou non de Module / Hack / Feature
$GS_RegexStructure = '(?i)/modules?/(combat|movement|render|player|misc|world|exploit|ghost)/'
$GS_RegexNom       = '(?i)(cheat|hack|inject|ghost.?client|kill.?aura|trigger.?bot|aim.?assist|self.?destruct|bypass)'
$GS_RegexExec      = '(?i)\.(exe|jar|dll|bat|cmd|ps1|vbs|ahk)$'
$GS_RegexDllOk     = '(?i)(lwjgl|glfw|openal|jemalloc|freetype|harfbuzz|tinyfd|shaderc|spvc|meshoptimizer|jnidispatch|jna|jinput|sqlite|zstd|netty|lz4|discord|nvidia|nvd3d|nvogl|nvldumd|nvapi|nvgpucomp|graphics-hook|obs|steam|gameoverlay|overwolf|rtss|medal|amd|atio|atig|igd|intel|razer|mumble|vulkan|afterburner|nahimic|(opus|rnnoise|speex|lame)4j)'
$GS_RegexJeu       = '(?i)minecraft|fabric|forge|quilt|lunar|feather|badlion|labymod'
$GS_RegexTheseus   = '(?i)\\Temp\\\.tmp\w+\\theseus\.jar$'
$GS_RegexSouris    = '(?i)^(lghub|lghub_agent|razer.*|rzsynapse.*|steelseriesgg|icue|bloody\d*|glorious.*|roccat.*)\.exe$'
$GS_DossierSysteme = '(?i)^[A-Z]:\\(Windows|Program Files|Program Files \(x86\)|ProgramData\\Microsoft)\\|\\WindowsApps\\'
$GS_MemStructure   = @('/modules/combat/', '/module/combat/', '/modules/movement/', '/module/movement/', '/modules/ghost/', '/hacks/combat/', '/features/combat/')
$GS_MemMots        = @('killaura', 'triggerbot', 'aimassist', 'autocrystal', 'crystalaura', 'anchoraura', 'autoanchor', 'autoclicker', 'clickgui', 'selfdestruct', 'hovertotem', 'legittotem', 'autodoublehand', 'shielddisabler')

# =====================================================================
#  Fonctions natives (LECTURE SEULE : aucune ecriture dans un autre programme)
# =====================================================================
$GS_Natif = @'
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

// Cherche beaucoup de motifs d'un coup (ASCII + UTF-16, sans tenir compte des majuscules).
// Methode de Wu-Manber : saute plusieurs octets a la fois quand aucun motif ne peut commencer la.
public class GlowChercheur {
    static readonly byte[] bas = new byte[256];
    static GlowChercheur() { for (int i = 0; i < 256; i++) bas[i] = (byte)((i >= 65 && i <= 90) ? i + 32 : i); }
    readonly byte[][] m; readonly int nb, maxLen, minLen = 32;
    readonly byte[] saut = new byte[65536]; readonly int[][] cand = new int[65536][];

    public GlowChercheur(string[] motifs) {
        nb = motifs.Length; m = new byte[nb * 2][];
        Encoding latin = Encoding.GetEncoding(28591);
        for (int p = 0; p < m.Length; p++) {
            byte[] b = p < nb ? latin.GetBytes(motifs[p]) : Encoding.Unicode.GetBytes(motifs[p - nb]);
            for (int i = 0; i < b.Length; i++) b[i] = bas[b[i]];
            m[p] = b;
            if (b.Length < 2) continue;
            if (b.Length > maxLen) maxLen = b.Length;
            if (b.Length < minLen) minLen = b.Length;
        }
        for (int i = 0; i < saut.Length; i++) saut[i] = (byte)(minLen - 1);
        for (int p = 0; p < m.Length; p++) {
            byte[] b = m[p];
            if (b.Length < 2) continue;
            for (int j = 1; j < minLen; j++) {
                int s = minLen - 1 - j;
                foreach (int x in Casses(b[j - 1])) foreach (int y in Casses(b[j])) {
                    int k = (y << 8) | x; // meme ordre que la lecture directe de 2 octets
                    if (s < saut[k]) saut[k] = (byte)s;
                    if (s == 0) {
                        int[] a = cand[k] ?? new int[0]; Array.Resize(ref a, a.Length + 1); a[a.Length - 1] = p; cand[k] = a;
                    }
                }
            }
        }
    }
    static int[] Casses(byte b) { return b >= 97 && b <= 122 ? new int[] { b, b - 32 } : new int[] { b }; }

    // ou (facultatif) : positions trouvees, par paires (motif, position)
    unsafe void Compter(byte[] buf, int n, int[] res, List<int> ou) {
        int ml = minLen; if (n < ml) return;
        fixed (byte* b = buf) fixed (byte* sauts = saut) fixed (byte* bs = bas) {
            byte* p = b + ml - 1; byte* fin = b + n;
            while (p < fin) {
                int k = *(ushort*)(p - 1); // les 2 derniers octets de la fenetre
                int s = sauts[k];
                if (s != 0) { p += s; continue; }
                byte* deb = p - ml + 1; int[] l = cand[k]; long reste = fin - deb;
                for (int j = 0; j < l.Length; j++) {
                    byte[] mt = m[l[j]];
                    if (mt.Length > reste) continue;
                    int x = 0;
                    while (x < mt.Length && bs[deb[x]] == mt[x]) x++;
                    if (x == mt.Length) { res[l[j] % nb]++; if (ou != null) { ou.Add(l[j] % nb); ou.Add((int)(deb - b)); } }
                }
                p++;
            }
        }
    }

    public int[] Octets(byte[] b, int n, List<int> ou) { int[] r = new int[nb]; Compter(b, n, r, ou); return r; }
    public int[] Texte(string s) { byte[] b = Encoding.UTF8.GetBytes(s ?? ""); return Octets(b, b.Length, null); }

    [ThreadStatic] static byte[] tampon;
    public int[] Fichier(string chemin, long max) {
        int[] r = new int[nb];
        try {
            using (FileStream fs = new FileStream(chemin, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 4096, FileOptions.SequentialScan)) {
                if (fs.Length == 0 || fs.Length > max) return null;
                if (tampon == null) tampon = new byte[4 * 1024 * 1024];
                byte[] buf = tampon;
                int garde = 0;
                while (true) {
                    int n = fs.Read(buf, garde, buf.Length - garde);
                    if (n <= 0) break;
                    int total = garde + n;
                    Compter(buf, total, r, null);
                    garde = Math.Min(maxLen - 1, total);
                    System.Buffer.BlockCopy(buf, total - garde, buf, 0, garde);
                }
            }
        } catch { return null; }
        return r;
    }

    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint a, bool i, int pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] static extern bool ReadProcessMemory(IntPtr h, IntPtr adr, byte[] buf, IntPtr taille, out IntPtr lus);
    [DllImport("kernel32.dll")] static extern IntPtr VirtualQueryEx(IntPtr h, IntPtr adr, out MBI m, IntPtr taille);
    [DllImport("kernel32.dll", EntryPoint = "K32QueryWorkingSetEx")] static extern bool QueryWorkingSetEx(IntPtr h, [In, Out] PageInfo[] v, int taille);
    [StructLayout(LayoutKind.Sequential)]
    struct MBI { public IntPtr BaseAddress; public IntPtr AllocationBase; public uint AllocationProtect; public uint Pad1; public IntPtr RegionSize; public uint State; public uint Protect; public uint Type; public uint Pad2; }
    [StructLayout(LayoutKind.Sequential)]
    struct PageInfo { public IntPtr Adr; public IntPtr Attr; }

    // Lecture seule de la memoire d'un programme (droits demandes : lire + infos).
    // Dans les gros blocs (memoire Java reservee), on lit seulement les pages vraiment en RAM : lire les autres
    // obligerait Windows a les creer ou a les recharger du disque, ce qui ferait lagger le jeu pour rien.
    [ThreadStatic] static PageInfo[] pagesFil;
    public int[] Memoire(int pid, long maxOctets, int maxSecondes, out long lus, out string erreur) {
        lus = 0; erreur = null;
        IntPtr h = OpenProcess(0x0410, false, pid);
        if (h == IntPtr.Zero) { erreur = "acces refuse (lancer en administrateur)"; return null; }
        const int PAGE = 4096, BLOC = 4 * 1024 * 1024;
        int[] total = new int[nb]; long luTotal = 0;
        try {
            List<long> blocs = new List<long>(); // adresse, taille (negative = gros bloc : pages en RAM seulement)
            long adr = 0;
            while (true) {
                MBI z;
                if (VirtualQueryEx(h, new IntPtr(adr), out z, new IntPtr(Marshal.SizeOf(typeof(MBI)))) == IntPtr.Zero) break;
                long debut = z.BaseAddress.ToInt64(), taille = z.RegionSize.ToInt64();
                if (taille <= 0) break;
                if (z.State == 0x1000 && z.Protect != 0 && (z.Protect & 0x101) == 0)
                    for (long off = 0; off < taille; off += BLOC) { long n = Math.Min(BLOC, taille - off); blocs.Add(debut + off); blocs.Add(taille > 64L * 1024 * 1024 ? -n : n); }
                adr = debut + taille;
            }
            int tailleInfo = Marshal.SizeOf(typeof(PageInfo));
            int restants = GlowLot.Partager(blocs.Count / 2, maxSecondes * 1000, false, delegate (int i) {
                if (Interlocked.Read(ref luTotal) >= maxOctets) return;
                if (tampon == null || tampon.Length < BLOC) tampon = new byte[BLOC];
                if (pagesFil == null) pagesFil = new PageInfo[BLOC / PAGE];
                byte[] buf = tampon; PageInfo[] pages = pagesFil; int[] r = new int[nb]; long lu = 0;
                long a = blocs[2 * i]; bool gros = blocs[2 * i + 1] < 0; int len = (int)Math.Abs(blocs[2 * i + 1]), np = (len + PAGE - 1) / PAGE;
                if (gros) {
                    for (int k = 0; k < np; k++) { pages[k].Adr = new IntPtr(a + (long)k * PAGE); pages[k].Attr = IntPtr.Zero; }
                    if (!QueryWorkingSetEx(h, pages, np * tailleInfo)) gros = false;
                }
                if (!gros) lu = Lire(h, a, buf, len, r);
                else {
                    int d = -1;
                    for (int k = 0; k <= np; k++) {
                        bool presente = k < np && (pages[k].Attr.ToInt64() & 1) != 0;
                        if (presente && d < 0) d = k;
                        if (!presente && d >= 0) { lu += Lire(h, a + (long)d * PAGE, buf, Math.Min((k - d) * PAGE, len - d * PAGE), r); d = -1; }
                    }
                }
                Interlocked.Add(ref luTotal, lu);
                for (int k = 0; k < nb; k++) if (r[k] != 0) Interlocked.Add(ref total[k], r[k]);
            });
            lus = Interlocked.Read(ref luTotal);
            if (restants > 0) erreur = "temps limite atteint"; else if (lus >= maxOctets) erreur = "taille limite atteinte";
        } finally { CloseHandle(h); }
        return total;
    }
    int Lire(IntPtr h, long adr, byte[] buf, int len, int[] r) {
        IntPtr got;
        if (!ReadProcessMemory(h, new IntPtr(adr), buf, new IntPtr(len), out got)) return 0;
        int n = got.ToInt32(); Compter(buf, n, r, null); return n;
    }
}

// Resultat de l'analyse d'un jar (noms de classes + fichiers de config, sans l'executer)
public class GlowJar {
    public int Classes, Obf, Structure, Doomsday; public bool Meta, Agent, ImGui, Illisible;
    public string ModId, Sha1; public string[] Modules; public int[] Compteurs;
}
// Traces trouvees dans un log du jeu (hors chat) : compteurs par motif + premiere ligne de chaque motif
public class GlowLog { public string Chemin; public int[] Compteurs; public string[] Lignes; public string[] Touches; public string[] Comptes; }

// Analyse de fichiers par lots, sur quelques fils a basse priorite. Chaque fichier n'est lu qu'une fois (resultats gardes).
public static class GlowLot {
    static GlowChercheur ch, chTouches; static Regex rxStructure, rxExclu, rxTouche;
    static HashSet<string> nomsModules; // KillAura, TriggerBot... (noms de classes typiques des cheats)
    static readonly ConcurrentDictionary<string, GlowJar> jars = new ConcurrentDictionary<string, GlowJar>(StringComparer.OrdinalIgnoreCase);
    static readonly ConcurrentDictionary<string, GlowJar> parSha = new ConcurrentDictionary<string, GlowJar>();
    static readonly ConcurrentDictionary<string, int[]> octets = new ConcurrentDictionary<string, int[]>(StringComparer.OrdinalIgnoreCase);
    static readonly ConcurrentDictionary<string, bool> signes = new ConcurrentDictionary<string, bool>(StringComparer.OrdinalIgnoreCase);
    static readonly int[] rien = new int[0];
    public static int Faits, Total; // avancement du lot en cours (affiche dans la fenetre)
    public static bool Rien(int[] c) { if (c != null) for (int i = 0; i < c.Length; i++) if (c[i] > 0) return false; return true; }
    public static int Nuage; // fichiers seulement dans le cloud (OneDrive) : pas lus, sinon Windows les telechargerait

    public static void Configurer(GlowChercheur c, string[] modules, string structure, string exclu, string touche, string[] motsTouche) {
        ch = c;
        RegexOptions o = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;
        nomsModules = new HashSet<string>(modules, StringComparer.OrdinalIgnoreCase); rxStructure = new Regex(structure, o | RegexOptions.Compiled);
        rxExclu = new Regex(exclu, o); rxTouche = new Regex(touche, o); chTouches = new GlowChercheur(motsTouche);
    }

    // Lance "travail" sur chaque element, sur quelques fils a basse priorite. Renvoie le nombre d'elements non faits (temps limite).
    public static int Partager(int nb, int maxMs, bool afficher, Action<int> travail) {
        if (nb == 0) return 0;
        int suivant = -1, faits = 0; if (afficher) { Faits = 0; Total = nb; }
        Stopwatch chrono = Stopwatch.StartNew();
        int fils = Math.Min(nb, Math.Max(2, Math.Min(6, Environment.ProcessorCount / 2)));
        Thread[] t = new Thread[fils];
        for (int f = 0; f < fils; f++) {
            t[f] = new Thread(delegate () {
                while (chrono.ElapsedMilliseconds < maxMs) {
                    int i = Interlocked.Increment(ref suivant);
                    if (i >= nb) return;
                    try { travail(i); } catch { }
                    int f2 = Interlocked.Increment(ref faits); if (afficher) Faits = f2;
                }
            });
            t[f].IsBackground = true; t[f].Priority = ThreadPriority.BelowNormal; t[f].Start();
        }
        // un fichier bloque (disque reseau, cle qui rame) ne doit pas bloquer le scan : on n'attend pas indefiniment
        for (int f = 0; f < fils; f++) t[f].Join((int)Math.Max(1, maxMs + 5000 - chrono.ElapsedMilliseconds));
        Total = 0;
        return nb - Math.Min(nb, Thread.VolatileRead(ref faits));
    }

    static bool EstJar(string c) { return c.EndsWith(".jar", StringComparison.OrdinalIgnoreCase) || c.EndsWith(".zip", StringComparison.OrdinalIgnoreCase) || c.EndsWith(".jar.disabled", StringComparison.OrdinalIgnoreCase); }
    static bool DansLeNuage(string c) {
        try { if (((int)File.GetAttributes(c) & (0x1000 | 0x40000 | 0x400000)) == 0) return false; } catch { return false; }
        Interlocked.Increment(ref Nuage); return true;
    }

    // Prepare un lot (jars : classes + config ; autres : traces de cheats). Renvoie le nombre de fichiers non faits.
    public static int Preparer(string[] chemins, bool sha, int maxMs) {
        return Partager(chemins.Length, maxMs, true, delegate (int i) { if (EstJar(chemins[i])) Jar(chemins[i], sha); else Octets(chemins[i]); });
    }
    public static bool Pret(string c) { return EstJar(c) ? jars.ContainsKey(c) : octets.ContainsKey(c); }
    public static void Oublier() { octets.Clear(); jars.Clear(); parSha.Clear(); signes.Clear(); }

    public static int[] Octets(string c) {
        int[] r;
        if (!octets.TryGetValue(c, out r)) { r = DansLeNuage(c) ? rien : (ch.Fichier(c, 80L * 1024 * 1024) ?? rien); octets[c] = r; }
        return r.Length == 0 ? null : r;
    }

    public static GlowJar Jar(string c, bool sha) {
        GlowJar j;
        if (jars.TryGetValue(c, out j) && (!sha || j.Sha1 != null)) return j;
        j = new GlowJar(); HashSet<string> modules = new HashSet<string>(StringComparer.OrdinalIgnoreCase); StringBuilder noms = new StringBuilder();
        if (!DansLeNuage(c)) {
            try {
                using (FileStream fs = new FileStream(c, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 65536)) {
                    if (sha) {
                        using (SHA1 s = SHA1.Create()) j.Sha1 = BitConverter.ToString(s.ComputeHash(fs)).Replace("-", "").ToLowerInvariant();
                        GlowJar deja; if (parSha.TryGetValue(j.Sha1, out deja)) { jars[c] = deja; return deja; } // meme mod dans un autre profil
                        fs.Position = 0;
                    }
                    using (ZipArchive z = new ZipArchive(fs, ZipArchiveMode.Read, true)) Entrees(z, j, modules, noms, 0);
                }
            } catch { j.Illisible = j.Classes == 0 && noms.Length == 0; }
        }
        j.Modules = new string[modules.Count]; modules.CopyTo(j.Modules);
        j.Compteurs = ch.Texte(noms.ToString());
        jars[c] = j; if (j.Sha1 != null) parSha[j.Sha1] = j;
        return j;
    }

    static readonly Regex rxConfig = new Regex(@"^(fabric\.mod\.json|quilt\.mod\.json|META-INF/MANIFEST\.MF|META-INF/(neoforge\.)?mods\.toml|mcmod\.info|[^/]*mixins?[^/]*\.json)$", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    static readonly Regex rxDoomsday = new Regex(@"^net/java/[a-z]\.class$", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    static readonly Regex rxAgent = new Regex(@"^(Premain-Class|Agent-Class|Launcher-Agent-Class):", RegexOptions.IgnoreCase | RegexOptions.Multiline);
    static readonly string[] finsModules = { "", "Module", "Hack", "Feature" };
    static void Entrees(ZipArchive z, GlowJar j, HashSet<string> modules, StringBuilder noms, int prof) {
        foreach (ZipArchiveEntry e in z.Entries) {
            string n = e.FullName;
            noms.Append(n).Append('\n');
            if (n.EndsWith(".class", StringComparison.Ordinal)) {
                j.Classes++;
                int d = n.LastIndexOf('/') + 1, f = n.IndexOf('$', d); if (f < 0) f = n.Length - 6;
                if (f - d <= 2) j.Obf++;
                string simple = n.Substring(d, f - d);
                foreach (string fin in finsModules)
                    if (simple.EndsWith(fin, StringComparison.OrdinalIgnoreCase) && nomsModules.Contains(simple.Substring(0, simple.Length - fin.Length))) { modules.Add(simple.Substring(0, simple.Length - fin.Length)); break; }
                if (n.IndexOf("/module", StringComparison.OrdinalIgnoreCase) >= 0 && rxStructure.IsMatch(n)) j.Structure++;
                if (n.StartsWith("net/java/", StringComparison.OrdinalIgnoreCase) && rxDoomsday.IsMatch(n)) j.Doomsday++;
                continue;
            }
            if (prof != 0) continue;
            try {
                if (e.Length < 300 * 1024 && rxConfig.IsMatch(n)) {
                    string txt; using (StreamReader r = new StreamReader(e.Open())) txt = r.ReadToEnd();
                    noms.Append(txt).Append('\n');
                    string bas = n.ToLowerInvariant();
                    if (bas.EndsWith(".mod.json") || bas.EndsWith("mods.toml") || bas.EndsWith("mcmod.info")) j.Meta = true;
                    if (bas == "fabric.mod.json") { Match m = Regex.Match(txt, "\"id\"\\s*:\\s*\"([^\"]+)\"", RegexOptions.IgnoreCase); if (m.Success) j.ModId = m.Groups[1].Value; }
                    if (bas.EndsWith("mods.toml") && j.ModId == null) { Match m = Regex.Match(txt, "modId\\s*=\\s*\"([^\"]+)\"", RegexOptions.IgnoreCase); if (m.Success) j.ModId = m.Groups[1].Value; }
                    if (bas.EndsWith("manifest.mf") && rxAgent.IsMatch(txt)) j.Agent = true;
                } else if (n.EndsWith(".jar", StringComparison.Ordinal)) {
                    if (n.IndexOf("imgui", StringComparison.OrdinalIgnoreCase) >= 0) j.ImGui = true;
                    if (e.Length > 150L * 1024 * 1024) continue;
                    using (MemoryStream ms = new MemoryStream((int)e.Length)) {
                        using (Stream s = e.Open()) s.CopyTo(ms);
                        ms.Position = 0;
                        using (ZipArchive sub = new ZipArchive(ms, ZipArchiveMode.Read)) Entrees(sub, j, modules, noms, 1);
                    }
                }
            } catch { }
        }
    }

    // Fichiers d'un dossier dont le nom correspond a "motif" ("chemin:..." = cherche dans le chemin complet). Un dossier absent renvoie simplement une liste vide.
    // (Get-ChildItem -Recurse sur un dossier absent fouille TOUT le dossier parent : c'est ce qui bloquait le scan.)
    public static FileInfo[] Lister(string racine, int prof, string motif, int maxMs, int maxFichiers) {
        List<FileInfo> res = new List<FileInfo>();
        if (string.IsNullOrEmpty(racine) || !Directory.Exists(racine)) return res.ToArray();
        bool complet = motif.StartsWith("chemin:"); if (complet) motif = motif.Substring(7);
        Regex rx = new Regex(motif, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        Stopwatch chrono = Stopwatch.StartNew();
        Queue<KeyValuePair<DirectoryInfo, int>> file = new Queue<KeyValuePair<DirectoryInfo, int>>();
        file.Enqueue(new KeyValuePair<DirectoryInfo, int>(new DirectoryInfo(racine), 0));
        while (file.Count > 0) {
            KeyValuePair<DirectoryInfo, int> d = file.Dequeue();
            try {
                foreach (FileSystemInfo x in d.Key.EnumerateFileSystemInfos()) {
                    if (chrono.ElapsedMilliseconds > maxMs || res.Count >= maxFichiers) { Incomplet = racine; return res.ToArray(); }
                    DirectoryInfo sd = x as DirectoryInfo;
                    if (sd != null) { if (d.Value < prof) file.Enqueue(new KeyValuePair<DirectoryInfo, int>(sd, d.Value + 1)); }
                    else if (rx.IsMatch(complet ? x.FullName : x.Name)) res.Add((FileInfo)x);
                }
            } catch { }
        }
        return res.ToArray();
    }
    public static string Incomplet; // dernier dossier trop gros pour etre liste en entier

    // Logs du jeu : traces de cheats, sauf dans les lignes "exclues" (chat, mods anti-sondes comme OpSec)
    public static GlowLog[] Logs(string[] chemins, bool seulementComptes, int maxMs) {
        GlowLog[] res = new GlowLog[chemins.Length];
        Partager(chemins.Length, maxMs, true, delegate (int i) {
            GlowLog l = new GlowLog(); l.Chemin = chemins[i];
            byte[] b = LireLog(chemins[i], seulementComptes ? 64 * 1024 : 20 * 1024 * 1024);
            HashSet<string> comptes = new HashSet<string>();
            foreach (Match m in Regex.Matches(Encoding.UTF8.GetString(b, 0, Math.Min(b.Length, 64 * 1024)), @"Setting user: (\w{3,16})")) comptes.Add(m.Groups[1].Value);
            l.Comptes = new string[comptes.Count]; comptes.CopyTo(l.Comptes);
            if (!seulementComptes) {
                List<int> ou = new List<int>();
                l.Compteurs = ch.Octets(b, b.Length, ou); l.Lignes = new string[l.Compteurs.Length];
                Array.Clear(l.Compteurs, 0, l.Compteurs.Length);
                for (int k = 0; k < ou.Count; k += 2) {
                    string ligne = Ligne(b, ou[k + 1]);
                    if (rxExclu.IsMatch(ligne)) continue;
                    l.Compteurs[ou[k]]++; if (l.Lignes[ou[k]] == null) l.Lignes[ou[k]] = ligne.Length > 220 ? ligne.Substring(0, 220) : ligne;
                }
                ou.Clear(); chTouches.Octets(b, b.Length, ou);
                SortedSet<string> touches = new SortedSet<string>();
                for (int k = 0; k < ou.Count; k += 2) {
                    string ligne = Ligne(b, ou[k + 1]);
                    if (!rxExclu.IsMatch(ligne)) foreach (Match m in rxTouche.Matches(ligne)) touches.Add(m.Value);
                }
                l.Touches = new string[touches.Count]; touches.CopyTo(l.Touches);
            }
            res[i] = l;
        });
        return res;
    }
    static string Ligne(byte[] b, int p) {
        int d = p, f = p;
        while (d > 0 && b[d - 1] != 10 && p - d < 4000) d--;
        while (f < b.Length && b[f] != 10 && b[f] != 13 && f - p < 4000) f++;
        return Encoding.UTF8.GetString(b, d, f - d).Trim();
    }
    static byte[] LireLog(string c, int max) {
        try {
            using (FileStream fs = new FileStream(c, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 65536))
            using (Stream s = c.EndsWith(".gz", StringComparison.OrdinalIgnoreCase) ? new GZipStream(fs, CompressionMode.Decompress) : (Stream)fs)
            using (MemoryStream ms = new MemoryStream()) {
                byte[] t = new byte[65536]; int n;
                while (ms.Length < max && (n = s.Read(t, 0, (int)Math.Min(t.Length, max - ms.Length))) > 0) ms.Write(t, 0, n);
                return ms.ToArray();
            }
        } catch { return new byte[0]; }
    }

    // Sites d'ou viennent les fichiers telecharges (note par Windows dans Zone.Identifier) : null, ou "site1|site2"
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFile(string nom, uint acces, uint partage, IntPtr secu, uint dispo, uint flags, IntPtr modele);
    public static string[] Origines(string[] chemins, int maxMs) {
        string[] res = new string[chemins.Length];
        Partager(chemins.Length, maxMs, true, delegate (int i) {
            using (Microsoft.Win32.SafeHandles.SafeFileHandle h = CreateFile(chemins[i] + ":Zone.Identifier", 0x80000000, 7, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
                if (h.IsInvalid) return;
                using (StreamReader r = new StreamReader(new FileStream(h, FileAccess.Read))) {
                    List<string> l = new List<string>();
                    foreach (Match m in Regex.Matches(r.ReadToEnd(), @"^(HostUrl|ReferrerUrl)=[a-z]+://([^/:?\r\n]+)", RegexOptions.Multiline | RegexOptions.IgnoreCase)) l.Add(m.Groups[2].Value.ToLowerInvariant());
                    res[i] = string.Join("|", l.ToArray());
                }
            }
        });
        return res;
    }

    // Signature numerique valide ? (WinVerifyTrust, sans appel Internet). Faux = a reverifier par Get-AuthenticodeSignature.
    [StructLayout(LayoutKind.Sequential)] struct TrustFile { public uint cb; [MarshalAs(UnmanagedType.LPWStr)] public string chemin; public IntPtr h; public IntPtr sujet; }
    [StructLayout(LayoutKind.Sequential)] struct TrustData { public uint cb; public IntPtr a, b; public uint ui, revoc, union; public IntPtr fichier; public uint etat; public IntPtr hEtat, url; public uint flags, contexte; public IntPtr sigs; }
    [DllImport("wintrust.dll")] static extern int WinVerifyTrust(IntPtr hwnd, ref Guid action, ref TrustData d);
    public static bool Signe(string c) {
        bool ok;
        if (signes.TryGetValue(c, out ok)) return ok;
        TrustFile f = new TrustFile(); f.cb = (uint)Marshal.SizeOf(typeof(TrustFile)); f.chemin = c;
        IntPtr pf = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(TrustFile)));
        Marshal.StructureToPtr(f, pf, false);
        try {
            TrustData d = new TrustData(); d.cb = (uint)Marshal.SizeOf(typeof(TrustData)); d.ui = 2; d.union = 1; d.fichier = pf; d.flags = 0x1010;
            Guid g = new Guid("00AAC56B-CD44-11d0-8CC2-00C04FC295EE");
            ok = WinVerifyTrust(new IntPtr(-1), ref g, ref d) == 0;
        } finally { Marshal.DestroyStructure(pf, typeof(TrustFile)); Marshal.FreeHGlobal(pf); }
        signes[c] = ok; return ok;
    }
    public static void Signer(string[] chemins, int maxMs) { Partager(chemins.Length, maxMs, true, delegate (int i) { Signe(chemins[i]); }); }
}

public static class GlowNatif {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern uint QueryDosDevice(string nom, StringBuilder sb, int max);
    [DllImport("kernel32.dll")] static extern IntPtr OpenThread(uint a, bool i, uint tid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("ntdll.dll")] static extern int NtQueryInformationThread(IntPtr h, int cls, out IntPtr info, int taille, IntPtr ret);
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool GetWindowDisplayAffinity(IntPtr h, out uint a);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder sb, int max);

    public static string DosDevice(string lettre) { StringBuilder sb = new StringBuilder(1024); return QueryDosDevice(lettre, sb, 1024) > 0 ? sb.ToString() : null; }

    // Adresse de depart d'un thread (-1 si illisible)
    public static long DebutThread(uint tid) {
        IntPtr h = OpenThread(0x0040, false, tid);
        if (h == IntPtr.Zero) return -1;
        try { IntPtr a; return NtQueryInformationThread(h, 9, out a, IntPtr.Size, IntPtr.Zero) == 0 ? a.ToInt64() : -1; }
        finally { CloseHandle(h); }
    }

    // Fenetres exclues des captures d'ecran (stream-proof) : "pid|affinite|visible|titre"
    public static string[] FenetresCachees() {
        List<string> l = new List<string>();
        EnumWindows(delegate (IntPtr h, IntPtr p) {
            uint a;
            if (GetWindowDisplayAffinity(h, out a) && a != 0) {
                uint pid; GetWindowThreadProcessId(h, out pid);
                StringBuilder sb = new StringBuilder(256); GetWindowText(h, sb, 256);
                l.Add(pid + "|" + a + "|" + (IsWindowVisible(h) ? 1 : 0) + "|" + sb.ToString());
            }
            return true;
        }, IntPtr.Zero);
        return l.ToArray();
    }
}

// Disques et cles USB, traces de fichiers supprimes (LECTURE SEULE) : journal du disque NTFS et Prefetch de Windows
public static class GlowDisque {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern IntPtr CreateFile(string nom, uint acces, uint partage, IntPtr secu, uint dispo, uint flags, IntPtr modele);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool DeviceIoControl(IntPtr h, uint code, byte[] entree, int tEntree, byte[] sortie, int tSortie, out int lus, IntPtr ov);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("ntdll.dll")] static extern uint RtlGetCompressionWorkSpaceSize(ushort format, out uint tailleTravail, out uint tailleFragment);
    [DllImport("ntdll.dll")] static extern uint RtlDecompressBufferEx(ushort format, byte[] sortie, uint tSortie, byte[] entree, uint tEntree, out uint tFinal, byte[] travail);

    // Disques branches : "C:|bus|modele" (bus 7 = USB, 14 / 15 = disque virtuel). Aucun droit special demande.
    public static string[] Disques() {
        List<string> res = new List<string>();
        foreach (DriveInfo d in DriveInfo.GetDrives()) {
            if (d.DriveType != DriveType.Fixed && d.DriveType != DriveType.Removable) continue;
            string lettre = d.Name.Substring(0, 2); int bus = d.DriveType == DriveType.Removable ? 7 : 0; string modele = "";
            IntPtr h = CreateFile(@"\\.\" + lettre, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
            if (h != new IntPtr(-1)) {
                byte[] s = new byte[1024]; int lus;
                if (DeviceIoControl(h, 0x002D1400, new byte[12], 12, s, s.Length, out lus, IntPtr.Zero) && lus >= 32) {
                    int b = BitConverter.ToInt32(s, 28); if (b == 7 || bus != 7) bus = b;
                    modele = (Chaine(s, 12) + " " + Chaine(s, 16)).Trim();
                }
                CloseHandle(h);
            }
            res.Add(lettre.ToUpperInvariant() + "|" + bus + "|" + modele);
        }
        return res.ToArray();
    }
    static string Chaine(byte[] s, int champ) {
        int o = BitConverter.ToInt32(s, champ), f = o; if (o <= 0 || o >= s.Length) return "";
        while (f < s.Length && s[f] != 0) f++;
        return Encoding.ASCII.GetString(s, o, f - o).Trim();
    }

    // Dates de branchement / debranchement d'un appareil connu de Windows (meme debranche) : [branche, debranche] en FILETIME
    [StructLayout(LayoutKind.Sequential)] struct Cle { public Guid g; public uint pid; }
    [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)] static extern int CM_Locate_DevNodeW(out uint dn, string id, uint flags);
    [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)] static extern int CM_Get_DevNode_PropertyW(uint dn, ref Cle k, out uint type, byte[] buf, ref uint taille, uint flags);
    public static long[] DatesAppareil(string id) {
        long[] r = new long[2]; uint dn;
        if (CM_Locate_DevNodeW(out dn, id, 1) != 0) return r;
        for (uint i = 0; i < 2; i++) {
            Cle k = new Cle(); k.g = new Guid("83da6326-97a6-4088-9453-a1923f573b29"); k.pid = 102 + i;
            byte[] b = new byte[8]; uint t = 8, type;
            if (CM_Get_DevNode_PropertyW(dn, ref k, out type, b, ref t, 0) == 0 && t == 8) r[i] = BitConverter.ToInt64(b, 0);
        }
        return r;
    }

    // Journal USN du lecteur (ex. "C:") : fichiers supprimes ou renommes depuis "depuis" (FILETIME) dont le nom
    // correspond a "motif". Lignes "supprime|filetime|nom|" ou "renomme|filetime|nouveau|ancien".
    // "creation" = date (FILETIME) de creation du journal : un journal tout neuf = journal efface.
    public static string[] JournalUsn(string lettre, long depuis, string motif, int maxSecondes, out long creation, out string erreur) {
        creation = 0; erreur = null;
        List<string> res = new List<string>();
        IntPtr h = CreateFile(@"\\.\" + lettre, 0x80000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
        if (h == new IntPtr(-1)) { erreur = "acces refuse (administrateur requis)"; return null; }
        try {
            byte[] info = new byte[64]; int lus;
            if (!DeviceIoControl(h, 0x000900f4, null, 0, info, info.Length, out lus, IntPtr.Zero)) { erreur = "pas de journal sur ce lecteur"; return null; }
            ulong id = BitConverter.ToUInt64(info, 0);
            long usn = BitConverter.ToInt64(info, 8), fin = BitConverter.ToInt64(info, 16);
            creation = (long)id;
            Regex rx = new Regex(motif, RegexOptions.IgnoreCase);
            Dictionary<ulong, string> anciens = new Dictionary<ulong, string>();
            byte[] entree = new byte[40], buf = new byte[1 << 20];
            System.Buffer.BlockCopy(BitConverter.GetBytes(0xFFFFFFFFu), 0, entree, 8, 4);
            System.Buffer.BlockCopy(BitConverter.GetBytes(id), 0, entree, 32, 8);
            Stopwatch chrono = Stopwatch.StartNew();
            while (usn < fin) {
                if (chrono.Elapsed.TotalSeconds > maxSecondes) { erreur = "temps limite atteint (journal lu en partie)"; break; }
                System.Buffer.BlockCopy(BitConverter.GetBytes(usn), 0, entree, 0, 8);
                if (!DeviceIoControl(h, 0x000900bb, entree, entree.Length, buf, buf.Length, out lus, IntPtr.Zero) || lus <= 8) break;
                long suivant = BitConverter.ToInt64(buf, 0);
                for (int off = 8; off + 60 <= lus; ) {
                    int len = BitConverter.ToInt32(buf, off);
                    if (len <= 0) break;
                    uint raison = BitConverter.ToUInt32(buf, off + 40);
                    // 0x200 = supprime, 0x1000 / 0x2000 = ancien / nouveau nom d'un fichier renomme
                    if ((raison & 0x3200) != 0 && BitConverter.ToUInt16(buf, off + 4) == 2) {
                        long ts = BitConverter.ToInt64(buf, off + 32);
                        if (ts >= depuis) {
                            ulong frn = BitConverter.ToUInt64(buf, off + 8);
                            string nom = Encoding.Unicode.GetString(buf, off + BitConverter.ToUInt16(buf, off + 58), BitConverter.ToUInt16(buf, off + 56));
                            bool ok = rx.IsMatch(nom);
                            string ancien;
                            if ((raison & 0x1000) != 0 && ok) anciens[frn] = nom;
                            if ((raison & 0x2000) != 0 && anciens.TryGetValue(frn, out ancien)) {
                                if (ancien != nom) res.Add("renomme|" + ts + "|" + nom + "|" + ancien);
                                anciens.Remove(frn);
                            }
                            if ((raison & 0x200) != 0 && ok) res.Add("supprime|" + ts + "|" + nom + "|");
                        }
                    }
                    off += len;
                }
                if (suivant <= usn) break;
                usn = suivant;
            }
        } finally { CloseHandle(h); }
        return res.ToArray();
    }

    // Chemins utiles d'un fichier Prefetch (.pf) : le programme lance (exe) et, pour Java, les .dll / .jar charges au demarrage.
    public static string[] Prefetch(string chemin, string exe, bool java) {
        byte[] d = File.ReadAllBytes(chemin);
        if (d.Length > 8 && d[0] == 'M' && d[1] == 'A' && d[2] == 'M') { // compresse (Windows 10 / 11)
            uint taille = BitConverter.ToUInt32(d, 4), tt, tf, tfinal;
            if (taille > 64 * 1024 * 1024 || RtlGetCompressionWorkSpaceSize(4, out tt, out tf) != 0) return null;
            byte[] src = new byte[d.Length - 8], sortie = new byte[taille];
            System.Buffer.BlockCopy(d, 8, src, 0, src.Length);
            if (RtlDecompressBufferEx(4, sortie, taille, src, (uint)src.Length, out tfinal, new byte[tt]) != 0) return null;
            d = sortie;
        }
        if (d.Length < 0x70 || d[4] != 'S' || d[5] != 'C' || d[6] != 'C' || d[7] != 'A') return null;
        uint off = BitConverter.ToUInt32(d, 0x64), lg = BitConverter.ToUInt32(d, 0x68);
        if (off == 0 || off + lg > d.Length) return null;
        List<string> res = new List<string>();
        foreach (string c in Encoding.Unicode.GetString(d, (int)off, (int)lg).Split('\0'))
            if (c.EndsWith("\\" + exe, StringComparison.OrdinalIgnoreCase) || (java && (c.EndsWith(".DLL", StringComparison.OrdinalIgnoreCase) || c.EndsWith(".JAR", StringComparison.OrdinalIgnoreCase)))) res.Add(c);
        return res.ToArray();
    }
}
'@
if (-not ('GlowLot' -as [type])) {
    $opt = New-Object CodeDom.Compiler.CompilerParameters
    $opt.ReferencedAssemblies.AddRange([string[]]@('System.dll', 'System.Core.dll', 'System.IO.Compression.dll'))
    $opt.CompilerOptions = '/optimize+ /unsafe'; $opt.GenerateInMemory = $true # sans optimisation, la recherche est 5 fois plus lente
    Add-Type -TypeDefinition $GS_Natif -CompilerParameters $opt
}

# ---------- Index des motifs ----------
function Convert-Motif([string]$m) {
    if ($m -notlike 'hex:*') { return $m }
    -join ($m.Substring(4) -split '\s+' | Where-Object { $_ } | ForEach-Object { [char][Convert]::ToByte($_, 16) })
}
$GS_MotifsTout = New-Object System.Collections.Generic.List[string]; $GS_InfosTout = New-Object System.Collections.Generic.List[object]
$GS_MotifsJeu  = New-Object System.Collections.Generic.List[string]; $GS_InfosJeu  = New-Object System.Collections.Generic.List[object]
foreach ($s in $GS_Sigs) {
    foreach ($m in $s.Motifs) {
        $v = Convert-Motif $m
        $GS_MotifsTout.Add($v); $GS_InfosTout.Add([pscustomobject]@{ Genre = 'sig'; Sig = $s })
        # les noms de touches (key.xxx) peuvent etre en memoire parce que le serveur les sonde : pas une preuve
        if ($s.Memoire -and $m -notlike 'key.*' -and $m -notlike '"*') { $GS_MotifsJeu.Add($v); $GS_InfosJeu.Add([pscustomobject]@{ Genre = 'sig'; Sig = $s }) }
    }
}
foreach ($w in $GS_MemStructure) { $GS_MotifsJeu.Add($w); $GS_InfosJeu.Add([pscustomobject]@{ Genre = 'struct'; Sig = $null }) }
foreach ($w in $GS_MemMots) { $GS_MotifsJeu.Add($w); $GS_InfosJeu.Add([pscustomobject]@{ Genre = 'mot'; Sig = $null }) }
# Sites des cheats (tires des traces de la base) : pour reconnaitre d'ou vient un fichier telecharge
$GS_Domaines = @{}
foreach ($s in $GS_Sigs) {
    foreach ($m in $s.Motifs) {
        if ($m -match '^(?:www\.|online\.|api\.)?((?:[a-z0-9-]+\.)+(?:gg|vip|es|rip|wtf|com|net|org|cc|dev|xyz|club|lol|win|pw|codes))(?:[/:]|$)' -and $Matches[1] -notmatch '^(discord\.gg|github\.com)$') { $GS_Domaines[$Matches[1].ToLower()] = $s }
    }
}
$GS_ChTout = [GlowChercheur]::new([string[]]$GS_MotifsTout)
$GS_ChJeu  = [GlowChercheur]::new([string[]]$GS_MotifsJeu)
# Un seul gros motif pour tous les noms de cheats : 100 fois plus rapide que de les essayer un par un sur chaque fichier
$GS_RxNoms = [regex]::new((($GS_Sigs | Where-Object Fichier | ForEach-Object { '(?:' + ($_.Fichier -replace '^\(\?i\)', '') + ')' }) -join '|'), 'IgnoreCase, CultureInvariant, Compiled')
$GS_RegexTouche = 'key\.[\w-]+\.(killaura|kill_aura|triggerbot|trigger_bot|aimassist|aim_assist|autoclicker|auto_clicker|autocrystal|auto_crystal|autototem|auto_totem|clickgui|click_gui|selfdestruct)'
# Lignes de log qui CITENT un cheat sans prouver qu'il est installe : le chat, et les mods anti-sondes (OpSec...)
# qui notent les touches "key.meteor-client..." que le SERVEUR teste.
$GS_RegexExclu  = "\[CHAT\]|opsec|\[translation:|\[keybind:|translation.?(exploit|probe|guard|protect)|sign.?(exploit|translation)|'key\.[^']+'\s*->"
[GlowLot]::Configurer($GS_ChTout, [string[]]$GS_NomsModules, ($GS_RegexStructure -replace '^\(\?i\)', ''), $GS_RegexExclu, $GS_RegexTouche,
    [string[]]@('killaura', 'kill_aura', 'triggerbot', 'trigger_bot', 'aimassist', 'aim_assist', 'autoclicker', 'auto_clicker', 'autocrystal', 'auto_crystal', 'autototem', 'auto_totem', 'clickgui', 'click_gui', 'selfdestruct' | ForEach-Object { ".$_" }))

# ---------- Temps ----------
# Une demande a Windows (WMI) qui ne repond pas ne doit pas bloquer le scan
$PSDefaultParameterValues['Get-CimInstance:OperationTimeoutSec'] = 20
$GS_Chrono = [Diagnostics.Stopwatch]::StartNew()
$GS_MaxScan = 150      # duree maximum du scan (secondes) : au-dela, ce qui reste est note "non analyse" dans le rapport
$script:GS_NonFaits = 0
function Get-Reste([int]$MaxMs) { [int][Math]::Max(300, [Math]::Min($MaxMs, 1000 * $GS_MaxScan - $GS_Chrono.ElapsedMilliseconds)) }
function Get-Nom([string]$c) { $c.Substring($c.LastIndexOf('\') + 1) }
# Prepare un lot de fichiers (lus en parallele, a basse priorite). Ensuite Test-Jar / Test-Fichier repondent tout de suite.
function Invoke-Lot([string[]]$Chemins, [int]$MaxMs, [bool]$Sha = $false) {
    $l = @($Chemins | Where-Object { $_ })
    if ($l.Count) { [void][GlowLot]::Preparer([string[]]$l, $Sha, (Get-Reste $MaxMs)) }
}
# Fichier pas lu a temps : compte, puis signale a la fin (un scan incomplet ne doit jamais sortir "propre")
function Test-Pret([string]$c) { if ([GlowLot]::Pret($c)) { return $true }; $script:GS_NonFaits++; $false }

# Transforme les compteurs en liste de cheats identifies (+ preuves)
function Get-Trouves($Nb, $Infos, $Motifs) {
    if (-not $Nb -or [GlowLot]::Rien($Nb)) { return @() }
    $r = [ordered]@{}
    for ($i = 0; $i -lt $Nb.Length; $i++) {
        if ($Nb[$i] -le 0 -or $Infos[$i].Genre -ne 'sig') { continue }
        $n = $Infos[$i].Sig.Nom
        if (-not $r.Contains($n)) { $r[$n] = [pscustomobject]@{ Sig = $Infos[$i].Sig; Index = $i; Preuves = New-Object System.Collections.Generic.List[string]; Bruts = New-Object System.Collections.Generic.List[string] } }
        $m = $Motifs[$i]
        $r[$n].Bruts.Add($m)
        $r[$n].Preuves.Add($(if ($m -match '[^\x20-\x7E]') { 'empreinte binaire' } else { "'$m'" + $(if ($Nb[$i] -gt 1) { " x$($Nb[$i])" }) }))
    }
    @($r.Values)
}
function Find-CheatFichier([string]$Chemin) { Get-Trouves ([GlowLot]::Octets($Chemin)) $GS_InfosTout $GS_MotifsTout }
# inject-helper = outil de capture de Medal / OBS (accroche l'enregistrement au jeu) : normal si l'un d'eux est installe
$GS_CaptureLa = (Test-Path "$env:LOCALAPPDATA\Medal") -or (Test-Path "$env:ProgramFiles\obs-studio") -or (Test-Path "${env:ProgramFiles(x86)}\obs-studio")
function Test-OutilCapture([string]$Nom) { $GS_CaptureLa -and $Nom -match '(?i)^inject-helper(32|64)?(-v2)?(\.exe)?$' }
function Find-CheatNom([string]$Nom) {
    if (-not $GS_RxNoms.IsMatch($Nom)) { return $null }
    foreach ($s in $GS_Sigs) { if ($s.Fichier -and $Nom -match $s.Fichier) { return $s } }
}
function Get-CatSig($Sig, [string]$Cat) { if ($Sig.Type -eq 'Autoclick' -or $Sig.Type -eq 'Macro') { return 'Macros' }; $Cat }
# Signature numerique valide ? Verification rapide d'abord, puis celle de Windows (catalogues, certificats intermediaires)
function Test-Signe([string]$c) { [GlowLot]::Signe($c) -or (Get-AuthenticodeSignature -LiteralPath $c).Status -eq 'Valid' }
function Get-Signataire([string]$c) { try { [Security.Cryptography.X509Certificates.X509Certificate]::CreateFromSignedFile($c).Subject } catch { 'signature Windows' } }
# Ce fichier merite-t-il un signalement ? (traces de cheat ou nom suspect). La signature, plus lente, n'est verifiee que dans ce cas.
function Test-Suspect([string]$c) {
    $nom = Get-Nom $c
    $c -match '(?i)\.jar$' -or -not [GlowLot]::Rien([GlowLot]::Octets($c)) -or $GS_RxNoms.IsMatch($nom) -or $nom -match $GS_RegexNom
}

# Signale un cheat identifie par son contenu
function Add-Cheat {
    param([string]$Cat, $Trouve, [string]$Ou, [string]$Chemin = '', [string]$Extra = '')
    $s = $Trouve.Sig
    $det = 'Identifié : ' + $GS_TypeTexte[$s.Type] + ' | preuves : ' + (($Trouve.Preuves | Select-Object -First 4) -join ', ')
    Add-Res (Get-CatSig $s $Cat) $GS_TypeNiveau[$s.Type] "$($s.Nom) : $Ou" ($det + $Extra) $Chemin $s.Nom
}

# \Device\HarddiskVolumeX -> C:   (volume absent = lecteur debranche)
$GS_Volumes = @{}
foreach ($l in [char[]](65..90)) { $d = [GlowNatif]::DosDevice("$($l):"); if ($d) { $GS_Volumes[$d.ToLower()] = "$($l):" } }
function Convert-Chemin([string]$p) {
    if ($p -match '^(\\Device\\[^\\]+)(\\.*)$') { $v = $GS_Volumes[$Matches[1].ToLower()]; if ($v) { return $v + $Matches[2] }; return $null }
    $p
}

# Disques branches (bus 7 = USB : cles et disques externes ; 14 / 15 = disque virtuel)
function Get-Disques { foreach ($l in [GlowDisque]::Disques()) { $p = $l.Split('|', 3); [pscustomobject]@{ Lettre = $p[0]; Bus = [int]$p[1]; Modele = $p[2] } } }
$GS_Disques = @(Get-Disques)
$GS_Usb = @($GS_Disques | Where-Object Bus -eq 7 | ForEach-Object Lettre)
function Test-SurUsb([string]$c) { $c -and $c.Length -ge 2 -and $GS_Usb -contains $c.Substring(0, 2).ToUpper() }

# =====================================================================
#  Analyse d'un jar (noms de classes + fichiers de config, sans l'executer)
# =====================================================================
function Test-Jar([string]$Chemin, [bool]$DansMods) {
    $a = [GlowLot]::Jar($Chemin, $DansMods)
    if ($a.Illisible) { return [pscustomobject]@{ Niveau = 'ORANGE'; Raisons = 'jar illisible (corrompu ou faux .jar)'; ModId = $null; Trouves = @(); Sha1 = $a.Sha1 } }
    $tr = @(Get-Trouves $a.Compteurs $GS_InfosTout $GS_MotifsTout)
    if ($a.Doomsday -ge 5) {
        $dd = [pscustomobject]@{ Sig = ($GS_Sigs | Where-Object Nom -eq 'Doomsday' | Select-Object -First 1); Preuves = @("classes net/java/<lettre>.class x$($a.Doomsday)"); Bruts = @('net/java/') }
        $tr = @($dd) + $tr
    }
    $niv = $null; $r = @()
    $mods = @($a.Modules)
    if ($mods.Count -ge 3 -or ($mods.Count -ge 1 -and $a.Structure -ge 3)) { $niv = 'ROUGE'; $r += 'modules de triche : ' + ($mods -join ', ') }
    elseif ($mods.Count) { $niv = 'ORANGE'; $r += 'classe au nom suspect : ' + ($mods -join ', ') }
    elseif ($a.Structure -ge 3) { $niv = 'ORANGE'; $r += 'rangement de client de triche (modules/combat...)' }
    if ($a.Classes -ge 30 -and $a.Obf / $a.Classes -ge 0.4) { if (-not $niv) { $niv = 'ORANGE' }; $r += ('code obfusqué ({0:N0} % des classes)' -f (100 * $a.Obf / $a.Classes)) }
    if ($a.ImGui) { if (-not $niv) { $niv = 'ORANGE' }; $r += 'contient ImGui (menu utilisé par beaucoup de cheats)' }
    if ($a.Agent) { if (-not $niv) { $niv = 'ORANGE' }; $r += 'fait pour être injecté (agent Java)' }
    if ($DansMods -and -not $a.Meta) { if (-not $niv) { $niv = 'ORANGE' }; $r += 'pas un vrai mod (ni fabric.mod.json ni mods.toml)' }
    if ((Get-Nom $Chemin) -match $GS_RegexNom) { if (-not $niv) { $niv = 'ORANGE' }; $r += "nom suspect ('$($Matches[1])')" }
    [pscustomobject]@{ Niveau = $niv; Raisons = ($r -join ' ; '); ModId = $a.ModId; Trouves = $tr; Sha1 = $a.Sha1 }
}

# Agent Java du launcher Modrinth App. Le chemin ne suffit pas : un cheat pourrait se cacher sous ce nom,
# donc on verifie que le jar ne contient que du code Modrinth.
function Test-Theseus([string]$c) {
    if ($c -match $GS_RegexTheseus) { return $true }
    if ($c -notmatch '(?i)\\ModrinthApp\\meta\\launcher-files\\theseus-[0-9a-f]{40}\.jar$') { return $false }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    try {
        $z = [IO.Compression.ZipFile]::OpenRead($c)
        try { $code = @($z.Entries | Where-Object { $_.FullName -match '\.(class|jar|dll)$' }) } finally { $z.Dispose() }
        $code.Count -gt 0 -and -not @($code | Where-Object { $_.FullName -notlike 'com/modrinth/theseus/*' -or $_.FullName -notlike '*.class' }).Count
    } catch { $false }
}

# Analyse + signale un jar. Renvoie le resultat de Test-Jar.
function Write-Jar([string]$Cat, [string]$Chemin, [bool]$DansMods, [string]$Ou, [string]$NivDefaut = '') {
    $a = Test-Jar $Chemin $DansMods
    $nom = Get-Nom $Chemin
    if ($a.Trouves.Count) {
        foreach ($t in $a.Trouves) { Add-Cheat $Cat $t "$Ou $nom" $Chemin $(if ($a.Raisons) { ' | ' + $a.Raisons }) }
    } elseif ($a.Niveau) {
        $s = Find-CheatNom $nom
        $ch = $(if ($s) { "$($s.Nom) (nom)" } else { '' })
        Add-Res $Cat $a.Niveau "$Ou suspect : $nom" ($a.Raisons + ' | cheat pas encore dans la base (nouveau ou renommé)') $Chemin $ch
    } elseif ($NivDefaut) {
        Add-Res $Cat $NivDefaut "$Ou $nom" 'rien reconnu dans le jar' $Chemin
    }
    $a
}

# Analyse + signale n'importe quel fichier. Renvoie $true si quelque chose a ete signale.
function Test-Fichier([string]$Cat, [string]$Chemin, [string]$Ou, [string]$NivDefaut = '', [string]$Extra = '') {
    $nom = Get-Nom $Chemin
    if ($Chemin -match '(?i)\.jar$') { $a = Write-Jar $Cat $Chemin $false $Ou $NivDefaut; return [bool]($a.Trouves.Count -or $a.Niveau -or $NivDefaut) }
    $tr = @(Find-CheatFichier $Chemin)
    if ($tr.Count) { foreach ($t in $tr) { Add-Cheat $Cat $t "$Ou $nom" $Chemin $Extra }; return $true }
    $s = Find-CheatNom $nom
    if ($s) { Add-Res (Get-CatSig $s $Cat) ORANGE "Nom de $($s.Nom) : $nom" ("$Ou | le nom correspond a $($s.Nom) ($($GS_TypeTexte[$s.Type])), contenu non reconnu" + $Extra) $Chemin "$($s.Nom) (nom)"; return $true }
    if ($nom -match $GS_RegexNom -and -not (Test-OutilCapture $nom)) { Add-Res $Cat ORANGE "Nom suspect : $nom" ("$Ou | contient '$($Matches[1])', cheat non identifié" + $Extra) $Chemin; return $true }
    if ($NivDefaut) { Add-Res $Cat $NivDefaut "$Ou $nom" ('rien reconnu dans le fichier' + $Extra) $Chemin; return $true }
    $false
}

function Read-Log([string]$Chemin, [int]$Max = 4MB) {
    try {
        $fs = New-Object IO.FileStream($Chemin, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        $r = New-Object IO.StreamReader($fs)
        $buf = New-Object char[] ($Max); $n = $r.ReadBlock($buf, 0, $buf.Length); $r.Dispose(); $fs.Dispose()
        return [string]::new($buf, 0, $n)
    } catch { return '' }
}

# Programmes ouverts : demandes une seule fois a Windows, puis reutilises partout.
# Si Windows ne repond pas (WMI en panne), on prend la liste simple : Minecraft ne doit pas passer pour "ferme".
$GS_Os = Get-CimInstance Win32_OperatingSystem
$GS_Procs = @(Get-CimInstance Win32_Process)
if (-not $GS_Procs.Count) { $GS_Procs = @(Get-Process | ForEach-Object { [pscustomobject]@{ ProcessId = $_.Id; Name = "$($_.ProcessName).exe"; ExecutablePath = $_.Path; CommandLine = $null; CreationDate = $_.StartTime } }) }
$GS_ParPid = @{}
foreach ($p in $GS_Procs) { $GS_ParPid[[int]$p.ProcessId] = $p }
# Ligne de commande illisible = on considere que c'est Minecraft (jamais d'esquive par erreur)
function Test-Jeu($p) { $p.Name -match '(?i)^javaw?\.exe$' -and (-not $p.CommandLine -or $p.CommandLine -match $GS_RegexJeu) }

# =====================================================================
#  SCANS
# =====================================================================
function Invoke-ScanSysteme {
    Set-Etape 4 'Informations système'
    Add-Res Systeme INFO 'PC / session' "$env:COMPUTERNAME / $env:USERNAME"
    Add-Res Systeme INFO 'Windows' "$($GS_Os.Caption) ($($GS_Os.Version))"
    Set-Stat Admin $GS_Admin
    # Empreinte anonyme du PC (hachage de l'identifiant Windows) : le bot repere un meme PC scanne pour plusieurs joueurs
    $guid = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Cryptography').MachineGuid
    if ($guid) { Set-Stat PcId (-join ([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes("glowsmp:$guid")) | Select-Object -First 8 | ForEach-Object { $_.ToString('x2') })) }
    if ($GS_Admin) { Add-Res Systeme OK 'Mode administrateur' 'Scan complet.' }
    else { Add-Res Systeme ORANGE 'PAS en administrateur' 'BAM et Prefetch (programmes lancés) ne sont pas lus. Relance PowerShell en administrateur pour un scan complet.' }
    if ($GS_Os.LastBootUpTime) {
        $up = (Get-Date) - $GS_Os.LastBootUpTime
        if ($up.TotalMinutes -lt 15) { Add-Res Systeme ORANGE 'PC redémarré il y a moins de 15 min' ('Démarré le ' + (Format-Date $GS_Os.LastBootUpTime) + ' : un redemarrage efface la mémoire et des traces.') }
        else { Add-Res Systeme INFO 'Démarrage du PC' ((Format-Date $GS_Os.LastBootUpTime) + ' (il y a ' + (Format-Duree $up) + ')') }
    }
    Add-Res Systeme INFO 'Base de cheats' "$($GS_Sigs.Count) cheats connus, $($GS_MotifsTout.Count) traces recherchées."
    Add-Res Systeme INFO 'Confidentialité' 'Lecture seule. Envoyés : ce rapport (salon SS du joueur) et les empreintes des mods (Modrinth). L''antivirus n''est pas touché.'
}

$GS_Sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
function Get-Corbeille([string]$Motif) {
    foreach ($d in $GS_Disques) { [GlowLot]::Lister("$($d.Lettre)\`$Recycle.Bin\$GS_Sid", 0, $Motif, 3000, 20000) }
}

function Invoke-ScanTraces {
    Set-Etape 8 'Effacement de traces'
    $boot = $GS_Os.LastBootUpTime
    $n = 0
    $services = @(Get-CimInstance Win32_Service)
    foreach ($nom in 'SysMain', 'PcaSvc', 'DPS', 'EventLog', 'Dnscache') {
        $s = $services | Where-Object Name -eq $nom
        if (-not $s) { continue }
        if ($s.State -ne 'Running') { $n++; Add-Res Traces ORANGE "Service $nom arrêté ($($s.StartMode))" 'Ce service garde des traces de ce qui a été lancé. Certains le coupent pour cacher un cheat.'; continue }
        $pr = $GS_ParPid[[int]$s.ProcessId]
        if ($boot -and $pr -and $pr.CreationDate -gt $boot.AddMinutes(10) -and @($services | Where-Object ProcessId -eq $s.ProcessId).Count -le 2) {
            $n++; Add-Res Traces ORANGE "Service $nom redémarré apres le démarrage du PC" ('Relancé le ' + (Format-Date $pr.CreationDate) + ' : technique connue pour vider ses traces en mémoire.')
        }
    }
    if ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\bam').Start -eq 4) { $n++; Add-Res Traces ROUGE 'Service BAM désactivé' 'BAM enregistre les programmes lancés : désactivé volontairement.' }
    if ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters').EnablePrefetcher -eq 0) { $n++; Add-Res Traces ORANGE 'Prefetch désactivé' 'Windows ne garde plus la liste des programmes lancés.' }
    foreach ($j in @(@{ L = 'System'; I = 104 }, @{ L = 'Security'; I = 1102 })) {
        $ev = @(Get-WinEvent -FilterHashtable @{ LogName = $j.L; Id = $j.I; StartTime = (Get-Date).AddDays(-7) } -MaxEvents 5)
        if ($ev.Count) { $n++; Add-Res Traces ROUGE "Journal Windows '$($j.L)' efface" ('Le ' + (Format-Date $ev[0].TimeCreated) + ' : quelqu''un a vide les journaux.') }
    }
    $rec = [GlowLot]::Lister("$env:APPDATA\Microsoft\Windows\Recent", 0, '\.lnk$', 3000, 1000)
    if ($rec.Count -lt 10) { $n++; Add-Res Traces ORANGE "Fichiers récents presque vides ($($rec.Count))" 'L''historique des fichiers ouverts a peut-être été vide.' }
    $rb = Get-Item -LiteralPath "$env:SystemDrive\`$Recycle.Bin\$GS_Sid" -Force
    if ($rb -and $rb.LastWriteTime -gt $GS_Depuis -and -not @(Get-Corbeille '^\$I').Count) { $n++; Add-Res Traces ORANGE 'Corbeille vidée récemment' ('Vers le ' + (Format-Date $rb.LastWriteTime) + ' : demander ce qu''il y avait dedans.') }

    # Historique PowerShell : commandes d'effacement et noms de cheats
    $hist = "$env:APPDATA\Microsoft\Windows\PowerShell\PSReadLine\ConsoleHost_history.txt"
    if (Test-Path -LiteralPath $hist) {
        $txt = Read-Log $hist
        $wipe = '(?i)wevtutil\s+(cl|clear-log)|Clear-EventLog|fsutil\s+usn\s+deletejournal|vssadmin\s+delete|Remove-Item.*(Prefetch|\.pf\b|\\Recent|Recycle)|\bdel\b.*(Prefetch|\.pf\b)|Stop-Service.*(SysMain|PcaSvc|DPS|EventLog|bam)|\bsc(\.exe)?\s+(stop|config)\s+(SysMain|PcaSvc|DPS|EventLog|bam)'
        $l = @($txt -split '\r?\n' -match $wipe | ForEach-Object { $_.Trim() } | Select-Object -Last 5)
        if ($l.Count) { $n++; Add-Res Traces ROUGE 'Commandes d''effacement de traces tapées dans PowerShell' ($l -join '  ||  ') $hist }
        # Un cheat juste cité dans une commande ne prouve pas qu'il est installé : « (nom) » = à vérifier, jamais de ban automatique
        foreach ($t in @(Get-Trouves ($GS_ChTout.Texte($txt)) $GS_InfosTout $GS_MotifsTout)) {
            $n++; $motifs = $t.Bruts
            $cmd = @($txt -split '\r?\n' | Where-Object { $x = $_; @($motifs | Where-Object { $x.IndexOf($_, [StringComparison]::OrdinalIgnoreCase) -ge 0 }).Count } | Select-Object -Last 2 | ForEach-Object { $x = $_.Trim(); if ($x.Length -gt 160) { $x.Substring(0, 160) + '...' } else { $x } })
            Add-Res (Get-CatSig $t.Sig Traces) ORANGE 'Cité dans l''historique PowerShell' ("$($t.Sig.Nom) ($($GS_TypeTexte[$t.Sig.Type])) : juste une commande tapée, pas la preuve qu'il est installé. Commande : " + ($cmd -join '  ||  ')) $hist "$($t.Sig.Nom) (nom)"
        }
    }
    if (-not $n) { Add-Res Traces OK 'Aucune trace d''effacement' 'Services, journaux, Prefetch, fichiers récents, corbeille et historique PowerShell normaux.' }
}

function Invoke-ScanUsb {
    Set-Etape 12 'Clés USB'
    foreach ($l in $GS_Usb) {
        $f = @([GlowLot]::Lister("$l\", 4, ($GS_RegexExec -replace '^\(\?i\)', ''), (Get-Reste 8000), 5000) | Sort-Object LastWriteTime -Descending | Select-Object -First 300)
        Add-Res Usb ORANGE "Lecteur USB branche : $l" "$($f.Count) fichier(s) executable(s) dessus. Demander au joueur ce que c'est."
        Invoke-Lot ($f | ForEach-Object FullName) 20000
        # gros disque externe : on liste seulement ce qui est suspect
        $defaut = $(if ($f.Count -le 40) { 'ORANGE' } else { '' })
        foreach ($x in $f) { if (Test-Pret $x.FullName) { [void](Test-Fichier Usb $x.FullName "Sur la clé $l :" $defaut (' | ' + (Format-Date $x.LastWriteTime))) } }
    }
    if (-not $GS_Usb.Count) { Add-Res Usb OK 'Aucun lecteur USB branche' }

    foreach ($d in @($GS_Disques | Where-Object { $_.Bus -eq 15 -or $_.Modele -match '(?i)virtual|veracrypt|imdisk|arsenal' })) {
        Add-Res Usb ORANGE "Disque virtuel monte : $($d.Lettre) $($d.Modele)" 'Un disque virtuel (VHD, VeraCrypt...) peut cacher un cheat comme une clé USB.'
    }

    # Historique : quand chaque cle a ete branchee / debranchee
    $n = 0; $nb = 0
    foreach ($type in @(Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Enum\USBSTOR')) {
        foreach ($k in @(Get-ChildItem -LiteralPath $type.PSPath)) {
            $nb++
            $nom = $k.GetValue('FriendlyName'); if (-not $nom) { $nom = $type.PSChildName }
            $dates = [GlowDisque]::DatesAppareil("USBSTOR\$($type.PSChildName)\$($k.PSChildName)")
            $arr = $(if ($dates[0]) { [DateTime]::FromFileTime($dates[0]) }); $ret = $(if ($dates[1]) { [DateTime]::FromFileTime($dates[1]) })
            $det = 'branchée ' + (Format-Date $arr) + ' | débranchée ' + (Format-Date $ret)
            if ($ret -and $ret -gt $arr -and ((Get-Date) - $ret).TotalMinutes -lt $GS_MinutesUsb) {
                $n++; Add-Res Usb ROUGE ("Clé USB débranchée il y a $([int]((Get-Date) - $ret).TotalMinutes) min : $nom") ($det + ' | juste avant le scan : demander pourquoi. Technique classique du cheat sur clé.')
            } elseif (($ret -and $ret -gt $GS_Depuis) -or ($arr -and $arr -gt $GS_Depuis)) {
                $n++; Add-Res Usb ORANGE ("Clé USB utilisée récemment : $nom") $det
            }
        }
    }
    Set-Stat Usb $nb
    if (-not $n) { Add-Res Usb OK "Aucune clé USB branchée/débranchée depuis $GS_Heures h" "$nb clé(s) connue(s) au total." }
}

function Invoke-ScanJeu {
    Set-Etape 18 'Minecraft (injection)'
    $script:GS_JeuxPids = @(); $script:GS_DossiersJeu = @(); $script:GS_DossiersActifs = @(); $script:GS_Comptes = @()
    $javas = @($GS_Procs | Where-Object { $_.Name -match '(?i)^javaw?\.exe$' })
    $jeux = @($javas | Where-Object { Test-Jeu $_ })
    if (-not $jeux.Count) {
        Set-Stat Jeu 'FERME'
        Add-Res Jeu ROUGE 'Minecraft n''est PAS lancé' 'Le joueur doit garder le jeu ouvert pendant tout le SS (fermer le jeu = esquive de SS). Injection et mémoire non vérifiées : fais-le relancer puis relance le scan.'
    } else {
        Set-Stat Jeu ('Ouvert (PID ' + (($jeux | ForEach-Object ProcessId) -join ', ') + ')')
        # heure de demarrage du plus ancien Minecraft ouvert : le bot verifie qu'il n'a pas ete relance pendant le SS
        Set-Stat JeuDebut (($jeux | ForEach-Object CreationDate | Sort-Object | Select-Object -First 1))
    }

    foreach ($p in $jeux) {
        $script:GS_JeuxPids += $p.ProcessId
        $cmd = "$($p.CommandLine)"; $t = "PID $($p.ProcessId)"
        $age = (Get-Date) - $p.CreationDate
        $ver = $(if ($cmd -match '--version\s+(\S+)') { $Matches[1] } else { '?' })
        Add-Res Jeu INFO "Minecraft ouvert ($t) - version $ver" ('Lancé depuis ' + (Format-Duree $age) + ' | ' + $p.ExecutablePath) $p.ExecutablePath
        # Compte Minecraft connecte dans ce jeu (donne par le launcher) : le bot verifie que c'est bien celui du joueur
        $pseudo = $(if ($cmd -match '--username\s+(\S+)') { $Matches[1] }); $uuid = $(if ($cmd -match '--uuid\s+([0-9a-fA-F-]{32,36})') { $Matches[1] })
        if ($pseudo -or $uuid) {
            $script:GS_Comptes += [pscustomobject]@{ nom = $pseudo; uuid = $uuid }
            Add-Res Jeu INFO "Compte Minecraft connecté : $pseudo" "UUID $uuid"
        } else { Add-Res Jeu ORANGE 'Compte Minecraft du jeu introuvable' 'Le launcher ne donne pas le pseudo : le staff doit vérifier à la main que c''est bien le compte du joueur.' }
        if ($age.TotalMinutes -lt 5) { Add-Res Jeu ORANGE 'Jeu relancé juste avant le scan' "Démarré il y a $([int]$age.TotalMinutes) min : relancer le jeu efface sa mémoire (et un cheat injecté)." }
        if ($cmd -match '--gameDir\s+(?:"([^"]+)"|(\S+))') {
            $gd = $Matches[1] + $Matches[2]; $script:GS_DossiersJeu += $gd
            $gi = Get-Item -LiteralPath $gd -Force; if ($gi) { $script:GS_DossiersActifs += $gi.FullName.ToLower() }
        }

        # 1. Ce qui est injecte par la ligne de commande
        foreach ($m in [regex]::Matches($cmd, '-javaagent:([^"\r\n]*?\.jar)')) {
            $c = $m.Groups[1].Value
            if (Test-Theseus $c) { Add-Res Jeu OK 'Agent Java du Modrinth App' 'theseus.jar : normal' $c; continue }
            if (-not (Test-Path -LiteralPath $c)) { Add-Res Jeu ROUGE ('Agent Java disparu : ' + (Get-Nom $c)) 'Chargé au lancement du jeu puis supprimé (ou clé USB retiree).' $c; continue }
            $a = Write-Jar Jeu $c $false 'Agent Java injecté au lancement :' $(if ((Test-SurUsb $c) -or $c -match '(?i)\\(temp|downloads|t.l.chargements|desktop|bureau)\\') { 'ROUGE' } else { 'ORANGE' })
        }
        foreach ($m in [regex]::Matches($cmd, '-agent(path|lib):(\S+)')) { Add-Res Jeu ROUGE ('Agent natif chargé dans le jeu : ' + $m.Groups[2].Value) 'DLL chargée par Java au démarrage.' $m.Groups[2].Value }
        foreach ($o in '-Xbootclasspath/[ap]:\S+', '(?<!\S)(-noverify|-Xverify:none)', '-Djava\.system\.class\.loader=\S+', '(?i)-Dfabric\.addMods=\S+') {
            foreach ($m in [regex]::Matches($cmd, $o)) { Add-Res Jeu ORANGE ('Option de lancement suspecte : ' + $m.Value) 'Permet de charger du code en plus dans le jeu.' }
        }

        $gp = Get-Process -Id $p.ProcessId
        $mods = @($gp.Modules)
        if (-not $mods.Count) { Add-Res Jeu INFO 'DLL / mémoire du jeu illisibles' 'Relance en administrateur.'; continue }

        # 2. DLL etrangeres chargees dans le jeu
        Set-Etape 22 'Minecraft (DLL injectées)'
        $javaDir = Split-Path (Split-Path "$($gp.Path)" -Parent) -Parent
        $dlls = @($mods | Where-Object { $_.FileName -and -not $_.FileName.StartsWith($env:windir, 'OrdinalIgnoreCase') -and -not ($javaDir -and $_.FileName.StartsWith($javaDir, 'OrdinalIgnoreCase')) -and $_.FileName -notmatch $GS_RegexDllOk })
        if ($dlls.Count) { [GlowLot]::Signer([string[]]@($dlls | ForEach-Object FileName), (Get-Reste 10000)) }
        foreach ($d in $dlls) {
            if (Test-Signe $d.FileName) { Add-Res Jeu INFO ('DLL signée dans le jeu : ' + $d.ModuleName) ((Get-Signataire $d.FileName) + ' | ' + $d.FileName) $d.FileName; continue }
            # fausse extension (.tmp...) = DLL deguisee, technique typique des injecteurs
            $deguise = $d.FileName -notmatch '(?i)\.dll$'
            $niv = $(if ($deguise -or (Test-SurUsb $d.FileName) -or $d.FileName -match '(?i)\\(temp|downloads|t.l.chargements|desktop|bureau)\\') { 'ROUGE' } else { 'ORANGE' })
            [void](Test-Fichier Jeu $d.FileName $(if ($deguise) { 'DLL DÉGUISÉE injectée dans le jeu :' } else { 'DLL NON signée injectée dans le jeu :' }) $niv)
        }
        if (-not $dlls.Count) { Add-Res Jeu OK "DLL du jeu : $($mods.Count) vérifiées, aucune etrangere" }

        # 3. Threads qui ne demarrent dans aucune DLL (injection manuelle)
        $plages = @($mods | ForEach-Object { , @($_.BaseAddress.ToInt64(), ($_.BaseAddress.ToInt64() + $_.ModuleMemorySize)) })
        $sus = @(); $lus = 0
        foreach ($th in @($gp.Threads)) {
            $a = [GlowNatif]::DebutThread([uint32]$th.Id)
            if ($a -le 0) { continue }
            $lus++
            $dedans = $false
            foreach ($pl in $plages) { if ($a -ge $pl[0] -and $a -lt $pl[1]) { $dedans = $true; break } }
            if (-not $dedans) { $sus += ('thread {0} -> 0x{1:X}' -f $th.Id, $a) }
        }
        if ($sus.Count) { Add-Res Jeu ROUGE "Threads injectés dans le jeu : $($sus.Count)" ('Ils ne demarrent dans aucune DLL (injection manuelle / manual map) : ' + (($sus | Select-Object -First 5) -join ', ')) }
        elseif ($lus) { Add-Res Jeu OK "Threads du jeu : $lus vérifiés, tous normaux" }

        # 4. Memoire du jeu : le code d'un cheat y reste meme si la cle a ete retiree
        Set-Etape 25 'Minecraft (lecture de la mémoire)'
        $lu = 0L; $err = $null
        $nb = $GS_ChJeu.Memoire([int]$p.ProcessId, 32GB, 60, [ref]$lu, [ref]$err)
        if ($null -eq $nb) { Add-Res Jeu INFO 'Mémoire du jeu illisible' $err; continue }
        $tr = @(Get-Trouves $nb $GS_InfosJeu $GS_MotifsJeu)
        $forts = @()
        foreach ($x in $tr) {
            # preuve forte = chemin de classe / fichier de config du cheat. Une simple mention (nom, site) peut venir du chat ou d'OpSec.
            if (@($x.Bruts | Where-Object { $_ -match '[/$]|mixins|\.json|[^\x20-\x7E]' }).Count) { $forts += $x; Add-Cheat Jeu $x 'chargé dans la mémoire du jeu' '' " | $t" }
            else { Add-Res Jeu INFO "Simple mention de $($x.Sig.Nom) en mémoire (ignorée)" ('preuves : ' + ($x.Preuves -join ', ') + ' | normal avec OpSec ou si quelqu''un en parle dans le chat') }
        }
        $tr = $forts
        $str = @(); $mots = @()
        for ($i = 0; $i -lt $nb.Length; $i++) {
            if (-not $nb[$i]) { continue }
            if ($GS_InfosJeu[$i].Genre -eq 'struct') { $str += "$($GS_MotifsJeu[$i]) (x$($nb[$i]))" }
            if ($GS_InfosJeu[$i].Genre -eq 'mot') { $mots += "$($GS_MotifsJeu[$i]) (x$($nb[$i]))" }
        }
        # cheat deja identifie : les noms de modules ne font que le confirmer (pas de doublon dans les alertes)
        $confirme = $(if ($tr.Count) { ' | confirme ' + (($tr | ForEach-Object { $_.Sig.Nom }) -join ', ') })
        if ($str.Count) { Add-Res Jeu $(if ($tr.Count) { 'INFO' } else { 'ROUGE' }) 'Classes rangées comme un client de triche en mémoire' (($str -join ', ') + $confirme + " | $t") }
        if ($mots.Count) { Add-Res Jeu $(if ($tr.Count) { 'INFO' } elseif ($mots.Count -ge 3 -or $str.Count) { 'ROUGE' } else { 'ORANGE' }) "Noms de modules de triche en mémoire : $($mots.Count)" (($mots -join ', ') + $(if ($confirme) { $confirme } else { ' | 1 ou 2 mots seuls peuvent venir du chat' })) }
        if ($err) { Add-Res Jeu ORANGE ('Mémoire du jeu lue en partie : {0:N1} Go' -f ($lu / 1GB)) "$err : refaire un scan en cas de doute." }
        elseif (-not ($tr.Count -or $str.Count -or $mots.Count)) { Add-Res Jeu OK ('Mémoire du jeu : {0:N1} Go lus, aucun cheat' -f ($lu / 1GB)) }
        else { Add-Res Jeu INFO ('Mémoire du jeu : {0:N1} Go lus' -f ($lu / 1GB)) }
    }

    # Autres programmes Java (injecteurs / clients Java lances a part)
    Set-Etape 34 'Autres programmes Java'
    foreach ($p in @($javas | Where-Object { $script:GS_JeuxPids -notcontains $_.ProcessId })) {
        $cmd = "$($p.CommandLine)"
        if ($cmd -match '(?i)jetbrains|gradle|eclipse|vscode|languageserver|sonarlint') { continue }
        Add-Res Jeu ORANGE "Autre programme Java ouvert (PID $($p.ProcessId))" $cmd $p.ExecutablePath
        if ($cmd -match '-jar\s+"?([^"]+?\.jar)') { [void](Write-Jar Jeu $Matches[1] $false 'Programme Java lancé a cote du jeu :') }
        $lu = 0L; $err = $null
        foreach ($x in @(Get-Trouves ($GS_ChTout.Memoire([int]$p.ProcessId, 2GB, 8, [ref]$lu, [ref]$err)) $GS_InfosTout $GS_MotifsTout)) { Add-Cheat Jeu $x "programme Java PID $($p.ProcessId)" $p.ExecutablePath }
    }
    Set-Stat Comptes @($script:GS_Comptes)

    # Fenetres invisibles sur les captures (menus de cheat "stream-proof")
    Set-Etape 36 'Fenêtres cachées aux captures'
    foreach ($f in [GlowNatif]::FenetresCachees()) {
        $x = $f.Split('|', 4); $fp = [int]$x[0]
        if ($fp -eq $PID) { continue }
        $pr = $GS_ParPid[$fp]
        $exe = "$($pr.ExecutablePath)"
        $signe = $exe -and (Test-Signe $exe)
        $vis = $(if ($x[2] -eq '1') { 'visible' } else { 'cachée' })
        $tr = @(); if ($exe) { $tr = @(Find-CheatFichier $exe) }
        foreach ($t in $tr) { Add-Cheat Jeu $t "fenêtre stream-proof de $($pr.Name)" $exe }
        if (-not $tr.Count) { Add-Res Jeu $(if ($signe) { 'ORANGE' } else { 'ROUGE' }) "Fenêtre cachée aux captures d'écran : $($pr.Name)" ("titre '$($x[3])' ($vis) | invisible sur OBS / Discord : typique des menus de cheat | " + $(if ($signe) { 'signé ' + (Get-Signataire $exe) } else { 'NON signé' })) $exe }
    }
}

function Invoke-ScanMods {
    Set-Etape 40 'Mods'
    $script:GS_DossiersJeu += "$env:APPDATA\.minecraft"
    $script:GS_DossiersJeu += @(Get-Item "$env:APPDATA\ModrinthApp\profiles\*", "$env:APPDATA\com.modrinth.theseus\profiles\*", "$env:USERPROFILE\curseforge\minecraft\Instances\*", "$env:APPDATA\PrismLauncher\instances\*\*minecraft", "$env:APPDATA\.feather\*", "$env:USERPROFILE\.lunarclient\offline\multiver" -Force | Where-Object PSIsContainer | ForEach-Object FullName)
    $script:GS_DossiersJeu = @($script:GS_DossiersJeu | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | ForEach-Object { (Get-Item -LiteralPath $_ -Force).FullName } | Sort-Object -Unique)
    # le jeu ouvert d'abord : c'est le plus important si le temps manque
    $script:GS_DossiersJeu = @($script:GS_DossiersJeu | Sort-Object { $script:GS_DossiersActifs -notcontains $_.ToLower() })
    $script:GS_ModIds = @{}; $script:GS_JarsMods = @()
    $total = 0; $alertes = 0
    $dossiersCheat = @{ 'meteor-client' = 'Meteor Client'; 'wurst' = 'Wurst'; 'liquidbounce' = 'LiquidBounce'; 'rusherhack' = 'RusherHack'; 'thunderhack' = 'ThunderHack'; 'futureclient' = 'Future'; 'impact' = 'Impact'; 'aristois' = 'Aristois'; 'konas' = 'Konas'; 'novoline' = 'Novoline'; 'sigma' = 'Sigma'; 'rise' = 'Rise'; 'bleach' = 'BleachHack'; 'boze' = 'Boze'; 'vape' = 'Vape V4'; 'argon' = 'Argon'; 'prestige' = 'Prestige' }
    $jarsDe = @{}; $versionsDe = @{}
    foreach ($dj in $script:GS_DossiersJeu) {
        $jarsDe[$dj] = @([GlowLot]::Lister((Join-Path $dj 'mods'), 0, '\.jar(\.disabled)?$', 5000, 5000))
        $versionsDe[$dj] = @([GlowLot]::Lister((Join-Path $dj 'versions'), 1, '\.jar$', 3000, 500) | Sort-Object LastWriteTime -Descending | Select-Object -First 8)
    }
    Invoke-Lot @($script:GS_DossiersJeu | ForEach-Object { $jarsDe[$_] } | ForEach-Object FullName) 60000 $true
    Invoke-Lot @($script:GS_DossiersJeu | ForEach-Object { $versionsDe[$_] } | ForEach-Object FullName) 20000
    foreach ($dj in $script:GS_DossiersJeu) {
        # Dossiers de configuration laisses par des clients de triche
        foreach ($sd in @(Get-ChildItem -LiteralPath $dj -Directory -Force)) {
            $c = $dossiersCheat[$sd.Name.ToLower()]
            if ($c) { $alertes++; Add-Res Mods $(if ($sd.LastWriteTime -gt $GS_Depuis) { 'ROUGE' } else { 'ORANGE' }) "$c : dossier de configuration '$($sd.Name)'" ('Créé par le client de triche quand il a été lancé | modifié le ' + (Format-Date $sd.LastWriteTime)) $sd.FullName $c }
        }
        $dos = Join-Path $dj 'mods'
        if (-not (Test-Path -LiteralPath $dos)) { continue }
        $ids = @{}
        $jars = $jarsDe[$dj]
        $total += $jars.Count
        foreach ($j in $jars) {
            if (-not (Test-Pret $j.FullName)) { continue }
            $a = Write-Jar Mods $j.FullName $true 'Mod'
            if ($a.ModId) { $ids[$a.ModId] = 1 }
            if ($a.Trouves.Count -or $a.Niveau) { $alertes++ }
            $script:GS_JarsMods += [pscustomobject]@{ Chemin = $j.FullName; Nom = $j.Name; ModId = $a.ModId; Signale = [bool]($a.Trouves.Count -or $a.Niveau); Sha1 = $a.Sha1 }
        }
        $script:GS_ModIds[$dj.ToLower()] = $ids
        # Jars de version : un client modifie (cheat colle dans le jar du jeu) se cache ici
        foreach ($vj in $versionsDe[$dj]) {
            if (-not (Test-Pret $vj.FullName)) { continue }
            foreach ($t in @((Test-Jar $vj.FullName $false).Trouves)) { $alertes++; Add-Cheat Mods $t "dans le jar de version $($vj.Name)" $vj.FullName ' | client Minecraft modifie' }
        }
        $recent = @($jars | Where-Object { $_.LastWriteTime -gt $GS_Depuis }).Count
        Add-Res Mods INFO "Dossier mods : $($jars.Count) jar(s), $recent modifié(s) depuis $GS_Heures h" '' $dos
    }
    $lp = "$env:APPDATA\.minecraft\launcher_profiles.json"
    if ((Read-Log $lp) -match '"javaArgs"\s*:\s*"([^"]*-javaagent[^"]*)"') { $alertes++; Add-Res Mods ORANGE 'Agent Java dans un profil du launcher Minecraft' $Matches[1] $lp }
    Set-Stat Mods $total
    Set-Etape 52 'Mods (vérification Modrinth)'
    Test-Modrinth @($script:GS_JarsMods | Where-Object Sha1)
    if (-not $alertes) { Add-Res Mods OK "$total mod(s) analysé(s), aucun suspect" }
}

# Chaque mod est compare a Modrinth (site officiel des mods) grace a son empreinte SHA-1 (seule chose envoyee).
# Un jar qui porte l'identifiant d'un vrai mod Modrinth sans etre le fichier publie = mod modifie (cheat cache dedans ?).
function Test-Modrinth($Jars) {
    if (-not $Jars.Count) { return }
    $ua = @{ 'User-Agent' = 'GlowSMP-SS (outil de screenshare anti-cheat)' }
    try {
        $corps = @{ hashes = @($Jars | ForEach-Object Sha1 | Sort-Object -Unique); algorithm = 'sha1' } | ConvertTo-Json -Compress
        $vers = Invoke-RestMethod 'https://api.modrinth.com/v2/version_files' -Method Post -Body $corps -ContentType 'application/json' -Headers $ua -TimeoutSec 12 -ErrorAction Stop
    } catch { Add-Res Mods INFO 'Vérification Modrinth impossible' "Pas d'accès à Modrinth : $($_.Exception.Message)"; return }
    $connus = @{}
    foreach ($p in $vers.PSObject.Properties) { $connus[$p.Name] = $p.Value.project_id }
    $inconnus = @($Jars | Where-Object { -not $connus[$_.Sha1] })
    $ids = @($inconnus | Where-Object { $_.ModId -and -not $_.Signale } | ForEach-Object { $_.ModId.ToLower() } | Sort-Object -Unique)
    $projets = @{}
    if ($ids.Count) {
        try {
            $uri = 'https://api.modrinth.com/v2/projects?ids=' + [Uri]::EscapeDataString('["' + ($ids -join '","') + '"]')
            foreach ($pr in @(Invoke-RestMethod $uri -Headers $ua -TimeoutSec 12 -ErrorAction Stop)) { $projets[$pr.slug.ToLower()] = $pr.title }
        } catch { }
    }
    $modifies = @($inconnus | Where-Object { $_.ModId -and -not $_.Signale -and $projets[$_.ModId.ToLower()] })
    foreach ($j in $modifies) {
        Add-Res Mods ORANGE "Mod non officiel : $($j.Nom)" ("Se présente comme « $($projets[$j.ModId.ToLower()]) » mais ce n'est pas le fichier publié sur Modrinth : version modifiée (cheat caché dedans ?) ou téléchargée ailleurs (CurseForge, version de test).") $j.Chemin
    }
    $autres = @($inconnus | Where-Object { -not $_.Signale -and $modifies -notcontains $_ })
    Add-Res Mods INFO "Modrinth : $($Jars.Count - $inconnus.Count) mod(s) officiel(s) sur $($Jars.Count)" $(if ($autres.Count) { 'Inconnus de Modrinth (CurseForge, autre site ou fait maison) : ' + (($autres | Select-Object -First 15 | ForEach-Object Nom) -join ', ') + $(if ($autres.Count -gt 15) { ' ...' }) })
}

function Invoke-ScanLogs {
    Set-Etape 56 'Logs du jeu'
    $n = 0
    $semaine = (Get-Date).AddDays(-7); $dates = @{}; $aLire = @(); $anciens = @()
    foreach ($d in @($script:GS_DossiersJeu | ForEach-Object { Join-Path $_ 'logs' }) + "$env:USERPROFILE\.lunarclient\logs\game") {
        $l = @([GlowLot]::Lister($d, 0, '\.log(\.gz)?$', 3000, 3000) | Sort-Object LastWriteTime -Descending)
        foreach ($f in $l) { $dates[$f.FullName] = $f.LastWriteTime }
        $recents = @($l | Where-Object LastWriteTime -gt $semaine | Select-Object -First 40 | ForEach-Object FullName)
        if ($d -like '*\.lunarclient\*') { $recents = @() }
        $aLire += $recents
        $anciens += @($l | Where-Object { $recents -notcontains $_.FullName })
    }
    $res = @(); if ($aLire.Count) { $res = [GlowLot]::Logs([string[]]$aLire, $false, (Get-Reste 25000)) }
    foreach ($l in $res) {
        if (-not $l) { $script:GS_NonFaits++; continue }
        $nom = Get-Nom $l.Chemin
        foreach ($t in @(Get-Trouves $l.Compteurs $GS_InfosTout $GS_MotifsTout)) {
            $n++; Add-Cheat Logs $t "trace dans le log $nom" $l.Chemin (" | ligne : $($l.Lignes[$t.Index]) | " + (Format-Date $dates[$l.Chemin]))
        }
        if ($l.Touches.Count) { $n++; Add-Res Logs ROUGE "Raccourcis de modules de triche dans $nom" (($l.Touches | Select-Object -First 6) -join ', ') $l.Chemin }
    }
    # Mods charges par le jeu mais supprimes du dossier depuis
    foreach ($dj in $script:GS_DossiersJeu) {
        $latest = Join-Path $dj 'logs\latest.log'
        $ids = $script:GS_ModIds[$dj.ToLower()]
        if ($ids -and $script:GS_DossiersActifs -contains $dj.ToLower() -and (Test-Path -LiteralPath $latest)) {
            $bloc = [regex]::Match((Read-Log $latest 1MB), '(?s)Loading \d+ mods:\s*\r?\n(.*?)(\r?\n\S)')
            if ($bloc.Success) {
                foreach ($m in [regex]::Matches($bloc.Groups[1].Value, '(?m)^\s+-\s+([a-z0-9_.\-]+)\s')) {
                    $id = $m.Groups[1].Value
                    if ($ids[$id] -or $id -match '^(minecraft|java|fabricloader|mixinextras)$') { continue }
                    $s = Find-CheatNom $id
                    $n++; Add-Res Logs $(if ($s) { 'ROUGE' } else { 'ORANGE' }) "Mod chargé par le jeu mais plus dans le dossier : $id" ('Présent au lancement (latest.log) puis retiré du dossier mods : supprimé pendant la partie ?' + $(if ($s) { " | correspond a $($s.Nom)" })) $latest $(if ($s) { $s.Nom })
                }
            }
        }
    }
    if (-not $n) { Add-Res Logs OK 'Logs du jeu : rien de suspect' "$(@($script:GS_DossiersJeu).Count) dossier(s) de jeu, logs des 7 derniers jours (hors chat)." }

    # Tous les comptes Minecraft qui ont joue sur ce PC ("Setting user: Pseudo" au debut de chaque log, tous launchers).
    # Le bot les compare aux joueurs bannis (contournement de ban) et aux comptes lies a d'autres membres.
    # Seuls les pseudos sont lus : jamais les fichiers de comptes des launchers (qui contiennent les cles de connexion).
    $vieux = @($anciens | Sort-Object LastWriteTime -Descending | Select-Object -First 400 | ForEach-Object FullName)
    if ($vieux.Count) { $res = @($res) + @([GlowLot]::Logs([string[]]$vieux, $true, (Get-Reste 10000))) }
    $comptes = @{}
    foreach ($l in $res) {
        if (-not $l) { continue }
        foreach ($c in $l.Comptes) { $k = $c.ToLower(); if (-not $comptes[$k] -or $dates[$l.Chemin] -gt $comptes[$k].Dernier) { $comptes[$k] = [pscustomobject]@{ Nom = $c; Dernier = $dates[$l.Chemin] } } }
    }
    $liste = @($comptes.Values | Sort-Object Dernier -Descending)
    Set-Stat ComptesPc @($liste | ForEach-Object Nom)
    if ($liste.Count) { Add-Res Jeu $(if ($liste.Count -gt 1) { 'ORANGE' } else { 'INFO' }) "Comptes Minecraft utilisés sur ce PC : $($liste.Count)" ((($liste | Select-Object -First 15) | ForEach-Object { "$($_.Nom) (" + (Format-Date $_.Dernier) + ')' }) -join ', ') }
}

function Invoke-ScanProgrammes {
    Set-Etape 62 'Programmes ouverts'
    $n = 0; $vus = @{}; $liste = @(); $profonds = @()
    foreach ($p in $GS_Procs) {
        $x = "$($p.ExecutablePath)"
        if (-not $x -or $vus[$x.ToLower()] -or $script:GS_JeuxPids -contains $p.ProcessId) { continue }
        $vus[$x.ToLower()] = 1
        if ($p.Name -match $GS_RegexSouris) { Add-Res Macros $(if ($p.Name -match '(?i)bloody') { 'ORANGE' } else { 'INFO' }) "Logiciel de souris ouvert : $($p.Name)" 'Peut faire des macros / du clic automatique : regarder ses profils avec le joueur.' $x }
        if (Test-SurUsb $x) { $n++; Add-Res Programmes ROUGE ('Programme lancé depuis une clé USB : ' + $p.Name) $x $x; [void](Test-Fichier Programmes $x 'Programme ouvert depuis la clé :'); continue }
        if (-not (Test-Path -LiteralPath $x)) {
            if (Get-Process -Id $p.ProcessId) { $n++; Add-Res Programmes ROUGE ('Programme ouvert dont le fichier a disparu : ' + $p.Name) 'Le fichier a été supprimé pendant qu''il tournait (ou était sur une clé retiree).' $x }
            continue
        }
        if ($x -notmatch $GS_DossierSysteme) { $liste += $p }
    }
    if ($liste.Count) { [GlowLot]::Signer([string[]]@($liste | ForEach-Object ExecutablePath), (Get-Reste 15000)) }
    foreach ($p in $liste) {
        if (-not (Test-Signe $p.ExecutablePath)) { $profonds += $p }
        elseif (Find-CheatNom $p.Name) { $n++; [void](Test-Fichier Programmes $p.ExecutablePath 'Programme ouvert :') }
    }
    # Programmes non signes : on lit leur fichier et leur memoire pour reconnaitre le cheat meme renomme
    Set-Etape 66 'Programmes non signés (mémoire)'
    Invoke-Lot @($profonds | ForEach-Object ExecutablePath) 15000
    $chrono = [Diagnostics.Stopwatch]::StartNew()
    foreach ($p in @($profonds | Select-Object -First 15)) {
        $x = $p.ExecutablePath
        if (Test-Fichier Programmes $x "Programme ouvert (PID $($p.ProcessId)) :") { $n++; continue }
        if ($chrono.Elapsed.TotalSeconds -gt 25) { $script:GS_NonFaits++; continue }
        $lu = 0L; $err = $null
        $tr = @(Get-Trouves ($GS_ChTout.Memoire([int]$p.ProcessId, 1GB, 5, [ref]$lu, [ref]$err)) $GS_InfosTout $GS_MotifsTout)
        foreach ($t in $tr) { $n++; Add-Cheat Programmes $t "programme ouvert $($p.Name) (reconnu dans sa mémoire)" $x }
    }
    if (-not $n) { Add-Res Programmes OK "Programmes ouverts : rien de suspect ($(@($profonds).Count) non signé(s) analysé(s))" }

    if (-not $GS_Admin) { Add-Res Programmes ORANGE 'BAM / Prefetch non vérifiés' 'Il faut lancer le scan en administrateur.'; return }

    # BAM : chaque programme lance + heure, meme supprime ou lance depuis une cle
    Set-Etape 70 'Programmes lancés (BAM)'
    $n = 0; $lances = @()
    foreach ($k in @(Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services\bam\State\UserSettings', 'HKLM:\SYSTEM\CurrentControlSet\Services\bam\UserSettings')) {
        foreach ($v in $k.GetValueNames()) {
            if ($v -notlike '\Device\*') { continue }
            $b = $k.GetValue($v)
            if ($b -isnot [byte[]] -or $b.Length -lt 8) { continue }
            $quand = [DateTime]::FromFileTime([BitConverter]::ToInt64($b, 0))
            if ($quand -lt $GS_Depuis) { continue }
            $c = Convert-Chemin $v
            $lances += [pscustomobject]@{ Brut = $v; Chemin = $c; Quand = $quand; Existe = [bool]($c -and (Test-Path -LiteralPath $c)); AAnalyser = [bool]($c -and $c -notmatch $GS_DossierSysteme) }
        }
    }
    Invoke-Lot @($lances | Where-Object { $_.Existe -and $_.AAnalyser } | ForEach-Object Chemin) 20000
    foreach ($x in $lances) {
        $c = $x.Chemin; $det = ' | lancé le ' + (Format-Date $x.Quand)
        $nom = Get-Nom $x.Brut; $s = Find-CheatNom $nom
        if (-not $c) { $n++; Add-Res Programmes ROUGE ('Lancé depuis un lecteur qui n''est PLUS branche : ' + $nom) ("Typique d'un cheat sur clé USB" + $det + $(if ($s) { " | le nom correspond a $($s.Nom)" })) $x.Brut $(if ($s) { "$($s.Nom) (nom)" }) }
        elseif (Test-SurUsb $c) { $n++; [void](Test-Fichier Programmes $c 'Lancé depuis une clé USB :' 'ROUGE' $det) }
        elseif (-not $x.Existe) {
            if ($s) { $n++; Add-Res (Get-CatSig $s Programmes) ORANGE "$($s.Nom) lancé puis supprimé : $nom" ("le nom correspond a $($s.Nom)" + $det) $c "$($s.Nom) (nom)" }
            elseif ($c -notmatch '(?i)\\(Windows|Program Files[^\\]*|AppData\\Local\\Temp|WindowsApps)\\' -and -not ((Test-OutilCapture $nom) -and $c -match '(?i)\\(Medal|obs-studio)\\')) { $n++; Add-Res Programmes ORANGE ('Programme lancé puis supprimé : ' + $nom) ('A demander au joueur' + $det) $c }
        }
        elseif ($x.AAnalyser -and (Test-Pret $c) -and (Test-Suspect $c) -and -not (Test-Signe $c)) { if (Test-Fichier Programmes $c 'Programme lancé :' '' $det) { $n++ } }
    }
    if (-not $n) { Add-Res Programmes OK "BAM : rien de suspect depuis $GS_Heures h" }

    # Prefetch
    $script:GS_Pf = @([GlowLot]::Lister("$env:windir\Prefetch", 0, '\.pf$', 5000, 5000))
    if ($script:GS_Pf.Count -lt 20) { Add-Res Traces ROUGE "Prefetch presque vide ($($script:GS_Pf.Count) fichiers)" 'Le dossier a probablement été vide pour cacher des traces.' }
    $n = 0
    foreach ($f in ($script:GS_Pf | Where-Object { $_.LastWriteTime -gt $GS_Depuis })) {
        $exe = $f.Name -replace '-[0-9A-F]{8}\.pf$', ''
        $s = Find-CheatNom $exe
        if ($s) { $n++; Add-Res (Get-CatSig $s Programmes) ORANGE "Prefetch : $($s.Nom) lancé ($exe)" ("dernier lancement " + (Format-Date $f.LastWriteTime)) $f.FullName "$($s.Nom) (nom)" }
        elseif ($exe -match $GS_RegexNom -and -not (Test-OutilCapture $exe)) { $n++; Add-Res Programmes ORANGE "Prefetch : $exe" ("nom suspect | dernier lancement " + (Format-Date $f.LastWriteTime)) $f.FullName }
    }
    if (-not $n) { Add-Res Programmes OK "Prefetch : $($script:GS_Pf.Count) fichiers, rien de suspect" }
}

# Fichiers supprimes : un tricheur qui efface son cheat juste avant le SS laisse quand meme des traces.
#  - le journal du disque (NTFS) note chaque fichier supprime ou renomme, avec l'heure ;
#  - le Prefetch de Windows garde le chemin complet des programmes lances (meme supprimes, meme sur une cle retiree).
function Invoke-ScanSupprimes {
    Set-Etape 74 'Fichiers supprimés (journal du disque)'
    if (-not $GS_Admin) { Add-Res Supprimes ORANGE 'Fichiers supprimés non vérifiés' 'Il faut lancer le scan en administrateur.'; return }
    $n = 0
    $maintenant = Get-Date

    # 1. Journal du disque : .jar / .exe / .dll / archives supprimes ou renommes depuis 48 h
    $volumes = @(Get-CimInstance Win32_LogicalDisk)
    foreach ($ld in @($volumes | Where-Object { $_.DriveType -eq 3 -and $_.FileSystem -eq 'NTFS' })) {
        $creation = 0L; $err = $null
        $lignes = [GlowDisque]::JournalUsn($ld.DeviceID, $GS_Depuis.ToFileTime(), '\.(jar|exe|dll|zip|rar|7z|ahk|bat)$', 15, [ref]$creation, [ref]$err)
        if ($null -eq $lignes) { Add-Res Supprimes INFO "Journal du disque $($ld.DeviceID) illisible" $err; continue }
        $cree = $(if ($creation -gt 0) { try { [DateTime]::FromFileTime($creation) } catch { $null } })
        if ($cree -and $cree -gt $GS_Depuis -and $cree -lt $maintenant.AddDays(1) -and $GS_Os.InstallDate -lt $maintenant.AddDays(-7)) {
            $n++; Add-Res Supprimes ROUGE "Journal du disque $($ld.DeviceID) effacé" ("Recréé le " + (Format-Date $cree) + " : quelqu'un a vidé l'historique des fichiers supprimés (technique anti-SS).")
        }
        $vus = New-Object 'System.Collections.Generic.HashSet[string]'; $jars = New-Object System.Collections.Generic.List[string]; $exes = New-Object System.Collections.Generic.List[string]
        foreach ($l in $lignes) {
            $p = $l.Split('|', 4); $nom = $p[2]; $ancien = $p[3]
            if (-not $vus.Add("$($p[0])|$nom|$ancien")) { continue }
            if ($p[0] -eq 'renomme') {
                $s = Find-CheatNom $ancien
                if ($s -or $ancien -match $GS_RegexNom) { $n++; Add-Res Supprimes ROUGE "Fichier de cheat renommé : $ancien -> $nom" ("Renommé pour être caché. $($ld.DeviceID) | " + (Format-Date ([DateTime]::FromFileTime([long]$p[1])))) '' $(if ($s) { "$($s.Nom) (nom)" }) }
                continue
            }
            if (Test-OutilCapture $nom) { continue }
            $estJar = $nom.EndsWith('.jar', 'OrdinalIgnoreCase')
            $s = Find-CheatNom $nom
            if ($s -or $estJar -or $nom -match $GS_RegexNom) {
                $quand = [DateTime]::FromFileTime([long]$p[1]); $det = "$($ld.DeviceID) | " + (Format-Date $quand)
                if ($s) { $n++; Add-Res (Get-CatSig $s Supprimes) ROUGE "$($s.Nom) supprimé : $nom" ("Fichier supprimé ; le nom correspond à $($s.Nom) ($($GS_TypeTexte[$s.Type])). $det") '' "$($s.Nom) (nom)" }
                elseif ($nom -match $GS_RegexNom) { $n++; Add-Res Supprimes ORANGE "Fichier suspect supprimé : $nom" "Nom suspect ('$($Matches[1])'). $det" }
                elseif (($maintenant - $quand).TotalMinutes -lt 60) { $n++; Add-Res Supprimes ORANGE "Mod supprimé juste avant le scan : $nom" ("Supprimé il y a $([int]($maintenant - $quand).TotalMinutes) min : demander au joueur ce que c'était. $det") }
            }
            if ($estJar) { $jars.Add($nom) } elseif ($nom -match '(?i)\.(exe|dll)$') { $exes.Add($nom) }
        }
        if ($jars.Count -or $exes.Count) {
            Add-Res Supprimes INFO "$($ld.DeviceID) : $($jars.Count) .jar et $($exes.Count) .exe/.dll supprimés depuis $GS_Heures h" ((@($jars | Select-Object -Unique -First 15) + @($exes | Select-Object -Unique -First 10)) -join ', ')
        }
        if ($err) { Add-Res Supprimes ORANGE "Journal du disque $($ld.DeviceID) : $err" }
    }

    # 2. Prefetch : chemin complet des programmes lances ces 7 derniers jours (30 jours pour un nom de cheat)
    Set-Etape 78 'Fichiers supprimés (Prefetch)'
    $series = @{}
    foreach ($ld in $volumes) { if ($ld.VolumeSerialNumber) { $series[$ld.VolumeSerialNumber.ToLower()] = $ld.DeviceID } }
    $vus = @{}
    foreach ($pf in @($script:GS_Pf | Where-Object { $_.LastWriteTime -gt $maintenant.AddDays(-30) })) {
        $exe = $pf.Name -replace '-[0-9A-F]{8}\.pf$', ''
        $java = $exe -match '^JAVAW?\.EXE$'
        $recent = $pf.LastWriteTime -gt $maintenant.AddDays(-7)
        $quand = ' | dernier lancement ' + (Format-Date $pf.LastWriteTime)
        foreach ($c in @(try { [GlowDisque]::Prefetch($pf.FullName, $exe, $java) } catch { })) {
            if (-not $c -or $vus[$c] -or $c -notmatch '^\\VOLUME\{[0-9a-f]+-([0-9a-f]{8})\}(\\.*)$') { continue }
            $lettre = $series[$Matches[1]]; $reste = $Matches[2]
            $nom = Get-Nom $reste
            # Java (Minecraft) : DLL / jar charges au demarrage depuis une cle retiree, Temp ou Telechargements
            $charge = $nom -ne $exe
            if ($charge -and $nom -match $GS_RegexDllOk) { continue }
            $vus[$c] = 1
            $plein = $(if ($lettre) { $lettre + $reste } else { $null })
            if (Test-Theseus $plein) { continue } # agent normal du Modrinth App
            $s = Find-CheatNom $nom
            $quoi = $(if ($charge) { "Chargé par Minecraft (Java) au démarrage : $nom" } else { "Programme $nom" })
            if (-not $lettre) {
                if ($recent -or $s) { $n++; Add-Res Supprimes ROUGE "$quoi : lancé depuis un lecteur qui n'est plus branché" ("Clé USB ou disque retiré (Prefetch)$quand$(if ($s) { " | le nom correspond à $($s.Nom)" })") $c $(if ($s) { "$($s.Nom) (nom)" }) }
            } elseif (-not (Test-Path -LiteralPath $plein)) {
                if ($s) { $n++; Add-Res (Get-CatSig $s Supprimes) ROUGE "$($s.Nom) lancé puis supprimé : $nom" ("D'après le Prefetch$quand") $plein "$($s.Nom) (nom)" }
                elseif ($recent -and $plein -notmatch '(?i)\\(Windows|Program Files[^\\]*|ProgramData|AppData\\Local\\Temp|WindowsApps)\\' -and -not (Test-OutilCapture $nom) -and -not (Test-MisAJour $plein)) { $n++; Add-Res Supprimes ORANGE "$quoi : lancé puis supprimé" ("Le fichier n'existe plus$quand") $plein }
            } elseif ($charge -and $plein -match '(?i)\\(temp|downloads|t.l.chargements|desktop|bureau)\\') {
                $n++; [void](Test-Fichier Supprimes $plein "$quoi (dossier anormal) :" 'ORANGE' $quand)
            }
        }
    }
    if (-not $n) { Add-Res Supprimes OK 'Aucun cheat supprimé trouvé' "Journal du disque (48 h) et Prefetch (7 à 30 jours) vérifiés." }
}

# Programme mis a jour (Discord, Medal...) : l'ancienne version est supprimee mais le meme .exe existe a cote
# (ex. Discord\app-1.0.9269\Discord.exe supprime, Discord\app-1.0.9270\Discord.exe present).
function Test-MisAJour([string]$Chemin) {
    $parent = Split-Path (Split-Path $Chemin -Parent) -Parent
    [bool]($parent -and [GlowLot]::Lister($parent, 2, ('^' + [regex]::Escape((Get-Nom $Chemin)) + '$'), 1500, 1).Count)
}

# Script AutoHotkey : un clic en boucle = autoclick
function Test-ScriptAhk($f) {
    $txt = Read-Log $f.FullName 1MB
    $clic = $txt -match '(?im)^\s*(Click|MouseClick|ControlClick)\b|\{(L|R)Button( down| up)?\}|SendInput[^\r\n]*(Click|Button)'
    $boucle = $txt -match '(?im)^\s*(Loop|While|SetTimer)\b'
    $det = 'modifié le ' + (Format-Date $f.LastWriteTime)
    if ($clic -and $boucle) { Add-Res Macros ROUGE "Script AutoHotkey d'autoclick : $($f.Name)" ("Il clique en boucle tout seul. $det") $f.FullName 'Autoclicker (AutoHotkey)' }
    elseif ($clic) { Add-Res Macros ORANGE "Script AutoHotkey qui clique : $($f.Name)" ("Clics automatiques (sans boucle trouvée) : à ouvrir avec le joueur. $det") $f.FullName }
    else { Add-Res Macros INFO "Script AutoHotkey : $($f.Name)" ("Pas de clic automatique trouvé. $det") $f.FullName }
}

# Macros enregistrees dans les logiciels des souris gaming (un clic = plusieurs clics, anti-recul...)
function Invoke-ScanMacros {
    Set-Etape 82 'Macros des souris'
    $n = 0
    # Logitech (G HUB et Logitech Gaming Software) : scripts Lua. Ces fonctions font cliquer / bouger la souris toute seule.
    $ch = [GlowChercheur]::new([string[]]@('PressMouseButton', 'ReleaseMouseButton', 'PressAndReleaseMouseButton', 'MoveMouseRelative', 'OnEvent('))
    foreach ($d in "$env:LOCALAPPDATA\LGHUB", "$env:LOCALAPPDATA\Logitech\Logitech Gaming Software") {
        foreach ($f in [GlowLot]::Lister($d, 4, '\.(db|db-wal|json|lua|xml)$', (Get-Reste 5000), 5000)) {
            $nb = $ch.Fichier($f.FullName, 200MB)
            if ([GlowLot]::Rien($nb)) { continue }
            $clic = $nb[0] + $nb[1] + $nb[2]; $bouge = $nb[3]
            $marque = $(if ($f.FullName -match 'LGHUB') { 'Logitech G HUB' } else { 'Logitech Gaming Software' })
            $n++
            if ($clic) { Add-Res Macros ROUGE "$marque : script qui fait cliquer la souris tout seul" ("Script Lua avec des clics automatiques ($clic) : un autoclick caché dans la souris." + $(if ($bouge) { " Il bouge aussi la souris ($bouge) : anti-recul / aide à la visée possible." })) $f.FullName 'Macro souris (autoclick)' }
            elseif ($bouge) { Add-Res Macros ROUGE "$marque : script qui bouge la souris tout seul" "Script Lua qui déplace la souris ($bouge) : anti-recul / aide à la visée possible." $f.FullName 'Macro souris' }
            else { Add-Res Macros ORANGE "$marque : script Lua" 'Un script est enregistré dans le logiciel de la souris : à regarder avec le joueur.' $f.FullName }
        }
    }
    # Autres marques : fichiers de macros enregistres
    $marques = [ordered]@{
        'Razer Synapse' = @("$env:LOCALAPPDATA\Razer", "$env:ProgramData\Razer")
        'Corsair iCUE'  = @("$env:APPDATA\Corsair", "$env:ProgramData\Corsair")
        'SteelSeries GG' = @("$env:ProgramData\SteelSeries")
        'Bloody'        = @("${env:ProgramFiles(x86)}\Bloody7", "$env:ProgramFiles\Bloody7")
        'Glorious Core' = @("$env:APPDATA\Glorious Core", "$env:LOCALAPPDATA\Glorious Core")
    }
    foreach ($m in $marques.Keys) {
        $fic = @($marques[$m] | ForEach-Object { [GlowLot]::Lister($_, 7, 'chemin:\\macro|macro[^\\]*$', (Get-Reste 4000), 500) } | Sort-Object LastWriteTime -Descending | Select-Object -First 50)
        if (-not $fic.Count) { continue }
        $n++
        $recent = @($fic | Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-30) }).Count
        Add-Res Macros ORANGE "$m : $($fic.Count) fichier(s) de macros" ("Le logiciel de la souris contient des macros ($recent modifiée(s) ces 30 derniers jours). Demande au joueur d'ouvrir $m pour les montrer. | " + (($fic | Select-Object -First 5 | ForEach-Object Name) -join ', ')) $fic[0].DirectoryName 'Macro souris (à vérifier)'
    }
    if (-not $n) { Add-Res Macros OK 'Aucune macro de souris trouvée' 'Logitech, Razer, Corsair, SteelSeries, Bloody, Glorious.' }
}

function Invoke-ScanFichiers {
    Set-Etape 86 'Fichiers ouverts récemment'
    $n = 0
    # Raccourcis "Recent" : fichiers ouverts, meme depuis une cle retiree depuis
    $lecteurs = @{}; foreach ($d in [IO.DriveInfo]::GetDrives()) { $lecteurs[$d.Name.Substring(0, 2).ToUpper()] = "$($d.DriveType)" }
    $sh = New-Object -ComObject WScript.Shell
    foreach ($l in @([GlowLot]::Lister("$env:APPDATA\Microsoft\Windows\Recent", 0, '\.lnk$', 3000, 1000) | Where-Object { $_.LastWriteTime -gt $GS_Depuis })) {
        $c = $sh.CreateShortcut($l.FullName).TargetPath
        if ($c -notmatch '^[A-Za-z]:\\') { continue }
        $det = ' | ouvert le ' + (Format-Date $l.LastWriteTime)
        $exec = $c -match $GS_RegexExec
        $nom = Get-Nom $c; $s = Find-CheatNom $nom; $genre = $lecteurs[$c.Substring(0, 2).ToUpper()]
        if (-not $genre) { $n++; Add-Res Fichiers $(if ($exec) { 'ROUGE' } else { 'ORANGE' }) ('Ouvert depuis un lecteur qui n''existe plus : ' + $nom) ($c + $det) $c $(if ($s) { "$($s.Nom) (nom)" }) }
        elseif (Test-SurUsb $c) { $n++; Add-Res Fichiers $(if ($exec) { 'ROUGE' } else { 'ORANGE' }) ('Ouvert depuis une clé USB : ' + $nom) ($c + $det) $c $(if ($s) { "$($s.Nom) (nom)" }) }
        elseif ($exec -and $genre -eq 'Fixed' -and (Test-Path -LiteralPath $c) -and (Test-Suspect $c) -and ($c -match '(?i)\.jar$' -or -not (Test-Signe $c))) { if (Test-Fichier Fichiers $c 'Fichier ouvert récemment :' '' $det) { $n++ } }
    }

    # Jars / exe / dll dans Telechargements, Bureau, Documents, Temp
    Set-Etape 88 'Téléchargements, Bureau, Documents'
    $telech = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders').'{374DE290-123F-4565-9164-39C4925E467B}'
    if (-not $telech) { $telech = "$env:USERPROFILE\Downloads" }
    # jars et zips : quel que soit leur age (un cheat telecharge il y a un mois compte aussi) ; exe/dll : 30 jours
    $limite = (Get-Date).AddDays(-30); $choix = @(); $sites = @()
    foreach ($r in @($telech, [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'), $env:TEMP) | Where-Object { $_ } | Sort-Object -Unique) {
        if ($r -like '\\*') { Add-Res Fichiers INFO "Dossier réseau non lu : $r"; continue }
        [GlowLot]::Incomplet = $null
        $tous = [GlowLot]::Lister($r, 3, '\.(jar|zip|exe|dll|ahk|rar|7z|msi|bat)$', (Get-Reste 8000), 20000)
        if ([GlowLot]::Incomplet) { Add-Res Fichiers ORANGE "Dossier trop gros pour être fouillé en entier : $r" "$($tous.Count) fichiers regardés." $r }
        $choix += @($tous | Where-Object { ($_.Extension -match '^\.(jar|zip)$' -and $_.Length -lt 200MB) -or ($_.Extension -match '^\.(exe|dll|ahk)$' -and $_.LastWriteTime -gt $limite) } | Sort-Object LastWriteTime -Descending | Select-Object -First 600)
        if ($r -ne $env:TEMP) { $sites += @($tous | Where-Object { $_.Extension -match '^\.(jar|exe|dll|zip|rar|7z|msi|bat)$' } | Select-Object -First 1500) }
    }
    # jars d'abord (les plus courants), du plus recent au plus ancien
    $choix = @($choix | Where-Object { $_.FullName -notmatch $GS_RegexTheseus } | Sort-Object { $_.Extension -ne '.jar' }, @{ Expression = 'LastWriteTime'; Descending = $true })
    Invoke-Lot @($choix | Where-Object Extension -ne '.ahk' | ForEach-Object FullName) 45000
    foreach ($f in $choix) {
        if ($f.Extension -eq '.ahk') { $n++; Test-ScriptAhk $f; continue }
        if (-not (Test-Pret $f.FullName)) { continue }
        $quand = ' | ' + (Format-Date $f.LastWriteTime)
        if ($f.Extension -eq '.zip') { foreach ($t in @((Test-Jar $f.FullName $false).Trouves)) { $n++; Add-Cheat Fichiers $t "Archive zip : $($f.Name)" $f.FullName $quand }; continue }
        if (-not (Test-Suspect $f.FullName) -or ($f.Extension -ne '.jar' -and (Test-Signe $f.FullName))) { continue }
        if (Test-Fichier Fichiers $f.FullName 'Fichier trouvé :' '' $quand) { $n++ }
    }

    # Origine des telechargements : Windows note sur chaque fichier telecharge le site d'ou il vient (Zone.Identifier).
    # Un fichier venu du site d'un cheat = preuve, meme s'il a ete renomme.
    Set-Etape 94 'Origine des téléchargements'
    $origines = 0
    if ($sites.Count) {
        $venus = [GlowLot]::Origines([string[]]@($sites | ForEach-Object FullName), (Get-Reste 10000))
        for ($i = 0; $i -lt $venus.Length; $i++) {
            if ($null -eq $venus[$i]) { continue }
            $origines++
            foreach ($u in $venus[$i].Split('|')) {
                $dom = @($GS_Domaines.Keys | Where-Object { $u -eq $_ -or $u.EndsWith(".$_") } | Select-Object -First 1)
                if (-not $dom.Count) { continue }
                $s = $GS_Domaines[$dom[0]]; $f = $sites[$i]
                $n++; Add-Res (Get-CatSig $s Fichiers) $GS_TypeNiveau[$s.Type] "Téléchargé depuis le site de $($s.Nom) : $($f.Name)" ("Windows a noté que ce fichier vient de $u ($($GS_TypeTexte[$s.Type])) | téléchargé le " + (Format-Date $f.CreationTime)) $f.FullName $s.Nom
                break
            }
        }
    }
    Add-Res Fichiers INFO "Origine des téléchargements : $origines fichier(s) vérifié(s)" 'Site d''origine noté par Windows, comparé aux sites des cheats connus.'

    # Corbeille : chaque fichier supprime ($R...) a une fiche ($I...) avec son nom, son dossier et l'heure de suppression
    Set-Etape 97 'Corbeille'
    foreach ($i in @(Get-Corbeille ('^\$I.*' + ($GS_RegexExec -replace '^\(\?i\)', '')) | Where-Object LastWriteTime -gt $GS_Depuis)) {
        $contenu = Join-Path $i.DirectoryName ('$R' + $i.Name.Substring(2))
        $b = [IO.File]::ReadAllBytes($i.FullName)
        $origine = $(if ($b.Length -gt 28 -and $b[0] -eq 2) { [Text.Encoding]::Unicode.GetString($b, 28, $b.Length - 28) } elseif ($b.Length -gt 24) { [Text.Encoding]::Unicode.GetString($b, 24, $b.Length - 24) }).Split([char]0)[0]
        if (-not (Test-Path -LiteralPath $contenu -PathType Leaf)) { continue }
        $det = ' | supprimé le ' + (Format-Date $i.LastWriteTime) + ' depuis ' + (Split-Path $origine -Parent)
        if (Test-Fichier Fichiers $contenu "Dans la corbeille ($(Get-Nom $origine)) :" $(if ($contenu -match '(?i)\.jar$') { 'ORANGE' } else { 'INFO' }) $det) { $n++ }
    }
    if (-not $n) { Add-Res Fichiers OK 'Rien de suspect' 'Téléchargements, Bureau, Documents, Temp (jars et zips de tout âge, exe des 30 derniers jours), fichiers récents et corbeille.' }
}

# =====================================================================
#  Surveillance en direct (apres le rapport)
#  Pendant que le staff parle au joueur : cle USB branchee / retiree, programme lance (cheat reconnu par son contenu),
#  DLL injectee dans le jeu, Minecraft ferme. Chaque evenement part dans le salon SS. 15 minutes maximum.
# =====================================================================
function Send-Evenement([string]$Type, [string]$Texte) {
    if (-not $GS_Sync.Webhook) { return }
    $json = [ordered]@{ username = 'Glow SMP SS'; content = "📡 $Texte · surv:$Type · cle:$($GS_Sync.Cle)"; allowed_mentions = @{ parse = @() } } | ConvertTo-Json -Compress
    foreach ($essai in 1..3) {
        try { [void](Invoke-RestMethod $GS_Sync.Webhook -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($json)) -ContentType 'application/json; charset=utf-8' -TimeoutSec 10 -ErrorAction Stop); return }
        catch { if ($_.Exception.Response.StatusCode -eq 404) { $GS_Sync.Arret = 'le staff a terminé le screenshare.'; return }; Start-Sleep 2 }
    }
}
function Add-Evenement([string]$Type, [string]$Niveau, [string]$Titre, [string]$Chemin = '', [string]$Cheat = '') {
    Add-Res Surveillance $Niveau $Titre ('à ' + ('{0:HH:mm:ss}' -f (Get-Date))) $Chemin $Cheat
    Send-Evenement $Type ($Titre + $(if ($Chemin) { " ($Chemin)" }))
}
function Get-UsbBranchees { $u = @{}; foreach ($d in @(Get-Disques | Where-Object Bus -eq 7)) { $u["$($d.Lettre) $($d.Modele)"] = 1 }; $u }

function Invoke-Surveillance([int]$Minutes) {
    $jeux = @($script:GS_JeuxPids | Where-Object { Get-Process -Id $_ })
    $usb = Get-UsbBranchees; $pids = @{}; $dlls = @{}
    foreach ($p in @(Get-Process)) { $pids[$p.Id] = 1 }
    foreach ($id in $jeux) { $dlls[$id] = @{}; foreach ($m in @((Get-Process -Id $id).Modules)) { $dlls[$id][$m.FileName] = 1 } }
    Add-Evenement 'debut' INFO 'Surveillance en direct démarrée'
    $fin = (Get-Date).AddMinutes($Minutes)
    while (-not $GS_Sync.Arret) {
        Start-Sleep 3
        if ($GS_Sync.Arret) { return }
        if ((Get-Date) -gt $fin) { Send-Evenement 'fin' "Surveillance terminée : $Minutes minutes écoulées."; $GS_Sync.Arret = "$Minutes minutes écoulées."; return }

        # Cles USB
        $u = Get-UsbBranchees
        foreach ($k in @($u.Keys)) { if (-not $usb.ContainsKey($k)) { Add-Evenement 'usb-branche' ORANGE "Clé USB branchée pendant le SS : $k" } }
        foreach ($k in @($usb.Keys)) { if (-not $u.ContainsKey($k)) { Add-Evenement 'usb-retire' ROUGE "Clé USB retirée pendant le SS : $k" } }
        $usb = $u

        # Minecraft ferme
        foreach ($id in @($jeux)) {
            if (-not (Get-Process -Id $id)) { Add-Evenement 'jeu-ferme' ROUGE "Minecraft fermé pendant le SS (PID $id)"; $jeux = @($jeux | Where-Object { $_ -ne $id }) }
        }

        # DLL injectees dans le jeu pendant le SS
        foreach ($id in @($jeux)) {
            foreach ($m in @((Get-Process -Id $id).Modules)) {
                if (-not $m.FileName -or $dlls[$id].ContainsKey($m.FileName)) { continue }
                $dlls[$id][$m.FileName] = 1
                if ($m.FileName.StartsWith($env:windir, 'OrdinalIgnoreCase') -or $m.FileName -match $GS_RegexDllOk) { continue }
                $tr = @(Find-CheatFichier $m.FileName)
                if ($tr.Count) { Add-Evenement 'cheat' ROUGE "$($tr[0].Sig.Nom) injecté dans le jeu pendant le SS : $($m.ModuleName)" $m.FileName $tr[0].Sig.Nom }
                elseif (-not (Test-Signe $m.FileName)) { Add-Evenement 'injection' ROUGE "DLL injectée dans le jeu pendant le SS : $($m.ModuleName)" $m.FileName }
            }
        }

        # Programmes lances pendant le SS
        foreach ($p in @(Get-Process)) {
            if ($pids.ContainsKey($p.Id)) { continue }
            $pids[$p.Id] = 1
            $x = $p.Path
            if (-not $x) { $x = (Get-CimInstance Win32_Process -Filter "ProcessId=$($p.Id)").ExecutablePath } # programme tout juste lance : chemin pas encore visible autrement
            if (-not $x -or $x -match $GS_DossierSysteme) { continue }
            $tr = @(Find-CheatFichier $x)
            $s = Find-CheatNom $p.Name
            $amovible = @(Get-Disques | Where-Object { $_.Bus -eq 7 -and $x.StartsWith($_.Lettre, 'OrdinalIgnoreCase') }).Count
            if ($tr.Count) { Add-Evenement 'cheat' ROUGE "$($tr[0].Sig.Nom) lancé pendant le SS : $($p.Name)" $x $tr[0].Sig.Nom }
            elseif ($amovible) { Add-Evenement 'programme' ROUGE "Programme lancé depuis une clé USB pendant le SS : $($p.Name)" $x }
            elseif ($s) { Add-Evenement 'programme' ORANGE "Programme au nom de $($s.Nom) lancé pendant le SS : $($p.Name)" $x "$($s.Nom) (nom)" }
            elseif (-not (Test-Signe $x)) { Add-Evenement 'programme' ORANGE "Programme non signé lancé pendant le SS : $($p.Name)" $x }
        }
    }
}

# =====================================================================
#  Lancement du scan
# =====================================================================
# Basse priorite : le scan passe apres le jeu et ne le fait pas lagger
[Threading.Thread]::CurrentThread.Priority = 'BelowNormal'
[GlowLot]::Oublier(); [GlowLot]::Nuage = 0
try {
    foreach ($etape in 'Systeme', 'Traces', 'Usb', 'Jeu', 'Mods', 'Logs', 'Programmes', 'Supprimes', 'Macros', 'Fichiers') {
        # une etape en panne ne doit pas arreter les autres (et un scan incomplet ne doit pas sortir "propre")
        try { & "Invoke-Scan$etape" } catch { Add-Res Systeme ORANGE "Étape « $etape » interrompue" "$($_.Exception.Message) (ligne $($_.InvocationInfo.ScriptLineNumber))" }
    }
    # Le jeu a-t-il ete ferme pendant le scan ?
    foreach ($id in $script:GS_JeuxPids) {
        if (-not (Get-Process -Id $id)) { Add-Res Jeu ROUGE 'Minecraft a été FERME pendant le scan' "Le jeu (PID $id) s'est ferme pendant le SS : esquive de SS ?"; Set-Stat Jeu 'FERME pendant le scan'; Set-Stat JeuDebut $null }
    }
    if ($script:GS_NonFaits) { Add-Res Systeme ORANGE "$($script:GS_NonFaits) fichier(s) non analysé(s)" 'Pas assez de temps (PC lent ou énormément de fichiers) : refaire un scan en cas de doute.' }
    if ([GlowLot]::Nuage) { Add-Res Systeme INFO "$([GlowLot]::Nuage) fichier(s) seulement dans le cloud (OneDrive)" 'Pas présents sur le disque, donc pas lus (les lire obligerait Windows à les télécharger).' }
    Set-Etape 100 'Scan terminé'
} catch {
    if ($GS_Sync) { $GS_Sync.Erreur = "$_" } else { Write-Host "ERREUR : $_" -ForegroundColor Red }
} finally {
    if ($GS_Sync) { $GS_Sync.Fini = $true }
}
# La fenetre demande la surveillance une fois le rapport envoye
if ($GS_Sync) {
    while (-not $GS_Sync.Surveiller -and -not $GS_Sync.Arret) { Start-Sleep -Milliseconds 300 }
    if ($GS_Sync.Surveiller -and -not $GS_Sync.Arret) { try { Invoke-Surveillance $GS_Sync.Surveiller } catch { Add-Res Surveillance ORANGE 'Surveillance interrompue' "$_" } }
}
}   # fin de $GS_CodeScan

# =====================================================================
#  SUIVI EN DIRECT dans le salon SS
#  Le message "Scan en cours" est mis a jour toutes les 10 s par un fil a part : meme si le PC est tres lent,
#  le bot voit que le scan tourne toujours et ne le prend pas pour un PC eteint.
# =====================================================================
$GS_CodeSuivi = {
function Send-Suivi([string]$Etat) {
    if (-not $GS_Sync.Message) { return $true }
    $n = [int][Math]::Floor([Math]::Min(100, $GS_Sync.Pct) / 10)
    $s = [int]((Get-Date) - $GS_Sync.Debut).TotalSeconds
    $texte = switch ($Etat) {
        'fini'  { "❄️ **Scan terminé** en $s s." }
        'ferme' { "🚪 **Fenêtre fermée avant la fin du scan** ($($GS_Sync.Pct) %, après $s s)." }
        default { "❄️ **Scan en cours** " + ('▰' * $n) + ('▱' * (10 - $n)) + " $($GS_Sync.Pct) % · $($GS_Sync.Etape) · $s s" }
    }
    $json = [ordered]@{ content = "$texte`n-# run:$($GS_Sync.Run) · etat:$Etat"; allowed_mentions = @{ parse = @() } } | ConvertTo-Json -Compress
    try { [void](Invoke-RestMethod "$($GS_Sync.Webhook)/messages/$($GS_Sync.Message)" -Method Patch -Body ([Text.Encoding]::UTF8.GetBytes($json)) -ContentType 'application/json; charset=utf-8' -TimeoutSec 6 -ErrorAction Stop); $true }
    catch { $_.Exception.Response.StatusCode -ne 404 } # 404 = SS annule par le staff : plus rien a mettre a jour
}
}
$GS_CodePouls = $GS_CodeSuivi.ToString() + @'

$attente = 4
while (-not $GS_Sync.EtatFinal) {
    for ($i = 0; $i -lt 2 * $attente -and -not $GS_Sync.EtatFinal; $i++) { Start-Sleep -Milliseconds 500 }
    if ($GS_Sync.EtatFinal) { break }
    if (-not (Send-Suivi 'encours')) { return }
    $attente = 10
}
if ($GS_Sync.EtatFinal -eq 'fini') { [void](Send-Suivi 'fini') }
'@

# =====================================================================
#  FENETRE (theme hiver)
# =====================================================================
$GS_Cats = [ordered]@{
    Resume = 'Résumé'; Cheats = 'Cheats identifiés'; Systeme = 'Système'; Traces = 'Effacement de traces'
    Jeu = 'Minecraft / injection'; Mods = 'Mods'; Logs = 'Logs du jeu'; Programmes = 'Programmes'
    Macros = 'Macros / autoclick'; Supprimes = 'Fichiers supprimés'; Usb = 'USB'; Fichiers = 'Fichiers / corbeille'; Surveillance = 'Surveillance en direct'
}
$GS_Icones = @{ Resume = 0xE80F; Cheats = 0xEA18; Systeme = 0xE770; Traces = 0xE74D; Jeu = 0xE7FC; Mods = 0xE7B8; Logs = 0xE8A5; Programmes = 0xE71D; Macros = 0xE962; Supprimes = 0xE81C; Usb = 0xE88E; Fichiers = 0xE8B7; Surveillance = 0xE890 }
$GS_Rang = @{ ROUGE = 0; ORANGE = 1; INFO = 2; OK = 3 }
$GS_Couleurs = @{ ROUGE = '#FF7680'; ORANGE = '#FFBE55'; OK = '#5CE6AA'; INFO = '#93B0DE' }
$GS_Fonds = @{ ROUGE = '#33FF5964'; ORANGE = '#33FFB23E'; OK = '#2B3DD68C'; INFO = '#1F9CC4FF' }
$GS_NivTexte = @{ ROUGE = 'ALERTE'; ORANGE = 'À VÉRIFIER'; OK = 'OK'; INFO = 'INFO' }

$GS_Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Glow SMP SS" Width="1380" Height="880" MinWidth="1120" MinHeight="660"
        WindowStartupLocation="CenterScreen" WindowStyle="None" ResizeMode="CanResize"
        Background="#071430" Foreground="#EAF3FF" FontFamily="Segoe UI" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <WindowChrome.WindowChrome>
    <WindowChrome CaptionHeight="92" ResizeBorderThickness="6" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
  </WindowChrome.WindowChrome>
  <Window.Resources>
    <!-- bouton "bloc" : une tranche plus sombre en bas, comme les lettres du logo -->
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#EAF3FF"/>
      <Setter Property="Background" Value="#1B4286"/>
      <Setter Property="BorderBrush" Value="#0D2450"/>
      <Setter Property="Padding" Value="16,9,16,8"/>
      <Setter Property="Margin" Value="0,0,0,8"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Grid x:Name="Tout">
              <Border Background="{TemplateBinding BorderBrush}" CornerRadius="4" Margin="0,4,0,0"/>
              <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="4" Padding="{TemplateBinding Padding}" Margin="0,0,0,4">
                <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center"/>
              </Border>
              <Border x:Name="Cadre" BorderBrush="#BFE8FF" BorderThickness="0" CornerRadius="4" Margin="0,0,0,4"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Cadre" Property="BorderThickness" Value="1"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Cadre" Property="BorderThickness" Value="2"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Margin" Value="0,3,0,1"/><Setter TargetName="Cadre" Property="Margin" Value="0,3,0,1"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Tout" Property="Opacity" Value="0.42"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BtnFenetre" TargetType="Button">
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="Width" Value="46"/>
      <Setter Property="Height" Value="34"/>
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="10"/>
      <Setter Property="Tag" Value="#33FFFFFF"/>
      <Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="Transparent"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Etiquette" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#93B0DE"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="FontWeight" Value="Bold"/>
    </Style>
    <Style x:Key="Icone" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="HorizontalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="Puce" TargetType="Border">
      <Setter Property="Background" Value="#A60A2458"/>
      <Setter Property="CornerRadius" Value="4"/>
      <Setter Property="Padding" Value="11,6"/>
      <Setter Property="Margin" Value="0,0,8,0"/>
    </Style>
    <Style x:Key="Carte" TargetType="Border">
      <Setter Property="Background" Value="#0F2654"/>
      <Setter Property="BorderBrush" Value="#091A3D"/>
      <Setter Property="BorderThickness" Value="0,0,0,4"/>
      <Setter Property="CornerRadius" Value="4"/>
      <Setter Property="Padding" Value="16,13,14,11"/>
      <Setter Property="Margin" Value="0,0,12,0"/>
    </Style>
    <Style x:Key="Chiffre" TargetType="TextBlock">
      <Setter Property="FontSize" Value="26"/>
      <Setter Property="FontWeight" Value="Black"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="10"/>
      <Setter Property="MinWidth" Value="10"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True" Focusable="False">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb">
                      <Border x:Name="T" Background="#2A5299" CornerRadius="2" Margin="3,0,1,0"/>
                      <ControlTemplate.Triggers>
                        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="T" Property="Background" Value="#7CCBFF"/></Trigger>
                      </ControlTemplate.Triggers>
                    </ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Border x:Name="Racine">
    <Grid>
      <Grid.RowDefinitions><RowDefinition Height="92"/><RowDefinition/></Grid.RowDefinitions>

      <!-- CORPS -->
      <Grid Grid.Row="1">
        <Grid.Background>
          <LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#0C2352" Offset="0"/><GradientStop Color="#071430" Offset="0.45"/></LinearGradientBrush>
        </Grid.Background>
        <Grid.ColumnDefinitions><ColumnDefinition Width="246"/><ColumnDefinition/></Grid.ColumnDefinitions>

        <Border Background="#59050F26">
          <DockPanel>
            <Border DockPanel.Dock="Bottom" Margin="14" Padding="14,12" CornerRadius="4" Background="#0D3A3F">
              <StackPanel>
                <StackPanel Orientation="Horizontal">
                  <TextBlock Style="{StaticResource Icone}" Text="&#xEA18;" Foreground="#5CE6AA" FontSize="14"/>
                  <TextBlock Text="Lecture seule" Foreground="#5CE6AA" FontSize="13" FontWeight="Bold" Margin="8,0,0,0"/>
                </StackPanel>
                <TextBlock TextWrapping="Wrap" Foreground="#BFE3DA" FontSize="12" Margin="0,6,0,0"
                           Text="Rien n'est modifié, installé ni supprimé. Seuls le rapport (dans ton salon SS) et les empreintes des mods (à Modrinth) sont envoyés. L'antivirus n'est pas touché."/>
              </StackPanel>
            </Border>
            <ListBox x:Name="Nav" Margin="0,38,0,0" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" HorizontalContentAlignment="Stretch">
              <ListBox.ItemContainerStyle>
                <Style TargetType="ListBoxItem">
                  <Setter Property="Cursor" Value="Hand"/>
                  <Setter Property="Template">
                    <Setter.Value>
                      <ControlTemplate TargetType="ListBoxItem">
                        <Border x:Name="Bd" Background="Transparent" CornerRadius="4" Margin="12,1,12,1" Padding="12,8,8,8">
                          <ContentPresenter/>
                        </Border>
                        <ControlTemplate.Triggers>
                          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#14326B"/></Trigger>
                          <Trigger Property="IsSelected" Value="True"><Setter TargetName="Bd" Property="Background" Value="#1F56AE"/></Trigger>
                        </ControlTemplate.Triggers>
                      </ControlTemplate>
                    </Setter.Value>
                  </Setter>
                </Style>
              </ListBox.ItemContainerStyle>
              <ListBox.ItemTemplate>
                <DataTemplate>
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="27"/><ColumnDefinition/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                    <TextBlock Text="{Binding Icone}" FontFamily="Segoe MDL2 Assets" FontSize="14" Foreground="{Binding IconeCouleur}" VerticalAlignment="Center" HorizontalAlignment="Left"/>
                    <TextBlock Grid.Column="1" Text="{Binding Nom}" Foreground="#EAF3FF" FontSize="13.5" VerticalAlignment="Center"/>
                    <Border Grid.Column="2" Visibility="{Binding RougeVis}" Background="#D9384A" CornerRadius="3" Padding="6,1" Margin="5,0,0,0">
                      <TextBlock Text="{Binding Rouge}" Foreground="#FFFFFF" FontSize="11" FontWeight="Bold"/>
                    </Border>
                    <Border Grid.Column="3" Visibility="{Binding OrangeVis}" Background="#FFBE55" CornerRadius="3" Padding="6,1" Margin="4,0,0,0">
                      <TextBlock Text="{Binding Orange}" Foreground="#3A2204" FontSize="11" FontWeight="Bold"/>
                    </Border>
                  </Grid>
                </DataTemplate>
              </ListBox.ItemTemplate>
            </ListBox>
          </DockPanel>
        </Border>

        <Grid Grid.Column="1" Margin="26,40,20,12">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions>

          <!-- VERDICT + ACTIONS -->
          <Grid Margin="0,0,6,0">
            <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="214"/></Grid.ColumnDefinitions>
            <Border x:Name="BoxVerdict" Margin="0,0,16,0" CornerRadius="4" BorderThickness="0,0,0,5" BorderBrush="#2F7FE0" Background="#143470">
              <Grid ClipToBounds="True">
                <Canvas Height="26" VerticalAlignment="Top" IsHitTestVisible="False"><Path Fill="#8FC9F5" Data="M35,10h5v5h-5zM60,10h5v5h-5zM190,10h5v5h-5zM260,10h5v5h-5zM290,10h5v5h-5zM320,10h5v5h-5zM385,10h5v5h-5zM400,10h5v5h-5zM435,10h5v5h-5zM445,10h5v5h-5zM495,10h5v5h-5zM535,10h5v5h-5zM580,10h5v5h-5zM610,10h5v5h-5zM660,10h5v5h-5zM705,10h5v5h-5zM785,10h5v5h-5zM855,10h10v5h-10zM970,10h10v5h-10zM1000,10h5v5h-5zM1025,10h5v5h-5zM1050,10h5v5h-5zM1080,10h5v5h-5zM1155,10h5v5h-5zM1210,10h10v5h-10zM1265,10h5v5h-5zM1285,10h5v5h-5zM1330,10h5v5h-5zM1360,10h5v5h-5zM1370,10h5v5h-5zM1380,10h10v5h-10zM1435,10h5v5h-5zM1465,10h5v5h-5zM1580,10h5v5h-5zM1615,10h5v5h-5zM1665,10h5v5h-5zM1690,10h10v5h-10zM1720,10h10v5h-10zM1745,10h5v5h-5zM1785,10h5v5h-5zM1860,10h5v5h-5zM1905,10h5v5h-5zM1990,10h5v5h-5zM2005,10h5v5h-5zM190,15h5v5h-5zM290,15h5v5h-5zM435,15h5v5h-5zM445,15h5v5h-5zM535,15h5v5h-5zM660,15h5v5h-5zM785,15h5v5h-5zM855,15h5v5h-5zM970,15h5v5h-5zM1080,15h5v5h-5zM1210,15h10v5h-10zM1330,15h5v5h-5zM1380,15h5v5h-5zM1615,15h5v5h-5zM1665,15h5v5h-5zM1745,15h5v5h-5zM1905,15h5v5h-5zM2005,15h5v5h-5z"/><Path Fill="#A9C2EA" Data="M0,5h2100v5h-2100z"/><Path Fill="#F6FAFF" Data="M0,0h2100v5h-2100z"/></Canvas>
                <Grid Margin="22,34,24,16">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition/></Grid.ColumnDefinitions>
                  <Border x:Name="RondVerdict" Width="68" Height="68" CornerRadius="4" Background="#2E7CCBFF" VerticalAlignment="Center">
                    <TextBlock x:Name="IconeVerdict" Style="{StaticResource Icone}" Text="&#xE721;" FontSize="30" Foreground="#9ADAFF"/>
                  </Border>
                  <StackPanel Grid.Column="1" Margin="20,0,0,0" VerticalAlignment="Center">
                    <TextBlock x:Name="TxtVerdict" Text="Scan en cours" FontSize="30" FontWeight="Black" Foreground="#FFFFFF"/>
                    <TextBlock x:Name="TxtVerdictDetail" Text="Garde Minecraft ouvert pendant tout le scan." Foreground="#C9DCFA" FontSize="13.5" TextWrapping="Wrap" Margin="0,2,0,0"/>
                    <Grid Margin="0,14,0,0">
                      <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                      <!-- largeur en proportions (etoiles) : la barre suit la taille de la fenetre -->
                      <Grid x:Name="BarreGrille" Height="10" VerticalAlignment="Center">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="0*"/><ColumnDefinition Width="100*"/></Grid.ColumnDefinitions>
                        <Border Grid.ColumnSpan="2" Background="#0A1D45" CornerRadius="2"/>
                        <Border CornerRadius="2" Background="#7CCBFF" BorderBrush="#DDF3FF" BorderThickness="0,3,0,0"/>
                      </Grid>
                      <TextBlock x:Name="TxtPct" Grid.Column="1" Text="0 %" Foreground="#FFFFFF" FontFamily="Consolas" FontSize="13" Margin="12,0,0,0" VerticalAlignment="Center" MinWidth="42" TextAlignment="Right"/>
                    </Grid>
                    <TextBlock x:Name="TxtStatut" Text="Démarrage" Foreground="#A9C6F2" FontSize="12.5" Margin="0,7,0,0" TextTrimming="CharacterEllipsis"/>
                  </StackPanel>
                </Grid>
              </Grid>
            </Border>
            <StackPanel Grid.Column="1" VerticalAlignment="Center">
              <Button x:Name="BtnCopier" IsEnabled="False" Background="#FFE36B" BorderBrush="#D9791F" Foreground="#3A1E06" ToolTip="Copie le rapport complet : colle-le à Claude ou au staff pour vérification.">
                <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Icone}" Text="&#xE8C8;"/><TextBlock Text="Copier pour analyse" Margin="10,0,0,0" FontWeight="Bold"/></StackPanel>
              </Button>
              <Button x:Name="BtnOuvrir" IsEnabled="False">
                <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Icone}" Text="&#xE8A5;" Foreground="#9ADAFF"/><TextBlock Text="Ouvrir le rapport" Margin="10,0,0,0"/></StackPanel>
              </Button>
              <Button x:Name="BtnRelancer" IsEnabled="False">
                <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Icone}" Text="&#xE72C;" Foreground="#9ADAFF"/><TextBlock Text="Relancer le scan" Margin="10,0,0,0"/></StackPanel>
              </Button>
            </StackPanel>
          </Grid>

          <!-- CHIFFRES -->
          <UniformGrid Grid.Row="1" Columns="5" Margin="0,14,-6,0">
            <Border Style="{StaticResource Carte}"><StackPanel><TextBlock x:Name="StatRouge" Text="0" Style="{StaticResource Chiffre}" Foreground="#FF7680"/><TextBlock Text="Alertes" Foreground="#A9C6F2" FontSize="12.5"/></StackPanel></Border>
            <Border Style="{StaticResource Carte}"><StackPanel><TextBlock x:Name="StatOrange" Text="0" Style="{StaticResource Chiffre}" Foreground="#FFBE55"/><TextBlock Text="À vérifier" Foreground="#A9C6F2" FontSize="12.5"/></StackPanel></Border>
            <Border Style="{StaticResource Carte}"><StackPanel><TextBlock x:Name="StatCheats" Text="0" Style="{StaticResource Chiffre}" Foreground="#FFE36B"/><TextBlock x:Name="StatCheatsNoms" Text="Cheats identifiés" Foreground="#A9C6F2" FontSize="12.5" TextTrimming="CharacterEllipsis"/></StackPanel></Border>
            <Border Style="{StaticResource Carte}"><StackPanel><TextBlock x:Name="StatMods" Text="-" Style="{StaticResource Chiffre}"/><TextBlock Text="Mods fouillés" Foreground="#A9C6F2" FontSize="12.5"/></StackPanel></Border>
            <Border Style="{StaticResource Carte}"><StackPanel><TextBlock x:Name="StatUsb" Text="-" Style="{StaticResource Chiffre}"/><TextBlock Text="Clés USB connues" Foreground="#A9C6F2" FontSize="12.5"/></StackPanel></Border>
          </UniformGrid>

          <Grid Grid.Row="2" Margin="0,22,6,10">
            <TextBlock x:Name="TxtVue" Text="À examiner avec le joueur" FontWeight="Bold" FontSize="17" VerticalAlignment="Center"/>
            <TextBlock x:Name="TxtNb" HorizontalAlignment="Right" VerticalAlignment="Center" Foreground="#93B0DE" FontSize="12.5"/>
          </Grid>

          <ListBox x:Name="Liste" Grid.Row="3" Background="Transparent" BorderThickness="0"
                   ScrollViewer.HorizontalScrollBarVisibility="Disabled" VirtualizingPanel.ScrollUnit="Pixel" HorizontalContentAlignment="Stretch">
            <ListBox.ItemContainerStyle>
              <Style TargetType="ListBoxItem">
                <Setter Property="Template">
                  <Setter.Value>
                    <ControlTemplate TargetType="ListBoxItem">
                      <Border x:Name="Bd" Background="#0F2654" CornerRadius="4" Margin="0,0,6,8">
                        <ContentPresenter/>
                      </Border>
                      <ControlTemplate.Triggers>
                        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#143168"/></Trigger>
                        <Trigger Property="IsSelected" Value="True"><Setter TargetName="Bd" Property="Background" Value="#183A7C"/></Trigger>
                      </ControlTemplate.Triggers>
                    </ControlTemplate>
                  </Setter.Value>
                </Setter>
              </Style>
            </ListBox.ItemContainerStyle>
            <ListBox.ItemTemplate>
              <DataTemplate>
                <StackPanel Margin="16,12,18,13">
                  <StackPanel Orientation="Horizontal">
                    <Border Background="{Binding NiveauFond}" CornerRadius="3" Padding="8,2" Margin="0,0,8,0">
                      <TextBlock Text="{Binding NiveauTxt}" Foreground="{Binding Couleur}" FontSize="11" FontWeight="Bold"/>
                    </Border>
                    <Border Visibility="{Binding BadgeVis}" Background="#FFE36B" CornerRadius="3" Padding="8,2" Margin="0,0,8,0">
                      <TextBlock Text="{Binding Cheat}" Foreground="#3A1E06" FontWeight="Bold" FontSize="11.5"/>
                    </Border>
                    <TextBlock Text="{Binding CatNom}" Foreground="#93B0DE" FontSize="12" VerticalAlignment="Center"/>
                  </StackPanel>
                  <TextBlock Text="{Binding Titre}" Margin="0,8,0,0" FontSize="15" FontWeight="SemiBold" Foreground="#FFFFFF" TextWrapping="Wrap"/>
                  <TextBlock Text="{Binding Detail}" Visibility="{Binding DetailVis}" Foreground="#B7CCEE" FontSize="12.5" TextWrapping="Wrap" Margin="0,4,0,0"/>
                  <TextBlock Text="{Binding Chemin}" Visibility="{Binding CheminVis}" Foreground="#8FD4FB" FontFamily="Consolas" FontSize="12" TextWrapping="Wrap" Margin="0,6,0,0" LineHeight="18"/>
                </StackPanel>
              </DataTemplate>
            </ListBox.ItemTemplate>
          </ListBox>

          <Grid Grid.Row="4" Margin="0,8,6,0">
            <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBlock x:Name="TxtPied" Foreground="#93B0DE" FontSize="12.5" TextTrimming="CharacterEllipsis"/>
            <TextBlock Grid.Column="1" Foreground="#7E9BCB" FontSize="12" Margin="16,0,0,0" Text="Double-clic : ouvrir l'emplacement. Clic droit : copier la ligne."/>
          </Grid>
        </Grid>
      </Grid>

      <!-- EN-TETE : la banniere d'hiver du serveur (rayons, flocons carres, neige qui coule sur le corps) -->
      <Grid>
        <Grid ClipToBounds="True">
          <Grid.Background>
            <RadialGradientBrush Center="0.5,0.55" GradientOrigin="0.5,0.55" RadiusX="0.62" RadiusY="2.6">
              <GradientStop Color="#58BDFB" Offset="0"/><GradientStop Color="#2E86EC" Offset="0.45"/><GradientStop Color="#0F419E" Offset="1"/>
            </RadialGradientBrush>
          </Grid.Background>
          <Canvas HorizontalAlignment="Center" VerticalAlignment="Center" Width="0" Height="0"><Path Fill="#FFFFFF" Opacity="0.1" Data="M0,0L2600,0 2561,451zM0,0L2443,889 2252,1300zM0,0L1992,1671 1671,1992zM0,0L1300,2252 889,2443zM0,0L451,2561 0,2600zM0,0L-451,2561 -889,2443zM0,0L-1300,2252 -1671,1992zM0,0L-1992,1671 -2252,1300zM0,0L-2443,889 -2561,451zM0,0L-2600,0 -2561,-451zM0,0L-2443,-889 -2252,-1300zM0,0L-1992,-1671 -1671,-1992zM0,0L-1300,-2252 -889,-2443zM0,0L-451,-2561 0,-2600zM0,0L451,-2561 889,-2443zM0,0L1300,-2252 1671,-1992zM0,0L1992,-1671 2252,-1300zM0,0L2443,-889 2561,-451z"/></Canvas>
          <Canvas><Path Fill="#FFFFFF" Opacity="0.85" Data="M704,87h7v7h-7zM1664,88h7v7h-7zM894,65h7v7h-7zM39,70h4v4h-4zM455,39h3v3h-3zM793,29h6v6h-6zM1307,88h7v7h-7zM77,23h4v4h-4zM809,30h3v3h-3zM1611,5h7v7h-7zM45,78h6v6h-6zM2544,66h7v7h-7zM1947,34h6v6h-6zM1237,52h3v3h-3zM551,1h4v4h-4zM302,30h3v3h-3zM2384,32h4v4h-4zM511,56h3v3h-3zM444,70h6v6h-6zM1163,63h6v6h-6zM1806,7h3v3h-3zM410,0h6v6h-6zM1008,19h7v7h-7zM1032,40h7v7h-7zM1714,82h4v4h-4zM2245,70h7v7h-7zM1695,20h4v4h-4zM1214,64h4v4h-4zM2189,37h7v7h-7zM1892,43h4v4h-4zM1062,9h3v3h-3zM77,52h4v4h-4zM1065,7h7v7h-7zM1067,70h4v4h-4z"/><Path Fill="#FFFFFF" Opacity="0.5" Data="M1782,63h7v7h-7zM1381,85h3v3h-3zM1516,18h6v6h-6zM874,25h7v7h-7zM1854,54h6v6h-6zM188,36h6v6h-6zM1433,23h4v4h-4zM2533,25h6v6h-6zM741,39h7v7h-7zM2271,24h4v4h-4zM2016,75h6v6h-6zM1354,69h3v3h-3zM934,31h3v3h-3zM1964,68h7v7h-7zM1261,17h3v3h-3zM2279,22h4v4h-4zM1847,44h3v3h-3zM299,45h3v3h-3zM592,25h3v3h-3zM1,60h7v7h-7zM199,15h3v3h-3zM192,38h4v4h-4zM362,79h6v6h-6zM2215,43h3v3h-3zM2017,5h4v4h-4zM116,56h7v7h-7zM169,5h4v4h-4zM2004,84h7v7h-7zM155,8h3v3h-3zM1699,57h4v4h-4zM2215,28h4v4h-4zM2458,18h4v4h-4zM1694,39h7v7h-7zM1605,81h4v4h-4z"/><Path Fill="#FFFFFF" Opacity="0.28" Data="M515,57h7v7h-7zM1017,72h7v7h-7zM2422,42h6v6h-6zM1400,2h6v6h-6zM1591,70h4v4h-4zM264,43h7v7h-7zM1217,4h7v7h-7zM2332,16h6v6h-6zM2109,0h4v4h-4zM1379,77h7v7h-7zM656,49h3v3h-3zM1513,23h3v3h-3zM2505,3h3v3h-3zM1450,45h4v4h-4zM67,42h4v4h-4zM1462,35h6v6h-6zM699,87h6v6h-6zM1465,74h3v3h-3zM2283,52h6v6h-6zM1573,8h6v6h-6zM977,61h3v3h-3zM1781,75h6v6h-6zM938,25h6v6h-6zM990,2h7v7h-7zM493,52h3v3h-3zM874,37h3v3h-3zM659,77h6v6h-6zM1411,48h6v6h-6zM857,62h3v3h-3zM1879,6h7v7h-7zM537,78h7v7h-7zM325,27h6v6h-6zM1560,36h4v4h-4zM1078,21h6v6h-6z"/></Canvas>
        </Grid>
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <StackPanel Orientation="Horizontal" Margin="16,0,0,0" VerticalAlignment="Center">
            <Viewbox Height="70">
              <Canvas Width="100" Height="126">
                <Polygon Points="19,60 81,60 88,104 12,104" Fill="#FFE97A"/>
                <Polygon Points="19,60 50,60 14,92" Fill="#FFF7C9"/>
                <Polygon Points="81,60 81,78 56,104 34,104" Fill="#FFF3AE"/>
                <Polygon Points="12,104 88,104 78,118 22,118" Fill="#FF9C2C"/>
                <Path Fill="#5C3A10" Data="M32,72h10v16h-11z"/><Path Fill="#9C7A33" Data="M62,72h10l1,16h-10z"/>
                <Path Fill="#FFFFFF" Data="M37,72h6v8h-6zM67,72h5v8h-5z"/>
                <Path Fill="#9C7A33" Data="M41,89h5v5h-5zM55,89h5v5h-5zM45,94h11v5h-11z"/>
                <Path Fill="#4A93F2" Data="M26,18h48v7h6v18h-62v-18h8z"/><Path Fill="#6FC0FF" Data="M26,18h12v7h-6v18h-14v-18h8z"/>
                <Path Fill="#FFFFFF" Data="M22,30h58v5h-58zM29,25h6v15h-6zM42,25h6v15h-6zM55,25h6v15h-6zM68,25h6v15h-6z"/>
                <Path Fill="#3F83E0" Data="M12,43h76v17h-76z"/><Path Fill="#73C0FF" Data="M12,43h9v12h-9zM30,43h9v12h-9zM48,43h9v12h-9zM66,43h9v12h-9z"/>
                <Path Fill="#1A4DAE" Data="M12,55h76v6h-76z"/>
                <Path Fill="#FFFFFF" Data="M39,0h20v5h5v13h-28v-13h3z"/><Path Fill="#D3E3F8" Data="M52,9h12v9h-18v-4h6z"/>
              </Canvas>
            </Viewbox>
            <Viewbox Height="50" Margin="10,4,0,0"><Canvas Width="56" Height="13"><Path Fill="#5C2C0C" Data="M1,1h10v1h-10zM15,1h10v1h-10zM27,1h4v1h-4zM0,2h11v1h-11zM14,2h11v1h-11zM27,2h4v1h-4zM0,3h11v1h-11zM14,3h11v1h-11zM27,3h4v1h-4zM0,4h11v1h-11zM14,4h17v1h-17zM0,5h11v1h-11zM14,5h17v1h-17zM0,6h11v1h-11zM14,6h17v1h-17zM0,7h31v1h-31zM0,8h31v1h-31zM0,9h31v1h-31zM0,10h30v1h-30zM1,11h20v1h-20zM22,11h8v1h-8z"/><Path Fill="#E8842A" Data="M2,3h5v1h-5zM8,3h2v1h-2zM16,3h4v1h-4zM22,3h2v1h-2zM28,3h2v1h-2zM1,4h6v1h-6zM8,4h2v1h-2zM15,4h6v1h-6zM22,4h2v1h-2zM28,4h2v1h-2zM1,5h2v1h-2zM8,5h2v1h-2zM15,5h2v1h-2zM19,5h2v1h-2zM22,5h2v1h-2zM28,5h2v1h-2zM1,6h2v1h-2zM4,6h3v1h-3zM8,6h2v1h-2zM15,6h2v1h-2zM19,6h2v1h-2zM22,6h2v1h-2zM25,6h2v1h-2zM28,6h2v1h-2zM1,7h2v1h-2zM4,7h3v1h-3zM8,7h2v1h-2zM15,7h2v1h-2zM19,7h2v1h-2zM22,7h2v1h-2zM25,7h2v1h-2zM28,7h2v1h-2zM1,8h2v1h-2zM5,8h2v1h-2zM8,8h2v1h-2zM15,8h2v1h-2zM19,8h2v1h-2zM22,8h8v1h-8zM1,9h6v1h-6zM8,9h6v1h-6zM15,9h6v1h-6zM23,9h6v1h-6zM2,10h5v1h-5zM8,10h6v1h-6zM16,10h4v1h-4zM23,10h2v1h-2zM27,10h2v1h-2z"/><Path Fill="#FFE36B" Data="M2,2h5v1h-5zM8,2h2v1h-2zM16,2h4v1h-4zM22,2h2v1h-2zM28,2h2v1h-2zM1,3h6v1h-6zM8,3h2v1h-2zM15,3h6v1h-6zM22,3h2v1h-2zM28,3h2v1h-2zM1,4h2v1h-2zM8,4h2v1h-2zM15,4h2v1h-2zM19,4h2v1h-2zM22,4h2v1h-2zM28,4h2v1h-2zM1,5h2v1h-2zM4,5h3v1h-3zM8,5h2v1h-2zM15,5h2v1h-2zM19,5h2v1h-2zM22,5h2v1h-2zM25,5h2v1h-2zM28,5h2v1h-2zM1,6h2v1h-2zM4,6h3v1h-3zM8,6h2v1h-2zM15,6h2v1h-2zM19,6h2v1h-2zM22,6h2v1h-2zM25,6h2v1h-2zM28,6h2v1h-2zM1,7h2v1h-2zM5,7h2v1h-2zM8,7h2v1h-2zM15,7h2v1h-2zM19,7h2v1h-2zM22,7h8v1h-8zM1,8h6v1h-6zM8,8h6v1h-6zM15,8h6v1h-6zM23,8h6v1h-6zM2,9h5v1h-5zM8,9h6v1h-6zM16,9h4v1h-4zM23,9h2v1h-2zM27,9h2v1h-2z"/><Path Fill="#FFF4B8" Data="M2,2h1v1h-1zM28,2h1v1h-1zM1,3h1v1h-1zM23,3h1v1h-1zM9,4h1v1h-1zM22,4h2v1h-2zM8,5h2v1h-2zM22,5h2v1h-2zM25,5h1v1h-1zM8,6h2v1h-2zM20,6h1v1h-1zM22,6h2v1h-2zM6,7h1v1h-1zM8,7h2v1h-2zM19,7h2v1h-2zM22,7h2v1h-2zM5,8h2v1h-2zM8,8h2v1h-2zM18,8h3v1h-3zM4,9h3v1h-3zM8,9h1v1h-1zM17,9h3v1h-3z"/><Path Fill="#8FD4FB" Data="M2,4h1v1h-1zM22,4h1v1h-1zM20,5h1v1h-1zM25,7h1v1h-1zM27,9h1v1h-1z"/><Path Fill="#FFFFFF" Data="M2,2h5v1h-5zM8,2h2v1h-2zM16,2h4v1h-4zM22,2h2v1h-2zM28,2h2v1h-2zM1,3h2v1h-2zM4,3h1v1h-1zM9,3h1v1h-1zM15,3h1v1h-1zM18,3h1v1h-1zM20,3h1v1h-1zM22,3h1v1h-1zM29,3h1v1h-1zM1,4h1v1h-1zM20,4h1v1h-1zM25,5h2v1h-2zM25,6h1v1h-1zM24,7h1v1h-1zM27,7h1v1h-1zM10,8h4v1h-4zM27,8h1v1h-1zM13,9h1v1h-1z"/><Path Fill="#22304F" Data="M33,1h10v1h-10zM45,1h10v1h-10zM32,2h24v1h-24zM32,3h24v1h-24zM32,4h24v1h-24zM32,5h24v1h-24zM32,6h24v1h-24zM32,7h24v1h-24zM32,8h11v1h-11zM45,8h11v1h-11zM32,9h11v1h-11zM45,9h10v1h-10zM32,10h11v1h-11zM45,10h7v1h-7zM32,11h11v1h-11zM45,11h7v1h-7z"/><Path Fill="#7FA3BC" Data="M34,3h5v1h-5zM40,3h2v1h-2zM46,3h2v1h-2zM49,3h5v1h-5zM33,4h6v1h-6zM40,4h3v1h-3zM45,4h3v1h-3zM49,4h6v1h-6zM33,5h2v1h-2zM40,5h8v1h-8zM49,5h2v1h-2zM53,5h2v1h-2zM33,6h5v1h-5zM40,6h2v1h-2zM43,6h2v1h-2zM46,6h2v1h-2zM49,6h2v1h-2zM53,6h2v1h-2zM34,7h5v1h-5zM40,7h2v1h-2zM46,7h2v1h-2zM49,7h6v1h-6zM37,8h2v1h-2zM40,8h2v1h-2zM46,8h2v1h-2zM49,8h5v1h-5zM33,9h6v1h-6zM40,9h2v1h-2zM46,9h2v1h-2zM49,9h2v1h-2zM33,10h5v1h-5zM40,10h2v1h-2zM46,10h2v1h-2zM49,10h2v1h-2z"/><Path Fill="#FFFFFF" Data="M34,2h5v1h-5zM40,2h2v1h-2zM46,2h2v1h-2zM49,2h5v1h-5zM33,3h6v1h-6zM40,3h3v1h-3zM45,3h3v1h-3zM49,3h6v1h-6zM33,4h2v1h-2zM40,4h8v1h-8zM49,4h2v1h-2zM53,4h2v1h-2zM33,5h5v1h-5zM40,5h2v1h-2zM43,5h2v1h-2zM46,5h2v1h-2zM49,5h2v1h-2zM53,5h2v1h-2zM34,6h5v1h-5zM40,6h2v1h-2zM46,6h2v1h-2zM49,6h6v1h-6zM37,7h2v1h-2zM40,7h2v1h-2zM46,7h2v1h-2zM49,7h5v1h-5zM33,8h6v1h-6zM40,8h2v1h-2zM46,8h2v1h-2zM49,8h2v1h-2zM33,9h5v1h-5zM40,9h2v1h-2zM46,9h2v1h-2zM49,9h2v1h-2z"/><Path Fill="#D3DEFB" Data="M37,7h2v1h-2zM40,7h2v1h-2zM46,7h2v1h-2zM49,7h5v1h-5zM33,8h6v1h-6zM40,8h2v1h-2zM46,8h2v1h-2zM49,8h2v1h-2zM33,9h5v1h-5zM40,9h2v1h-2zM46,9h2v1h-2zM49,9h2v1h-2z"/></Canvas></Viewbox>
          </StackPanel>
          <StackPanel Grid.Column="1" Orientation="Horizontal" HorizontalAlignment="Center" VerticalAlignment="Center">
            <Border Style="{StaticResource Puce}"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Icone}" Text="&#xE7F4;" Foreground="#9ADAFF"/><TextBlock x:Name="TxtMachine" Margin="8,0,0,0" FontSize="12.5"/></StackPanel></Border>
            <Border Style="{StaticResource Puce}"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Icone}" Text="&#xE72E;" Foreground="#9ADAFF"/><TextBlock x:Name="TxtDroits" Margin="8,0,0,0" FontSize="12.5" Text="..."/></StackPanel></Border>
            <Border Style="{StaticResource Puce}"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Icone}" Text="&#xE7FC;" Foreground="#9ADAFF"/><TextBlock x:Name="TxtJeu" Margin="8,0,0,0" FontSize="12.5" Text="Minecraft : ..."/></StackPanel></Border>
            <Border Style="{StaticResource Puce}"><TextBlock x:Name="TxtVersion" FontSize="12.5" Foreground="#C9DCFA"/></Border>
          </StackPanel>
          <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Top">
            <Button x:Name="BtnMin" Style="{StaticResource BtnFenetre}" Content="&#xE921;"/>
            <Button x:Name="BtnMax" Style="{StaticResource BtnFenetre}" Content="&#xE922;"/>
            <Button x:Name="BtnFermer" Style="{StaticResource BtnFenetre}" Tag="#E81123" Content="&#xE8BB;"/>
          </StackPanel>
        </Grid>
      </Grid>
      <Grid Grid.Row="1" Height="36" VerticalAlignment="Top" ClipToBounds="True" IsHitTestVisible="False"><Canvas><Path Fill="#8FC9F5" Data="M78,12h6v6h-6zM378,12h6v6h-6zM414,12h6v6h-6zM684,12h6v6h-6zM804,12h6v6h-6zM882,12h12v6h-12zM900,12h6v6h-6zM1080,12h6v6h-6zM1116,12h6v6h-6zM1176,12h6v6h-6zM1350,12h6v6h-6zM1392,12h6v6h-6zM1422,12h6v6h-6zM1506,12h6v6h-6zM1542,12h12v6h-12zM1650,12h12v6h-12zM1674,12h6v6h-6zM1692,12h6v6h-6zM1716,12h6v6h-6zM1854,12h6v6h-6zM1932,12h6v6h-6zM1944,12h6v6h-6zM1968,12h6v6h-6zM1998,12h6v6h-6zM2028,12h6v6h-6zM2142,12h6v6h-6zM2166,12h6v6h-6zM2178,12h6v6h-6zM2190,12h6v6h-6zM2274,12h6v6h-6zM2298,12h6v6h-6zM2454,12h6v6h-6zM2502,12h6v6h-6zM2628,12h6v6h-6zM2640,12h6v6h-6zM2934,12h6v6h-6zM3078,12h6v6h-6zM3090,12h6v6h-6zM3132,12h6v6h-6zM3252,12h6v6h-6zM3756,12h6v6h-6zM3870,12h18v6h-18zM3930,12h6v6h-6zM3948,12h6v6h-6zM4020,12h6v6h-6zM4092,12h6v6h-6zM4146,12h6v6h-6zM156,18h6v6h-6zM168,18h6v6h-6zM324,18h6v6h-6zM378,18h6v6h-6zM414,18h6v6h-6zM648,18h6v6h-6zM684,18h6v6h-6zM714,18h6v6h-6zM726,18h6v6h-6zM1080,18h6v6h-6zM1176,18h6v6h-6zM1350,18h12v6h-12zM1422,18h6v6h-6zM1542,18h12v6h-12zM1680,18h6v6h-6zM1692,18h6v6h-6zM1716,18h6v6h-6zM1764,18h6v6h-6zM1782,18h6v6h-6zM1854,18h6v6h-6zM1878,18h6v6h-6zM1896,18h6v6h-6zM1932,18h6v6h-6zM1968,18h6v6h-6zM1998,18h6v6h-6zM2064,18h6v6h-6zM2166,18h6v6h-6zM2262,18h18v6h-18zM2298,18h6v6h-6zM2352,18h6v6h-6zM2406,18h6v6h-6zM2430,18h6v6h-6zM2502,18h6v6h-6zM2694,18h6v6h-6zM2754,18h6v6h-6zM2820,18h6v6h-6zM2934,18h6v6h-6zM3018,18h6v6h-6zM3252,18h6v6h-6zM3450,18h6v6h-6zM3492,18h6v6h-6zM3756,18h6v6h-6zM3852,18h6v6h-6zM3870,18h6v6h-6zM3924,18h6v6h-6zM3978,18h6v6h-6zM4086,18h6v6h-6zM4146,18h6v6h-6zM324,24h6v6h-6zM1356,24h6v6h-6zM1764,24h6v6h-6zM1782,24h6v6h-6zM1896,24h6v6h-6zM2754,24h6v6h-6zM3018,24h6v6h-6zM3978,24h6v6h-6zM4086,24h6v6h-6z"/><Path Fill="#A9C2EA" Data="M12,6h78v6h-78zM126,6h12v6h-12zM186,6h6v6h-6zM204,6h6v6h-6zM240,6h12v6h-12zM264,6h18v6h-18zM306,6h18v6h-18zM378,6h30v6h-30zM414,6h12v6h-12zM432,6h48v6h-48zM498,6h66v6h-66zM600,6h6v6h-6zM618,6h12v6h-12zM636,6h12v6h-12zM660,6h42v6h-42zM768,6h84v6h-84zM870,6h36v6h-36zM912,6h24v6h-24zM996,6h6v6h-6zM1050,6h132v6h-132zM1212,6h18v6h-18zM1254,6h12v6h-12zM1278,6h78v6h-78zM1368,6h6v6h-6zM1392,6h36v6h-36zM1476,6h24v6h-24zM1506,6h12v6h-12zM1542,6h12v6h-12zM1572,6h6v6h-6zM1626,6h54v6h-54zM1686,6h12v6h-12zM1704,6h36v6h-36zM1746,6h18v6h-18zM1788,6h18v6h-18zM1830,6h42v6h-42zM1890,6h6v6h-6zM1932,6h6v6h-6zM1944,6h108v6h-108zM2100,6h18v6h-18zM2124,6h60v6h-60zM2190,6h24v6h-24zM2244,6h12v6h-12zM2274,6h42v6h-42zM2436,6h132v6h-132zM2580,6h12v6h-12zM2616,6h18v6h-18zM2640,6h18v6h-18zM2676,6h12v6h-12zM2706,6h18v6h-18zM2766,6h18v6h-18zM2790,6h12v6h-12zM2826,6h12v6h-12zM2910,6h12v6h-12zM2928,6h24v6h-24zM2964,6h6v6h-6zM2994,6h18v6h-18zM3036,6h12v6h-12zM3054,6h54v6h-54zM3114,6h54v6h-54zM3198,6h18v6h-18zM3228,6h30v6h-30zM3270,6h30v6h-30zM3318,6h24v6h-24zM3378,6h6v6h-6zM3390,6h60v6h-60zM3456,6h18v6h-18zM3534,6h12v6h-12zM3558,6h18v6h-18zM3582,6h12v6h-12zM3606,6h24v6h-24zM3636,6h12v6h-12zM3654,6h24v6h-24zM3738,6h42v6h-42zM3816,6h24v6h-24zM3864,6h48v6h-48zM3930,6h36v6h-36zM3990,6h72v6h-72zM4068,6h6v6h-6zM4092,6h24v6h-24zM4146,6h30v6h-30zM4194,6h6v6h-6zM0,12h12v6h-12zM90,12h36v6h-36zM138,12h48v6h-48zM192,12h12v6h-12zM210,12h30v6h-30zM252,12h12v6h-12zM282,12h24v6h-24zM324,12h54v6h-54zM408,12h6v6h-6zM426,12h6v6h-6zM480,12h18v6h-18zM564,12h36v6h-36zM606,12h12v6h-12zM630,12h6v6h-6zM648,12h12v6h-12zM702,12h66v6h-66zM852,12h18v6h-18zM906,12h6v6h-6zM936,12h60v6h-60zM1002,12h48v6h-48zM1182,12h30v6h-30zM1230,12h24v6h-24zM1266,12h12v6h-12zM1356,12h12v6h-12zM1374,12h18v6h-18zM1428,12h48v6h-48zM1500,12h6v6h-6zM1518,12h24v6h-24zM1554,12h18v6h-18zM1578,12h48v6h-48zM1680,12h6v6h-6zM1698,12h6v6h-6zM1740,12h6v6h-6zM1764,12h24v6h-24zM1806,12h24v6h-24zM1872,12h18v6h-18zM1896,12h36v6h-36zM1938,12h6v6h-6zM2052,12h48v6h-48zM2118,12h6v6h-6zM2184,12h6v6h-6zM2214,12h30v6h-30zM2256,12h18v6h-18zM2316,12h120v6h-120zM2568,12h12v6h-12zM2592,12h24v6h-24zM2634,12h6v6h-6zM2658,12h18v6h-18zM2688,12h18v6h-18zM2724,12h42v6h-42zM2784,12h6v6h-6zM2802,12h24v6h-24zM2838,12h72v6h-72zM2922,12h6v6h-6zM2952,12h12v6h-12zM2970,12h24v6h-24zM3012,12h24v6h-24zM3048,12h6v6h-6zM3108,12h6v6h-6zM3168,12h30v6h-30zM3216,12h12v6h-12zM3258,12h12v6h-12zM3300,12h18v6h-18zM3342,12h36v6h-36zM3384,12h6v6h-6zM3450,12h6v6h-6zM3474,12h60v6h-60zM3546,12h12v6h-12zM3576,12h6v6h-6zM3594,12h12v6h-12zM3630,12h6v6h-6zM3648,12h6v6h-6zM3678,12h60v6h-60zM3780,12h36v6h-36zM3840,12h24v6h-24zM3912,12h18v6h-18zM3966,12h24v6h-24zM4062,12h6v6h-6zM4074,12h18v6h-18zM4116,12h30v6h-30zM4176,12h18v6h-18z"/><Path Fill="#F6FAFF" Data="M0,0h4200v6h-4200zM0,6h12v6h-12zM90,6h36v6h-36zM138,6h48v6h-48zM192,6h12v6h-12zM210,6h30v6h-30zM252,6h12v6h-12zM282,6h24v6h-24zM324,6h54v6h-54zM408,6h6v6h-6zM426,6h6v6h-6zM480,6h18v6h-18zM564,6h36v6h-36zM606,6h12v6h-12zM630,6h6v6h-6zM648,6h12v6h-12zM702,6h66v6h-66zM852,6h18v6h-18zM906,6h6v6h-6zM936,6h60v6h-60zM1002,6h48v6h-48zM1182,6h30v6h-30zM1230,6h24v6h-24zM1266,6h12v6h-12zM1356,6h12v6h-12zM1374,6h18v6h-18zM1428,6h48v6h-48zM1500,6h6v6h-6zM1518,6h24v6h-24zM1554,6h18v6h-18zM1578,6h48v6h-48zM1680,6h6v6h-6zM1698,6h6v6h-6zM1740,6h6v6h-6zM1764,6h24v6h-24zM1806,6h24v6h-24zM1872,6h18v6h-18zM1896,6h36v6h-36zM1938,6h6v6h-6zM2052,6h48v6h-48zM2118,6h6v6h-6zM2184,6h6v6h-6zM2214,6h30v6h-30zM2256,6h18v6h-18zM2316,6h120v6h-120zM2568,6h12v6h-12zM2592,6h24v6h-24zM2634,6h6v6h-6zM2658,6h18v6h-18zM2688,6h18v6h-18zM2724,6h42v6h-42zM2784,6h6v6h-6zM2802,6h24v6h-24zM2838,6h72v6h-72zM2922,6h6v6h-6zM2952,6h12v6h-12zM2970,6h24v6h-24zM3012,6h24v6h-24zM3048,6h6v6h-6zM3108,6h6v6h-6zM3168,6h30v6h-30zM3216,6h12v6h-12zM3258,6h12v6h-12zM3300,6h18v6h-18zM3342,6h36v6h-36zM3384,6h6v6h-6zM3450,6h6v6h-6zM3474,6h60v6h-60zM3546,6h12v6h-12zM3576,6h6v6h-6zM3594,6h12v6h-12zM3630,6h6v6h-6zM3648,6h6v6h-6zM3678,6h60v6h-60zM3780,6h36v6h-36zM3840,6h24v6h-24zM3912,6h18v6h-18zM3966,6h24v6h-24zM4062,6h6v6h-6zM4074,6h18v6h-18zM4116,6h30v6h-30zM4176,6h18v6h-18z"/></Canvas></Grid>
    </Grid>
  </Border>
</Window>
'@

# ---------- Lignes affichees (un cheat = une seule ligne, avec tous ses emplacements) ----------
function New-Ligne($o) {
    [pscustomobject]@{
        Idx = $script:GS_Tous.Count; Cats = @($o.Cat); CatNom = $GS_Cats[$o.Cat]; Niveau = $o.Niveau
        NiveauTxt = $GS_NivTexte[$o.Niveau]; Couleur = $GS_Couleurs[$o.Niveau]; NiveauFond = $GS_Fonds[$o.Niveau]
        Titre = $o.Titre; Detail = $o.Detail; Chemin = $o.Chemin; Ouvrir = $o.Chemin; Cheat = $o.Cheat
        Lieux = (New-Object System.Collections.Generic.List[object])
        BadgeVis = $(if ($o.Cheat) { 'Visible' } else { 'Collapsed' }); DetailVis = $(if ($o.Detail) { 'Visible' } else { 'Collapsed' }); CheminVis = $(if ($o.Chemin) { 'Visible' } else { 'Collapsed' })
    }
}
function Set-Niveau($l, [string]$n) { $l.Niveau = $n; $l.NiveauTxt = $GS_NivTexte[$n]; $l.Couleur = $GS_Couleurs[$n]; $l.NiveauFond = $GS_Fonds[$n] }
function Update-Fusion($l) {
    $cle = $l.Cheat -replace ' \(nom\)$', ''
    if ($l.Lieux.Count -eq 1) { $l.Titre = "$cle : " + $l.Lieux[0].Texte; $l.Chemin = $l.Lieux[0].Chemin }
    else {
        $l.Titre = "$cle : trouvé à $($l.Lieux.Count) endroits"
        $l.Chemin = ($l.Lieux | ForEach-Object { '›  ' + $_.Texte + $(if ($_.Chemin) { "`n     " + $_.Chemin }) }) -join "`n"
    }
    $l.CatNom = ($l.Cats | ForEach-Object { $GS_Cats[$_] }) -join ' + '
    $l.Ouvrir = ($l.Lieux | Where-Object Chemin | Select-Object -First 1).Chemin
    $l.CheminVis = $(if ($l.Chemin) { 'Visible' } else { 'Collapsed' })
}
function Add-Ligne($o) {
    $cle = "$($o.Cheat)" -replace ' \(nom\)$', ''
    if (-not $cle -or ($o.Niveau -ne 'ROUGE' -and $o.Niveau -ne 'ORANGE')) { $script:GS_Tous.Add((New-Ligne $o)); return }
    $lieu = [pscustomobject]@{ Texte = ($o.Titre -replace ('^' + [regex]::Escape($o.Cheat) + ' : '), ''); Chemin = $o.Chemin }
    $l = $script:GS_ParCheat[$cle]
    if (-not $l) { $l = New-Ligne $o; $script:GS_ParCheat[$cle] = $l; $script:GS_Tous.Add($l) }
    else {
        if ($l.Cats -notcontains $o.Cat) { $l.Cats += $o.Cat }
        $fiable = $o.Cheat -notlike '*(nom)'
        if ($GS_Rang[$o.Niveau] -lt $GS_Rang[$l.Niveau] -or ($fiable -and $l.Cheat -like '*(nom)')) { Set-Niveau $l $o.Niveau; $l.Cheat = $o.Cheat; $l.Detail = $o.Detail; $l.DetailVis = $(if ($o.Detail) { 'Visible' } else { 'Collapsed' }) }
        $script:GS_Force = $true
    }
    if (@($l.Lieux | Where-Object { $_.Texte -eq $lieu.Texte -and $_.Chemin -eq $lieu.Chemin }).Count) { return } # meme endroit vu dans deux Minecraft ouverts
    $l.Lieux.Add($lieu)
    Update-Fusion $l
}

function Get-Rapport {
    $r = @($script:GS_Tous | Where-Object Niveau -eq 'ROUGE').Count
    $o = @($script:GS_Tous | Where-Object Niveau -eq 'ORANGE').Count
    $st = $script:GS_Sync.Stats
    $l = New-Object System.Collections.Generic.List[string]
    $ligne = {
        param($x)
        $l.Add(('- [{0}] [{1}] {2}' -f $x.Niveau, $x.CatNom, $x.Titre))
        if ($x.Detail) { $l.Add('    ' + $x.Detail) }
        if ($x.Chemin) { foreach ($c in ($x.Chemin -split "`n")) { $l.Add('    ' + $c.Trim()) } }
    }
    $l.Add("===== RAPPORT GLOW SMP SS v$GS_Version =====")
    $l.Add('A coller tel quel a Claude ou au staff Glow SMP pour analyse.')
    $l.Add('')
    $l.Add('CONTEXTE')
    $l.Add("- PC / session : $env:COMPUTERNAME / $env:USERNAME")
    $l.Add('- Date du scan : ' + ('{0:dd/MM/yyyy HH:mm}' -f $script:GS_Debut) + " (duree $($script:GS_Duree) s)")
    $l.Add('- Droits administrateur : ' + $(if ($st.Admin) { 'oui (scan complet)' } else { 'NON (BAM et Prefetch non lus)' }))
    $l.Add('- Minecraft : ' + $(if ($st.Jeu) { $st.Jeu } else { '?' }))
    $l.Add("- Mods analyses : $($st.Mods) | cles USB connues : $($st.Usb)")
    $l.Add('')
    $l.Add("VERDICT : $script:GS_Verdict ($r alerte(s) rouge(s), $o a verifier)")
    $sur = @($script:GS_Tous | Where-Object { $_.Cheat -and $_.Cheat -notlike '*(nom)' -and $_.Niveau -eq 'ROUGE' } | ForEach-Object Cheat | Sort-Object -Unique)
    $noms = @($script:GS_Tous | Where-Object { $_.Cheat -and ($_.Cheat -like '*(nom)' -or $_.Niveau -eq 'ORANGE') } | ForEach-Object Cheat | Sort-Object -Unique)
    $l.Add('Cheats reconnus par leur CONTENU (fiable) : ' + $(if ($sur.Count) { $sur -join ', ' } else { 'aucun' }))
    $l.Add('Noms ou mentions a verifier (moins fiable) : ' + $(if ($noms.Count) { $noms -join ', ' } else { 'aucun' }))
    $l.Add('')
    $l.Add('ALERTES ROUGES')
    $g = @($script:GS_Tous | Where-Object Niveau -eq 'ROUGE' | Sort-Object Idx); if ($g.Count) { foreach ($x in $g) { & $ligne $x } } else { $l.Add('- aucune') }
    $l.Add('')
    $l.Add('A VERIFIER AVEC LE JOUEUR')
    $g = @($script:GS_Tous | Where-Object Niveau -eq 'ORANGE' | Sort-Object Idx); if ($g.Count) { foreach ($x in $g) { & $ligne $x } } else { $l.Add('- rien') }
    $l.Add('')
    $l.Add('CE QUI A ETE VERIFIE (INFO / OK)')
    foreach ($x in @($script:GS_Tous | Where-Object { $_.Niveau -eq 'INFO' -or $_.Niveau -eq 'OK' } | Sort-Object Idx)) { & $ligne $x }
    $l.Add('')
    $l.Add('COMMENT LIRE')
    $l.Add('- ROUGE = preuve forte (code du cheat trouve, fichier lance depuis une cle retiree, jeu ferme pendant le SS...).')
    $l.Add('- ORANGE = a demander au joueur ; peut etre legitime.')
    $l.Add('- Un cheat apparait UNE fois, avec la liste de tous les endroits ou il a ete trouve.')
    $l.Add('- "(nom)" = seulement le nom du fichier correspond, le contenu n''a pas ete reconnu.')
    $l.Add('- Faux positifs connus : mods anti-sondes (OpSec...) qui citent des touches de cheats, chat du serveur, outils de streaming.')
    $l.Add('- Aide a la decision, pas une preuve absolue : un cheat inconnu peut passer.')
    $l -join "`r`n"
}

function Get-Vue([string]$k) {
    if ($k -eq 'Resume') { return @($script:GS_Tous | Where-Object { $_.Niveau -eq 'ROUGE' -or $_.Niveau -eq 'ORANGE' }) }
    if ($k -eq 'Cheats') { return @($script:GS_Tous | Where-Object Cheat) }
    @($script:GS_Tous | Where-Object { $_.Cats -contains $k })
}

function Update-Interface {
    $ui = $script:GS_UI; $st = $script:GS_Sync.Stats
    # un seul passage sur les lignes pour tous les compteurs du menu
    $nb = @{}; foreach ($k in $GS_Cats.Keys) { $nb[$k] = @(0, 0, 0) }; $noms = @()
    foreach ($l in $script:GS_Tous) {
        $i = $(if ($l.Niveau -eq 'ROUGE') { 0 } elseif ($l.Niveau -eq 'ORANGE') { 1 } else { 2 })
        foreach ($c in $l.Cats) { $nb[$c][$i]++ }
        $nb.Resume[$i]++
        if ($l.Cheat) { $nb.Cheats[$i]++; if ($i -eq 0 -and $l.Cheat -notlike '*(nom)') { $noms += $l.Cheat } }
    }
    $etat = ($GS_Cats.Keys | ForEach-Object { "$($nb[$_][0]).$($nb[$_][1])" }) -join '|'
    if ($etat -ne $script:GS_EtatNav) {
        $script:GS_EtatNav = $etat
        $nav = foreach ($k in $GS_Cats.Keys) {
            $r = $nb[$k][0]; $o = $nb[$k][1]
            [pscustomobject]@{ Cle = $k; Nom = $GS_Cats[$k]; Icone = [string][char]$GS_Icones[$k]; IconeCouleur = $(if ($k -eq 'Cheats' -and $r + $o) { '#FFE36B' } elseif ($r) { '#FF99A1' } else { '#8FB6EE' })
                Rouge = "$r"; Orange = "$o"; RougeVis = $(if ($r) { 'Visible' } else { 'Collapsed' }); OrangeVis = $(if ($o) { 'Visible' } else { 'Collapsed' }) }
        }
        $script:GS_MajNav = $true
        $ui.Nav.ItemsSource = @($nav)
        $ui.Nav.SelectedIndex = [array]::IndexOf(@($GS_Cats.Keys), $script:GS_Vue)
        $script:GS_MajNav = $false
    }
    $ui.StatRouge.Text = "$($nb.Resume[0])"; $ui.StatOrange.Text = "$($nb.Resume[1])"
    $noms = @($noms | Sort-Object -Unique)
    $ui.StatCheats.Text = "$($noms.Count)"
    $ui.StatCheatsNoms.Text = $(if ($noms.Count) { $noms -join ', ' } else { 'Cheats identifiés' })
    if ($null -ne $st.Mods) { $ui.StatMods.Text = "$($st.Mods)" }
    if ($null -ne $st.Usb) { $ui.StatUsb.Text = "$($st.Usb)" }
    if ($null -ne $st.Admin) { $ui.TxtDroits.Text = $(if ($st.Admin) { 'Administrateur' } else { 'Utilisateur (limité)' }); $ui.TxtDroits.Foreground = $(if ($st.Admin) { '#FFFFFF' } else { '#FFD48A' }) }
    if ($st.Jeu) { $ui.TxtJeu.Text = "Minecraft : $($st.Jeu)"; $ui.TxtJeu.Foreground = $(if ($st.Jeu -like 'FERM*') { '#FFB3B9' } else { '#9CF5CF' }) }
    Update-Liste
}

function Update-Liste {
    $ui = $script:GS_UI; $v = $script:GS_Vue
    $l = @(Get-Vue $v | Sort-Object { $GS_Rang[$_.Niveau] }, Idx)
    # ne pas recharger (et faire sauter le defilement) si rien n'a change dans cette vue
    if (-not $script:GS_Force -and $script:GS_VueAffichee -eq $v -and $script:GS_NbAffiche -eq $l.Count) { return }
    $script:GS_VueAffichee = $v; $script:GS_NbAffiche = $l.Count; $script:GS_Force = $false
    $ui.TxtVue.Text = $(if ($v -eq 'Resume') { 'À examiner avec le joueur' } elseif ($v -eq 'Cheats') { 'Cheats reconnus par leur nom' } else { $GS_Cats[$v] })
    $ui.Liste.ItemsSource = $l
    $ui.TxtNb.Text = $(if ($l.Count) { "$($l.Count) élément(s)" } elseif ($script:GS_Fini) { 'Rien à signaler' } else { '' })
}

function Set-Verdict([string]$Texte, [string]$Couleur, [int]$Icone, [string]$Detail) {
    $ui = $script:GS_UI
    $ui.TxtVerdict.Text = $Texte; $ui.BoxVerdict.BorderBrush = $Couleur
    $ui.IconeVerdict.Text = [string][char]$Icone; $ui.IconeVerdict.Foreground = $Couleur
    $ui.RondVerdict.Background = '#2E' + $Couleur.Substring(1)
    $ui.TxtVerdictDetail.Text = $Detail
}

function New-Runspace($Code, [string]$Apt = 'MTA') {
    $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = $Apt; $rs.Open()
    $rs.SessionStateProxy.SetVariable('GS_Sync', $script:GS_Sync)
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript("$Code"); [void]$ps.BeginInvoke()
    $ps
}

function Start-ScanUi {
    $ui = $script:GS_UI
    $script:GS_Tous = New-Object System.Collections.Generic.List[object]
    $script:GS_ParCheat = @{}
    $script:GS_Vue = 'Resume'; $script:GS_Fini = $false; $script:GS_Rapport = $null; $script:GS_VueAffichee = $null; $script:GS_Force = $false; $script:GS_EtatNav = ''; $script:GS_Envoi = $null; $script:GS_Essais = 0; $script:GS_Reessai = $null; $script:GS_FinVue = $false; $script:GS_PctVu = -1
    $script:GS_Sync = [hashtable]::Synchronized(@{ Queue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'; Pct = 0; Etape = 'Démarrage'; Fini = $false; Erreur = $null; Stats = [hashtable]::Synchronized(@{})
        Webhook = $script:GS_Webhook; Debut = (Get-Date); Message = $null; Run = ''; Cle = ''; EtatFinal = $null; Surveiller = 0; Arret = $null })
    foreach ($b in 'BtnCopier', 'BtnOuvrir', 'BtnRelancer') { $ui[$b].IsEnabled = $false }
    Set-Verdict 'Scan en cours' '#7CCBFF' 0xE721 'Garde Minecraft ouvert pendant tout le scan.'
    $ui.TxtPied.Text = ''
    # Annonce le lancement dans le salon SS : le premier lancement reserve le code (un 2e serait refuse par le bot).
    # Le salon ne voit que l'empreinte (run) d'une cle secrete : seul ce scan peut prouver qu'il envoie le vrai rapport.
    if ($script:GS_Webhook) {
        $sync = $script:GS_Sync
        $sync.Cle = [guid]::NewGuid().ToString('N')
        $sync.Run = -join ([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::ASCII.GetBytes($sync.Cle)) | Select-Object -First 8 | ForEach-Object { $_.ToString('x2') })
        $depart = [ordered]@{ username = 'Glow SMP SS'; content = "❄️ **Scan en cours** · démarrage`n-# run:$($sync.Run) · etat:encours"; allowed_mentions = @{ parse = @() } } | ConvertTo-Json -Compress
        foreach ($essai in 1..3) {
            try { $sync.Message = (Invoke-RestMethod "$($script:GS_Webhook)?wait=true" -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($depart)) -ContentType 'application/json; charset=utf-8' -TimeoutSec 15 -ErrorAction Stop).id; break }
            catch {
                $code = [int]$_.Exception.Response.StatusCode
                if ($essai -lt 3 -and $code -ne 404 -and $code -ne 401) { Start-Sleep 2; continue }
                if ($code) { Set-Verdict 'Code refusé' '#FF7680' 0xE7BA 'Ton code ne marche plus (déjà utilisé ou expiré) : demande un nouveau scan au staff Glow SMP.' }
                else { Set-Verdict 'Pas de connexion' '#FF7680' 0xE7BA 'Impossible de joindre Discord : vérifie ta connexion Internet, puis relance la même commande.' }
                $ui.TxtStatut.Text = 'Scan non lancé.'
                return
            }
        }
        $script:GS_PsPouls = New-Runspace $GS_CodePouls
    }
    $script:GS_Ps = New-Runspace $GS_CodeScan 'STA'
    $script:GS_Debut = Get-Date
    Update-Interface
    $script:GS_Timer.Start()
}

# Envoie le rapport (texte + resume JSON pour le bot) dans le salon SS du joueur, sans bloquer la fenetre.
function Send-Rapport {
    Add-Type -AssemblyName System.Net.Http
    $st = $script:GS_Sync.Stats
    if (-not $script:GS_Contenu) {
        $sur = @($script:GS_Tous | Where-Object { $_.Cheat -and $_.Cheat -notlike '*(nom)' -and $_.Niveau -eq 'ROUGE' })
        $resume = [ordered]@{
            version = $GS_Version; verdict = $script:GS_Verdict
            rouge = @($script:GS_Tous | Where-Object Niveau -eq 'ROUGE').Count; orange = @($script:GS_Tous | Where-Object Niveau -eq 'ORANGE').Count
            admin = [bool]$st.Admin; jeu = "$($st.Jeu)"; pc = "$env:COMPUTERNAME / $env:USERNAME"; duree = $script:GS_Duree
            run = $script:GS_Sync.Run; jeuOuvert = [bool]$st.JeuDebut
            comptesPc = @($st.ComptesPc | Where-Object { $_ })
            # age du jeu mesure maintenant, sur ce PC : le bot en deduit l'heure de demarrage sans dependre de l'horloge du joueur
            jeuDepuisSec = $(if ($st.JeuDebut) { [int]((Get-Date) - $st.JeuDebut).TotalSeconds } else { $null })
            comptes = @($st.Comptes | Where-Object { $_ } | ForEach-Object { [ordered]@{ nom = $_.nom; uuid = $_.uuid } })
            pcId = $st.PcId
            cheats = @($sur | ForEach-Object { [ordered]@{
                nom = $_.Cheat; endroits = [Math]::Max(1, $_.Lieux.Count); preuve = $_.Detail
                # ou il a ete trouve : envoye au joueur en MP avec son ban (preuves)
                lieux = @($_.Lieux | ForEach-Object { if ($_.Chemin) { "$($_.Texte) ($($_.Chemin))" } else { $_.Texte } })
            } })
            alertes = @($script:GS_Tous | Where-Object { $_.Niveau -eq 'ROUGE' -and $sur -notcontains $_ } | Select-Object -First 10 | ForEach-Object Titre)
            aVerifier = @($script:GS_Tous | Where-Object Niveau -eq 'ORANGE' | Select-Object -First 10 | ForEach-Object Titre)
        }
        $script:GS_Contenu = @((Get-Rapport), $resume)
    }
    # renvoi apres une coupure : l'age du jeu est remesure au moment de l'envoi
    if ($st.JeuDebut) { $script:GS_Contenu[1].jeuDepuisSec = [int]((Get-Date) - $st.JeuDebut).TotalSeconds }
    $fichier = {
        param([string]$Texte, [string]$Type)
        $c = New-Object System.Net.Http.ByteArrayContent -ArgumentList (, [Text.Encoding]::UTF8.GetBytes($Texte))
        $c.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::Parse("$Type; charset=utf-8")
        $c
    }
    $mp = New-Object System.Net.Http.MultipartFormDataContent
    $payload = [ordered]@{ username = 'Glow SMP SS'; content = "Rapport du scan : **$($script:GS_Verdict)** · cle:$($script:GS_Sync.Cle)"; allowed_mentions = @{ parse = @() } } | ConvertTo-Json -Compress
    $mp.Add((New-Object System.Net.Http.StringContent($payload, [Text.Encoding]::UTF8, 'application/json')), 'payload_json')
    $mp.Add((& $fichier $script:GS_Contenu[0] 'text/plain'), 'files[0]', 'rapport.txt')
    $mp.Add((& $fichier ($script:GS_Contenu[1] | ConvertTo-Json -Depth 5) 'application/json'), 'files[1]', 'resultat.json')
    if (-not $script:GS_Http) { $script:GS_Http = New-Object System.Net.Http.HttpClient; $script:GS_Http.Timeout = [TimeSpan]::FromSeconds(40) }
    $script:GS_Essais++
    $script:GS_Envoi = $script:GS_Http.PostAsync($script:GS_Webhook, $mp)
    $script:GS_UI.TxtPied.Text = 'Envoi du rapport au staff Glow SMP...'
}

function Complete-Envoi {
    $ui = $script:GS_UI; $t = $script:GS_Envoi; $script:GS_Envoi = $null
    if ($t.Status -eq 'RanToCompletion' -and $t.Result.IsSuccessStatusCode) {
        $script:GS_Sync.EtatFinal = 'fini'; $script:GS_Sync.Surveiller = 15 # minutes de surveillance en direct
        $ui.TxtPied.Text = 'Rapport envoyé au staff Glow SMP, dans ton salon SS.'; $ui.TxtPied.Foreground = '#5CE6AA'
        $ui.TxtStatut.Text = 'Surveillance en direct : garde cette fenêtre ouverte pendant le screenshare (15 min max).'
        return
    }
    $code = $(if ($t.Status -eq 'RanToCompletion') { [int]$t.Result.StatusCode } else { 0 })
    if ($script:GS_Essais -lt 6 -and $code -ne 404 -and $code -ne 401) { # coupure Internet, Discord surcharge : on reessaie
        $script:GS_Reessai = (Get-Date).AddSeconds(5)
        $ui.TxtPied.Text = "Envoi raté, nouvel essai dans 5 s ($($script:GS_Essais)/6). Laisse la fenêtre ouverte."; $ui.TxtPied.Foreground = '#FFBE55'
        return
    }
    $script:GS_Sync.EtatFinal = 'echec'; $script:GS_Sync.Arret = 'rapport non envoyé.'
    $ui.TxtPied.Text = $(if ($code -eq 404) { 'Rapport NON envoyé : le staff a annulé ce screenshare.' } else { 'Rapport NON envoyé. Clique sur « Copier pour analyse » et colle-le dans ton salon SS.' }); $ui.TxtPied.Foreground = '#FF7680'
}

# Appelee 4 fois par seconde : le plus leger possible, et rien n'est redessine si rien n'a change
function Invoke-Tick {
    $ui = $script:GS_UI; $sync = $script:GS_Sync
    if ($script:GS_Envoi -and $script:GS_Envoi.IsCompleted) { Complete-Envoi }
    if ($script:GS_Reessai -and (Get-Date) -gt $script:GS_Reessai) { $script:GS_Reessai = $null; Send-Rapport }
    $o = $null; $neuf = $false; $n = 0
    while ($n -lt 60 -and $sync.Queue.TryDequeue([ref]$o)) { Add-Ligne $o; $neuf = $true; $n++ }
    if ($neuf) { Update-Interface }
    if ($script:GS_Fini) {
        if ($sync.Arret -and -not $script:GS_FinVue) { $script:GS_FinVue = $true; $ui.TxtStatut.Text = "Surveillance terminée : $($sync.Arret)" }
        return
    }
    $etape = $sync.Etape; $plus = 0
    $lot = 'GlowLot' -as [type]
    if ($lot -and $lot::Total -gt 1) { $etape += " ($($lot::Faits) sur $($lot::Total))"; $plus = [int](9 * $lot::Faits / $lot::Total) }
    $pct = [Math]::Min($(if ($sync.Pct -lt 100) { 99 } else { 100 }), $sync.Pct + $plus)
    $ui.TxtStatut.Text = "$etape · $([int]((Get-Date) - $script:GS_Debut).TotalSeconds) s"
    if ($pct -ne $script:GS_PctVu) {
        $script:GS_PctVu = $pct
        $ui.BarreGrille.ColumnDefinitions[0].Width = New-Object Windows.GridLength($pct, 'Star')
        $ui.BarreGrille.ColumnDefinitions[1].Width = New-Object Windows.GridLength((100 - $pct), 'Star')
        $ui.TxtPct.Text = "$pct %"
    }
    if ($sync.Fini -and $sync.Queue.IsEmpty) {
        $script:GS_Fini = $true
        $script:GS_Duree = [int]((Get-Date) - $script:GS_Debut).TotalSeconds
        $r = @($script:GS_Tous | Where-Object Niveau -eq 'ROUGE').Count; $or = @($script:GS_Tous | Where-Object Niveau -eq 'ORANGE').Count
        if ($r) { $script:GS_Verdict = 'SUSPECT'; Set-Verdict 'Suspect' '#FF7680' 0xE7BA "$r alerte(s) et $or point(s) à vérifier. Regarde le détail ci-dessous." }
        elseif ($or) { $script:GS_Verdict = 'À VÉRIFIER'; Set-Verdict 'À vérifier' '#FFBE55' 0xE9CE "$or point(s) à voir avec le joueur, rien de certain." }
        else { $script:GS_Verdict = 'PROPRE'; Set-Verdict 'Propre' '#5CE6AA' 0xE73E 'Rien de suspect trouvé.' }
        if ($sync.Erreur) { $ui.TxtVerdictDetail.Text += " (erreur pendant le scan : $($sync.Erreur))" }
        $ui.TxtStatut.Text = "Scan terminé en $($script:GS_Duree) s."
        $script:GS_Rapport = Join-Path ([Environment]::GetFolderPath('Desktop')) ('GlowSMP-SS_{0:yyyy-MM-dd_HH-mm}.txt' -f (Get-Date))
        try { [IO.File]::WriteAllText($script:GS_Rapport, (Get-Rapport), (New-Object Text.UTF8Encoding $true)); $ui.TxtPied.Text = "Rapport enregistré : $script:GS_Rapport" } catch { $ui.TxtPied.Text = 'Rapport non enregistré : ' + $_.Exception.Message }
        foreach ($b in 'BtnCopier', 'BtnOuvrir', 'BtnRelancer') { $ui[$b].IsEnabled = $true }
        $script:GS_Force = $true
        Update-Interface
        $script:GS_Contenu = $null
        if ($script:GS_Webhook) { try { Send-Rapport } catch { $ui.TxtPied.Text = "Rapport NON envoyé : $($_.Exception.Message)" } } else { $sync.Arret = 'scan sans salon SS.' }
    }
}

function Open-Emplacement([string]$c) {
    if (-not $c) { return }
    if (Test-Path -LiteralPath $c -PathType Leaf) { Start-Process explorer.exe -ArgumentList ('/select,"' + $c + '"') }
    elseif (Test-Path -LiteralPath $c) { Start-Process explorer.exe -ArgumentList ('"' + $c + '"') }
    elseif ($c -match '^[A-Za-z]:\\' -and (Test-Path -LiteralPath (Split-Path $c -Parent))) { Start-Process explorer.exe -ArgumentList ('"' + (Split-Path $c -Parent) + '"') }
}

function Update-PleinEcran {
    $w = $script:GS_UI.Win
    $src = [Windows.PresentationSource]::FromVisual($w)
    if ($src) {
        $zone = [Windows.Forms.Screen]::FromHandle((New-Object Windows.Interop.WindowInteropHelper $w).Handle).WorkingArea
        $m = $src.CompositionTarget.TransformToDevice
        $w.MaxWidth = $zone.Width / $m.M11 + 14; $w.MaxHeight = $zone.Height / $m.M22 + 14
    }
    $max = $w.WindowState -eq 'Maximized'
    $script:GS_UI.Racine.Margin = $(if ($max) { 7 } else { 0 })
    $script:GS_UI.BtnMax.Content = [string][char]$(if ($max) { 0xE923 } else { 0xE922 })
}

# Fermer pendant le scan = esquive : on demande confirmation (un clic de travers ne doit pas couter un ban),
# puis on previent tout de suite le salon SS.
function Close-Fenetre($e) {
    $sync = $script:GS_Sync
    if ($sync -and $sync.Message -and -not $sync.EtatFinal) {
        $rep = [Windows.MessageBox]::Show("Le scan n'est pas terminé.`n`nFermer cette fenêtre maintenant compte comme une esquive de screenshare. Fermer quand même ?", 'Glow SMP SS', 'YesNo', 'Warning', 'No')
        if ($rep -ne 'Yes') { $e.Cancel = $true; return }
        if (-not $sync.EtatFinal) { $sync.EtatFinal = 'ferme'; . $GS_CodeSuivi; $GS_Sync = $sync; [void](Send-Suivi 'ferme') }
    } elseif ($sync -and $sync.Surveiller -and -not $sync.Arret) {
        $json = [ordered]@{ username = 'Glow SMP SS'; content = "📡 Surveillance terminée : fenêtre fermée par le joueur. · surv:fin · cle:$($sync.Cle)"; allowed_mentions = @{ parse = @() } } | ConvertTo-Json -Compress
        try { [void](Invoke-RestMethod $script:GS_Webhook -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($json)) -ContentType 'application/json; charset=utf-8' -TimeoutSec 5 -ErrorAction Stop) } catch { }
    }
    $script:GS_Timer.Stop()
    if ($sync) { $sync.Arret = 'fenêtre fermée.' }
    foreach ($p in $script:GS_Ps, $script:GS_PsPouls) { if ($p) { try { [void]$p.BeginStop($null, $null) } catch { } } }
}

function Start-Interface {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
    $win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$GS_Xaml)))
    $ui = @{ Win = $win }
    foreach ($n in 'Racine', 'Nav', 'TxtMachine', 'TxtDroits', 'TxtJeu', 'TxtVersion', 'BtnMin', 'BtnMax', 'BtnFermer', 'BoxVerdict', 'RondVerdict', 'IconeVerdict', 'TxtVerdict', 'TxtVerdictDetail', 'TxtStatut', 'TxtPct', 'BarreGrille', 'BtnCopier', 'BtnOuvrir', 'BtnRelancer', 'StatRouge', 'StatOrange', 'StatCheats', 'StatCheatsNoms', 'StatMods', 'StatUsb', 'TxtVue', 'TxtNb', 'Liste', 'TxtPied') { $ui[$n] = $win.FindName($n) }
    $script:GS_UI = $ui
    $ui.TxtMachine.Text = "$env:COMPUTERNAME / $env:USERNAME"
    $ui.TxtVersion.Text = "v$GS_Version"
    if ($script:GS_Webhook) { $ui.BtnRelancer.Visibility = 'Collapsed' } # code a usage unique : un nouveau scan se demande au staff
    $script:GS_Timer = New-Object Windows.Threading.DispatcherTimer
    $script:GS_Timer.Interval = [TimeSpan]::FromMilliseconds(250)
    $script:GS_Timer.Add_Tick({ Invoke-Tick })
    $ui.BtnMin.Add_Click({ $script:GS_UI.Win.WindowState = 'Minimized' })
    $ui.BtnMax.Add_Click({ $w = $script:GS_UI.Win; $w.WindowState = $(if ($w.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }) })
    $ui.BtnFermer.Add_Click({ $script:GS_UI.Win.Close() })
    # fenetre sans bordure Windows : en plein ecran elle couvrirait la barre des taches (et deborde de 7 px).
    # On la limite a la zone utile de l'ecran ou elle se trouve (marche aussi avec plusieurs ecrans).
    $win.Add_StateChanged({ Update-PleinEcran })
    $win.Add_LocationChanged({ if ($script:GS_UI.Win.WindowState -ne 'Maximized') { Update-PleinEcran } })
    $ui.Nav.Add_SelectionChanged({ if (-not $script:GS_MajNav -and $script:GS_UI.Nav.SelectedItem) { $script:GS_Vue = $script:GS_UI.Nav.SelectedItem.Cle; Update-Liste } })
    $ui.Liste.Add_MouseDoubleClick({ $i = $script:GS_UI.Liste.SelectedItem; if ($i) { Open-Emplacement $i.Ouvrir } })
    $ui.Liste.Add_MouseRightButtonUp({ $i = $script:GS_UI.Liste.SelectedItem; if ($i) { [Windows.Clipboard]::SetText((@($i.Titre, $i.Detail, $i.Chemin) | Where-Object { $_ }) -join "`r`n") } })
    $ui.BtnCopier.Add_Click({ [Windows.Clipboard]::SetText((Get-Rapport)); $script:GS_UI.TxtPied.Text = 'Rapport copié : colle-le à Claude ou au staff.' })
    $ui.BtnOuvrir.Add_Click({ if ($script:GS_Rapport -and (Test-Path -LiteralPath $script:GS_Rapport)) { Start-Process notepad.exe -ArgumentList ('"' + $script:GS_Rapport + '"') } })
    $ui.BtnRelancer.Add_Click({ Start-ScanUi })
    $win.Add_ContentRendered({ $this.Topmost = $true; $this.Activate(); $this.Topmost = $false; Start-ScanUi })
    $win.Add_Closing({ Close-Fenetre $_ })
    [void]$win.ShowDialog()
}

# =====================================================================
#  Demarrage : fenetre, ou texte dans la console si la fenetre est impossible
# =====================================================================
# Sans les droits admin, une partie des traces (BAM, Prefetch) est illisible :
# on se relance tout seul en administrateur (Windows demande "Oui" au joueur).
function Start-EnAdmin {
    if (([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { return $false }
    Write-Host ''
    Write-Host '  Glow SMP SS a besoin des droits administrateur pour un scan complet.' -ForegroundColor Yellow
    Write-Host '  Windows va demander l''autorisation : clique sur OUI.' -ForegroundColor Yellow
    try {
        # Pas de "irm ... | iex" dans la ligne de commande : l'antivirus prend cette forme pour un virus.
        # On copie le script dans le dossier Temp (supprime a la fin) et on le relance en admin depuis ce fichier.
        if ($PSCommandPath) { $code = [IO.File]::ReadAllText($PSCommandPath, [Text.Encoding]::UTF8) }
        else { $code = Invoke-RestMethod $GS_Url -ErrorAction Stop }
        $fichier = Join-Path $env:TEMP 'GlowSMP-SS.ps1'
        if ($GS_Code) { $code = "`$GlowCode = '$GS_Code'`r`n" + $code } # le code unique suit dans la fenetre admin
        [IO.File]::WriteAllText($fichier, $code, (New-Object Text.UTF8Encoding $true))
        Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $fichier + '"') -ErrorAction Stop
        Write-Host '  Le scan s''ouvre dans une nouvelle fenetre. Tu peux fermer celle-ci.' -ForegroundColor Green
        return $true
    } catch {
        Write-Host '  Autorisation refusee : scan limite (le staff le verra dans le rapport).' -ForegroundColor Red
        return $false
    }
}

# Le scan ne se lance qu'avec un code valide donne par le bot (/ss) : personne ne peut reutiliser une vieille commande.
function Test-CodeSS {
    $ok = $false
    if ($GS_Code -notmatch '^\d{15,22}/[\w-]{40,100}$') {
        Write-Host ''
        Write-Host '  Ce scan se lance uniquement avec la commande donnée par le staff Glow SMP.' -ForegroundColor Yellow
        Write-Host '  Demande un /ss au staff sur Discord : tu recevras ta commande avec un code unique.' -ForegroundColor Yellow
    } else {
        $script:GS_Webhook = 'https://discord.com/api/webhooks/' + $GS_Code
        foreach ($essai in 1..3) {
            try { [void](Invoke-RestMethod $script:GS_Webhook -TimeoutSec 15 -ErrorAction Stop); $ok = $true; break }
            catch {
                $refuse = [int]$_.Exception.Response.StatusCode -in 401, 404
                if (-not $refuse -and $essai -lt 3) { Start-Sleep 2; continue }
                Write-Host ''
                if ($refuse) { Write-Host '  Code invalide, expiré ou déjà utilisé : demande un nouveau scan au staff Glow SMP.' -ForegroundColor Red }
                else { Write-Host '  Impossible de joindre Discord : vérifie ta connexion Internet, puis relance la même commande.' -ForegroundColor Red }
                break
            }
        }
    }
    if (-not $ok -and $PSCommandPath) { Start-Sleep 10 } # fenetre admin : laisser le temps de lire
    $ok
}

[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
if ((Test-CodeSS) -and -not (Start-EnAdmin)) {
    try { Start-Interface }
    catch {
        Write-Host "Fenetre impossible ($($_.Exception.Message)) : resultats dans la console." -ForegroundColor Yellow
        $GS_Sync = $null
        & $GS_CodeScan
    }
    # copie temporaire creee pour la relance en admin : on la supprime
    if ($PSCommandPath -and $PSCommandPath -eq (Join-Path $env:TEMP 'GlowSMP-SS.ps1')) { Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue }
}
