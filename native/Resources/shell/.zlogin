ZDOTDIR="$CUE_USER_ZDOTDIR"
[[ -r "$ZDOTDIR/.zlogin" ]] && source "$ZDOTDIR/.zlogin"
CUE_USER_ZDOTDIR="$ZDOTDIR"
[[ "zlogin" == zprofile ]] && ZDOTDIR="$CUE_SHELL_DIR"
true
