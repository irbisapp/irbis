# Irbis shell integration. Loads your own files first and never edits them.
NOKTO_SHELL_DIR="$ZDOTDIR"
if [[ -n "$NOKTO_USER_ZDOTDIR" ]]; then ZDOTDIR="$NOKTO_USER_ZDOTDIR"; else ZDOTDIR="$HOME"; fi
[[ -r "$ZDOTDIR/.zshenv" ]] && source "$ZDOTDIR/.zshenv"
# Your .zshenv may choose its own ZDOTDIR. Remember it, then come back for the next file.
NOKTO_USER_ZDOTDIR="$ZDOTDIR"
ZDOTDIR="$NOKTO_SHELL_DIR"
