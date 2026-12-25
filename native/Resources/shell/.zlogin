ZDOTDIR="$NOKTO_USER_ZDOTDIR"
[[ -r "$ZDOTDIR/.zlogin" ]] && source "$ZDOTDIR/.zlogin"
NOKTO_USER_ZDOTDIR="$ZDOTDIR"
[[ "zlogin" == zprofile ]] && ZDOTDIR="$NOKTO_SHELL_DIR"
true
