ZDOTDIR="$IRBIS_USER_ZDOTDIR"
[[ -r "$ZDOTDIR/.zlogin" ]] && source "$ZDOTDIR/.zlogin"
IRBIS_USER_ZDOTDIR="$ZDOTDIR"
[[ "zlogin" == zprofile ]] && ZDOTDIR="$IRBIS_SHELL_DIR"
true
