ZDOTDIR="$IRBIS_USER_ZDOTDIR"
[[ -r "$ZDOTDIR/.zprofile" ]] && source "$ZDOTDIR/.zprofile"
IRBIS_USER_ZDOTDIR="$ZDOTDIR"
[[ "zprofile" == zprofile ]] && ZDOTDIR="$IRBIS_SHELL_DIR"
true
