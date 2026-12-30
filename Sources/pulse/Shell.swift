import Foundation

/// `pulse shell` : le code que zsh charge pour prévenir le service à chaque commande tapée.
/// zsh ouvre lui-même la connexion : aucun programme n'est lancé en plus.
enum Shell {
    static var code: String {
        let cle = "'" + Reglages.fichierCle.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "_pulse_cle=\(cle) _pulse_port=\(Reglages.port)\n" + script
    }

    private static let script = #"""
        if [[ -o interactive ]] && zmodload zsh/net/tcp zsh/system zsh/datetime 2>/dev/null; then
          typeset -g _pulse_fd=
          # Où l'on reste, ou qui ne dit rien d'utile. Pour en ajouter : PULSE_IGNORE=(mon-programme autre)
          typeset -gA _pulse_ignore=()
          () { local n; for n; do _pulse_ignore[$n]=1; done } \
            pulse vim nvim vi nano emacs less more man ssh mosh telnet top htop btop yazi ranger lazygit zellij tmux screen fzf \
            claude codex opencode zsh bash sh fish su mysql psql sqlite3 redis-cli irb ftp sftp watch \
            ls ll la l pwd clear exit logout history which where whence type echo print printf alias unalias aide fg bg jobs wait kill true false :
          # Avec ces outils, le deuxième mot dit ce qui se passe et n'est jamais un secret.
          typeset -gA _pulse_deux=()
          () { local n; for n; do _pulse_deux[$n]=1; done } \
            npm pnpm yarn bun npx git gh cargo swift go docker docker-compose brew make just composer symfony php pip pip3 uv poetry kubectl terraform xcodebuild gradle mvn

          # Met dans REPLY le nom à afficher. Faux s'il ne faut rien montrer. Le reste de la ligne n'est jamais envoyé.
          _pulse_titre() {
            emulate -L zsh
            setopt extendedglob
            local -a mots=(${(z)1})
            local mot nom simple='[a-z][a-z0-9:_-]#'
            integer i=1
            [[ ${mots[-1]:-} == ('&'|'&!'|'&|') ]] && return 1
            while (( i <= $#mots )); do
              mot=${(Q)mots[i]}
              case $mots[i] in
                (';'|'&&'|'||'|'|'|'{'|'('|'!'|$'\n'|[A-Za-z_][A-Za-z0-9_]#=*) (( i++ )); continue;;
                (sudo|env|time|command|builtin|noglob|nocorrect|exec|nohup|caffeinate|nice)
                  (( i++ ))
                  while [[ ${mots[i]:-} == -* ]]; do [[ $mot == sudo && $mots[i] == -[ugphCRTD] ]] && (( i++ )); (( i++ )); done
                  continue;;
                # Se déplacer ou régler le terminal : ce qui compte vient après.
                (cd|z|zi|pushd|popd|source|.|export|typeset|local|set|setopt|unset|eval|dev|ecole|cracode)
                  while (( i <= $#mots )) && [[ $mots[i] != (';'|'&&'|'||') ]]; do (( i++ )); done
                  continue;;
              esac
              nom=${mot:t}
              break
            done
            nom=${nom//[^[:alnum:]._+-]/}
            [[ -n $nom && -z ${_pulse_ignore[$nom]:-} ]] || return 1
            (( ${PULSE_IGNORE[(Ie)$nom]:-0} )) && return 1
            local a=${mots[i+1]:-} b=${mots[i+2]:-}
            # Sans fichier, ces langages ouvrent une session où l'on reste.
            [[ $nom == (python|python3|node|ruby|php|swift|bun) && $a == ('') ]] && return 1
            if [[ -n ${_pulse_deux[$nom]:-} && $a == $~simple && $#a -le 24 ]]; then
              nom+=" $a"
              [[ $a == run && $b == $~simple && $#b -le 24 ]] && nom+=" $b"
            fi
            REPLY=${nom[1,40]}
          }

          _pulse_avant() {
            emulate -L zsh
            _pulse_fd=
            [[ -z ${PULSE_ARRET:-} ]] || return 0
            local REPLY cle titre
            _pulse_titre "$3" || return 0
            titre=$REPLY
            { IFS= read -r cle < $_pulse_cle } 2>/dev/null
            [[ -n $cle ]] || return 0
            float debut=$EPOCHREALTIME
            ztcp 127.0.0.1 $_pulse_port 2>/dev/null || return 0
            # La copie se ferme seule dans les programmes lancés : ils n'héritent pas de la connexion.
            sysopen -r -w -o cloexec -u _pulse_fd /dev/fd/$REPLY 2>/dev/null
            ztcp -c $REPLY
            # Un service bloqué ne doit gêner qu'une fois.
            (( EPOCHREALTIME - debut > 1 )) && PULSE_ARRET=1
            _pulse_dire "{\"v\":1,\"type\":\"debut\",\"auto\":true,\"titre\":\"$titre\",\"cle\":\"$cle\"}"
            return 0
          }

          _pulse_apres() {
            local code=$?
            emulate -L zsh
            [[ -n $_pulse_fd ]] || return 0
            # 145, 146, 149 et 150 : la commande est en pause, par exemple avec Ctrl+Z.
            if [[ $code == (145|146|149|150) ]]; then _pulse_dire '{"v":1,"type":"oubli"}'
            else _pulse_dire "{\"v\":1,\"type\":\"fin\",\"code\":$code}"; fi
            [[ -n $_pulse_fd ]] && exec {_pulse_fd}>&-
            _pulse_fd=
            return 0
          }

          # Le service a pu s'arrêter entre-temps : ni message, ni signal.
          _pulse_dire() {
            setopt localoptions localtraps
            trap '' PIPE
            [[ -n $_pulse_fd ]] && print -r -u $_pulse_fd -- "$1" 2>/dev/null
            return 0
          }

          autoload -Uz add-zsh-hook
          add-zsh-hook preexec _pulse_avant
          add-zsh-hook precmd _pulse_apres
        fi
        """#
}
