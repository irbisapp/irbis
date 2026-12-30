# Irbis shell integration. Loads your own files first and never edits them.
IRBIS_SHELL_DIR="$ZDOTDIR"
if [[ -n "$IRBIS_USER_ZDOTDIR" ]]; then ZDOTDIR="$IRBIS_USER_ZDOTDIR"; else ZDOTDIR="$HOME"; fi
[[ -r "$ZDOTDIR/.zshenv" ]] && source "$ZDOTDIR/.zshenv"
# Your .zshenv may choose its own ZDOTDIR. Remember it, then come back for the next file.
IRBIS_USER_ZDOTDIR="$ZDOTDIR"
ZDOTDIR="$IRBIS_SHELL_DIR"
