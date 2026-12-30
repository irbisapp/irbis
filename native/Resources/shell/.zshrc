ZDOTDIR="$IRBIS_USER_ZDOTDIR"
# /etc/zshrc already picked a history file from Irbis's folder. Put it back where yours lives.
[[ "$HISTFILE" == "$IRBIS_SHELL_DIR"/* ]] && HISTFILE="$ZDOTDIR/.zsh_history"
[[ -r "$ZDOTDIR/.zshrc" ]] && source "$ZDOTDIR/.zshrc"

# The irbis command, after your own programs.
[[ -n "$IRBIS_BIN" && ":$PATH:" != *":$IRBIS_BIN:"* ]] && PATH="$PATH:$IRBIS_BIN"
if [[ -o interactive ]]; then
  autoload -Uz add-zsh-hook
  __irbis_enc() { local s="$1"; s="${s//\\/\\\\}"; s="${s//$'\n'/\\x0a}"; s="${s//;/\\x3b}"; s="${s//[[:cntrl:]]/ }"; print -rn -- "$s" }
  __irbis_preexec() { __irbis_ran=1; print -rn -- $'\e]633;E;'"$(__irbis_enc "$1")"$'\a\e]133;C\a' }
  __irbis_precmd() {
    local code=$?
    [[ -n "$__irbis_ran" ]] && print -rn -- $'\e]133;D;'"$code"$'\a'
    __irbis_ran=
    print -rn -- $'\e]7;file://'"${HOST}${PWD}"$'\a\e]133;A\a'
    return $code
  }
  add-zsh-hook preexec __irbis_preexec
  precmd_functions=(__irbis_precmd $precmd_functions)
fi
# Non-login shells never reach .zlogin, so hand ZDOTDIR back here.
[[ -o login ]] && ZDOTDIR="$IRBIS_SHELL_DIR"
true
