# Conception de Pulse 0.1

Validée le 30 décembre 2026.

But : `pulse run "Tests" -- npm test` lance n'importe quelle commande sans la modifier. L'encoche montre qu'elle tourne, depuis combien de temps, puis son résultat.

## Morceaux

| Morceau | Rôle |
|---|---|
| `pulse service` | Garde l'état en mémoire. Lancé par macOS à l'ouverture de session. |
| `pulse run` | Lance le programme et prévient le service. |
| Boring Notch, version personnelle | Affiche ce que dit le service, sans rien décider. |

Le service et la commande forment un seul programme, en Swift, sans dépendance. `PulseNoyau` contient les règles et le protocole.

## Liaison

- `127.0.0.1` avec une clé, dans un fichier lisible par l'utilisateur seul.
- Un socket Unix serait plus propre, mais le bac à sable de l'encoche le refuse, même avec une autorisation de lecture et d'écriture sur le fichier (testé sur macOS 27.3).

## Protocole

- Une ligne de JSON par message, avec un numéro de version : `debut`, `fin`, `suivre`.
- La connexion reste ouverte pendant la commande. Une coupure sans `fin` donne l'état « perdu ».
- Le service reçoit le titre, le début et le résultat. Jamais la commande, ses arguments ni sa sortie. Sans titre, il reçoit le nom du programme.
- Une demande sans la clé, trop longue ou mal formée ferme la connexion.

## Commande

- Le programme hérite du terminal : même sortie, même saisie, Ctrl+C et Ctrl+Z normaux.
- Même code de retour. Arrêté par un signal, `pulse` s'arrête par le même signal.
- Le service est prévenu après le lancement : il ne retarde jamais le départ de la commande.
- Service absent : aucune attente. Service bloqué : 0,5 seconde au plus, sans message, visible seulement si la commande finit avant.

## Affichage, encoche fermée

| État | À gauche | À droite |
|---|---|---|
| En cours | `/` et titre penché | temps écoulé |
| Réussi | titre droit, vert | « réussi », 6 secondes |
| Raté | `\` et titre, rouge | « raté », jusqu'à l'ouverture de l'encoche |
| Interrompu ou perdu | titre droit, gris | le mot, 6 secondes |

- Plusieurs commandes : la plus récente s'affiche.
- L'activité passe devant la musique.
- Elle s'affiche aussi en plein écran, autour d'une vraie encoche.
- Titre sur une ligne de 40 caractères, sans caractère de contrôle, sans bouton ni champ de saisie.

## Pannes

- Service arrêté : la commande continue, l'activité disparaît de l'encoche.
- L'encoche se reconnecte seule.

## Étapes

1. Règles d'état et tests
2. Protocole et service
3. `pulse run`, testé avec de vraies commandes, avec et sans service
4. Lancement automatique du service
5. Encoche, en une seule installation
6. README

## Ajouté ensuite, le 30 décembre 2026

- Commandes tapées dans zsh, suivies sans `pulse run` : `Sources/pulse/Shell.swift`. zsh ouvre lui-même la connexion, sans lancer de programme.
- Champ `auto` : l'encoche fermée attend 3 secondes. Message `oubli` : une commande mise en pause disparaît.
- Onglet Pulse : tout ce qui tourne et les 20 dernières finies, en mémoire seulement.
- Claude Code : `pulse claude` est appelé à chaque étape, envoie un message et se ferme. Le service surveille le programme, pour voir s'il est tué.
- Arrêter : le service envoie SIGINT, puis SIGTERM, au groupe de premier plan du terminal. Jamais SIGKILL.
- Relancer : après `fin`, zsh garde la connexion ouverte et attend un message. Il remplit alors la ligne, et `pulse touche` appuie sur Entrée, car zsh 5.9 ne valide pas une ligne sans touche.
- « Attend » et « fini » de Claude restent affichés jusqu'à l'ouverture de l'encoche : on les rate moins, sans son.
- Le nom de la conversation est lu à la fin de son fichier (`custom-title`), dont le format n'est pas promis. Sans nom, on garde celui du dossier.
- Un clic ouvre la conversation. Au survol, l'encoche attend 1 seconde au lieu de 0,3, pour laisser le temps de cliquer.
- Boring Notch est signé avec un certificat local. Sans lui, macOS voit une nouvelle app à chaque version et oublie ses autorisations.

Messages ajoutés : `claude`, `arreter`, `relancer` et `oubli`.

## Pas fait

Historique sur le disque, sons, modules, autres shells que zsh.
