ZDOTDIR="$NOKTO_USER_ZDOTDIR"
[[ -r "$ZDOTDIR/.zprofile" ]] && source "$ZDOTDIR/.zprofile"
NOKTO_USER_ZDOTDIR="$ZDOTDIR"
[[ "zprofile" == zprofile ]] && ZDOTDIR="$NOKTO_SHELL_DIR"
true
