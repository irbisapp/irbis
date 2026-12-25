ZDOTDIR="$CUE_USER_ZDOTDIR"
[[ -r "$ZDOTDIR/.zprofile" ]] && source "$ZDOTDIR/.zprofile"
CUE_USER_ZDOTDIR="$ZDOTDIR"
[[ "zprofile" == zprofile ]] && ZDOTDIR="$CUE_SHELL_DIR"
true
