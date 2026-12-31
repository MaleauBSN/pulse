# Pulse

Un chronomètre pour les commandes du terminal. L'encoche du Mac montre ce qui tourne, depuis combien de temps, puis si ça a réussi ou raté. Elle prévient aussi quand Claude Code a fini ou attend une réponse.

![L'onglet Pulse](docs/onglet.png)

![Les états affichés dans l'encoche](docs/etats.png)

*Pulse shows in the Mac's notch which terminal command is running, for how long, then whether it succeeded or failed. It never sends the command's arguments or output, listens only on 127.0.0.1 with a key, and writes nothing about your commands to disk. The rest of this page is in French.*

## Ce que contient ce dépôt

- **Ici** : le service, la commande `pulse` et le suivi de zsh. Ils marchent seuls : `pulse etat` donne la liste dans le terminal.
- **Pas ici** : l'affichage dans l'encoche des images ci-dessus. Il est dans ma version modifiée de [Boring Notch](https://github.com/TheBoredTeam/boring.notch), qui n'est pas publiée. Le [protocole](docs/conception-0.1.md#protocole) est décrit pour qui voudrait brancher un autre affichage.
- **Comment il a été fait** : le code est écrit avec un assistant IA, Claude Code. Le besoin, les choix, les essais et les corrections sont de moi.
- C'est un outil personnel et récent, essayé seulement sur mon Mac (macOS 27), sans promesse de suivi.

## Installer

Il faut macOS 14 ou plus récent, et Xcode.

```bash
swift build -c release
.build/release/pulse installer
```

`pulse installer` copie le programme dans `~/.local/bin`, crée la clé et lance le service à chaque ouverture de session. Même commande pour mettre à jour. `pulse retirer` arrête le service.

Pour suivre chaque commande tapée, ajouter à la fin de `~/.zshrc` :

```zsh
command -v pulse >/dev/null && eval "$(pulse shell)"
```

## Dans l'encoche

- **Fermée**, elle montre une seule activité, dans cet ordre : un résultat tout juste arrivé, une question de Claude, la commande la plus récente, puis une réponse de Claude pas encore vue.
- **Survol** : quand une activité est affichée, l'encoche s'ouvre après 1 seconde, sur l'onglet Pulse. Sinon, le délai est celui des réglages de Boring Notch.
- **Clic** : sur Claude, il ouvre la conversation. Sur une commande, il ouvre l'onglet.
- Les clics font vibrer le trackpad, si « Enable haptic feedback » est activé dans Boring Notch.

## Commandes tapées dans zsh

- Dans l'onglet Pulse, elles apparaissent aussitôt. À côté de l'encoche fermée, seulement après 3 secondes.
- Le titre est le nom du programme, avec le deuxième mot pour les outils connus : `npm test`, `git push`. Le reste de la ligne n'est jamais envoyé : il peut contenir un secret.
- Ignorés : les programmes où l'on reste (`vim`, `ssh`, `claude`…), les petites commandes comme `ls` et `cd`, celles lancées avec `&` ou mises en pause.
- `PULSE_IGNORE=(nom autre)` en ignore d'autres. `PULSE_ARRET=1` coupe tout dans un terminal.
- Les 20 dernières restent en mémoire, jusqu'à l'arrêt du service.

## Arrêter et relancer

Dans l'onglet Pulse :

- **Arrêter** fait la même chose que Ctrl+C dans le terminal de la commande. Un deuxième clic demande un arrêt plus ferme. Une commande lancée avec `sudo` ne peut pas être arrêtée ainsi.
- **Relancer** retape la dernière commande dans son terminal, s'il est à l'invite. Le bouton disparaît dès qu'une autre commande est lancée, si le dossier a changé ou si le terminal est fermé. La commande reste dans la mémoire de ce terminal, Pulse ne la connaît pas. Pas disponible pour `pulse run`.

## Claude Code

L'encoche fermée montre quand Claude **attend** une réponse, et quand il a **fini** après plus de 10 secondes. Les deux restent affichés jusqu'à l'ouverture de l'encoche ou la suite de la conversation. L'onglet montre aussi quand il travaille. Un clic ouvre la conversation dans l'app Claude, ou l'app de terminal où elle se trouve. Sont envoyés : le nom de la conversation, ou celui du dossier si elle n'en a pas encore, son numéro et l'app où elle est.

Le lien vers une conversation (`claude://claude.ai/epitaxy/…`) n'est pas documenté par Anthropic : s'il change, l'app s'ouvrira sans aller à la bonne conversation.

Dans `~/.claude/settings.json`, la même entrée pour chacun de ces événements : `UserPromptSubmit`, `PermissionRequest`, `Notification`, `PostToolBatch`, `ElicitationResult`, `Stop`, `StopFailure`, `Interrupt`, `SessionEnd`.

```json
{ "hooks": { "Stop": [{ "hooks": [{ "type": "command", "command": "~/.local/bin/pulse claude", "timeout": 5 }] }] } }
```

- Après une autorisation, « attend » reste affiché jusqu'à la fin de l'action autorisée : Claude Code ne prévient pas avant.
- Claude Code 2.1.176 ne signale pas les interruptions : la ligne reste « en cours » jusqu'au message suivant. La version 2.1.358 le fait.

## Choisir le titre avec `pulse run`

| Commande | Effet |
|---|---|
| `pulse run "Titre" -- commande` | Lance la commande et la montre |
| `pulse run -- commande` | Pareil, avec le nom du programme comme titre |
| `pulse etat` | Liste les commandes en cours et les dernières finies |

- Un alias ou une fonction du shell ne marche pas directement : `pulse run "Titre" -- zsh -ic "mon-alias"`.
- Avec `|` ou `&&`, même principe : `pulse run "Titre" -- sh -c "npm test && npm run build"`.
- Une réussite reste affichée 6 secondes, un échec jusqu'à l'ouverture de l'encoche.

## Ce qui est garanti

- Même sortie, même saisie, même code de retour, Ctrl+C et Ctrl+Z normaux.
- Sans service ou sans encoche, la commande marche pareil.
- Le service reçoit le titre, le début, le résultat et le numéro du programme, pour pouvoir l'arrêter. Jamais la commande, ses arguments ni sa sortie. Rien n'est écrit sur le disque.
- Le service n'est joignable que depuis ce Mac, avec une clé lisible par l'utilisateur seul (`~/.config/pulse/cle`).
- Une activité ne choisit que son titre, une ligne de 40 caractères. Les boutons et les mots affichés sont fixes, et il n'y a aucun champ de saisie : elle ne peut pas demander un mot de passe.
- Avec la clé, on peut arrêter une commande suivie ou relancer la dernière d'un terminal, mais pas en choisir une autre.

## Ma version de l'encoche, pour mémoire

L'encoche s'installe à part, depuis le dossier de Boring Notch : `./installer-perso.sh` construit l'app, la signe, copie l'ancienne dans `~/Sauvegardes` et la remplace. Il faut le certificat « Boring Notch perso » dans le trousseau : c'est lui qui évite de redonner l'accès au calendrier à chaque version.

## Comment ça marche

```
pulse run, zsh  ──début, fin──▶  pulse service  ──état──▶  encoche
```

- `Sources/PulseNoyau` : les règles d'état, le protocole et le registre. Ni réseau ni terminal.
- `Sources/pulse` : le service, la commande et l'installation.
- L'encoche est un autre projet : Pulse n'en contient aucun code.

Les choix sont expliqués dans [la conception](docs/conception-0.1.md).

## En cas de problème

| Ce que je vois | Quoi faire |
|---|---|
| « Le service Pulse ne répond pas » | `pulse installer`, puis lire `~/Library/Logs/pulse.log` |
| Une commande n'apparaît pas | Ouvrir un nouveau terminal, et vérifier qu'elle n'est pas ignorée |
| Pas de bouton Arrêter ou Relancer | Le terminal date d'avant la mise à jour : en ouvrir un nouveau |
| Claude n'apparaît pas | Vérifier les lignes `pulse claude` de `~/.claude/settings.json` |
| « raté » sans vrai problème | La commande a rendu un code d'erreur, comme `grep` quand il ne trouve rien |

## Tester

```bash
swift test
swift build && python3 essais/essais.py
```

`swift test` vérifie les règles. `essais.py` lance de vraies commandes, seules puis avec `pulse`, et compare. Il ne touche pas au service installé.

## Licence

[MIT](LICENSE).
