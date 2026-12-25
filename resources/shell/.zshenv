# Cue shell integration. Loads your own files first and never edits them.
CUE_SHELL_DIR="$ZDOTDIR"
if [[ -n "$CUE_USER_ZDOTDIR" ]]; then ZDOTDIR="$CUE_USER_ZDOTDIR"; else ZDOTDIR="$HOME"; fi
[[ -r "$ZDOTDIR/.zshenv" ]] && source "$ZDOTDIR/.zshenv"
# Your .zshenv may choose its own ZDOTDIR. Remember it, then come back for the next file.
CUE_USER_ZDOTDIR="$ZDOTDIR"
ZDOTDIR="$CUE_SHELL_DIR"
