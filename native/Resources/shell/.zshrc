ZDOTDIR="$NOKTO_USER_ZDOTDIR"
# /etc/zshrc already picked a history file from Nokto's folder. Put it back where yours lives.
[[ "$HISTFILE" == "$NOKTO_SHELL_DIR"/* ]] && HISTFILE="$ZDOTDIR/.zsh_history"
[[ -r "$ZDOTDIR/.zshrc" ]] && source "$ZDOTDIR/.zshrc"

# The nokto command, after your own programs.
[[ -n "$NOKTO_BIN" && ":$PATH:" != *":$NOKTO_BIN:"* ]] && PATH="$PATH:$NOKTO_BIN"
if [[ -o interactive ]]; then
  autoload -Uz add-zsh-hook
  __nokto_enc() { local s="$1"; s="${s//\\/\\\\}"; s="${s//$'\n'/\\x0a}"; s="${s//;/\\x3b}"; s="${s//[[:cntrl:]]/ }"; print -rn -- "$s" }
  __nokto_preexec() { __nokto_ran=1; print -rn -- $'\e]633;E;'"$(__nokto_enc "$1")"$'\a\e]133;C\a' }
  __nokto_precmd() {
    local code=$?
    [[ -n "$__nokto_ran" ]] && print -rn -- $'\e]133;D;'"$code"$'\a'
    __nokto_ran=
    print -rn -- $'\e]7;file://'"${HOST}${PWD}"$'\a\e]133;A\a'
    return $code
  }
  add-zsh-hook preexec __nokto_preexec
  precmd_functions=(__nokto_precmd $precmd_functions)
fi
# Non-login shells never reach .zlogin, so hand ZDOTDIR back here.
[[ -o login ]] && ZDOTDIR="$NOKTO_SHELL_DIR"
true
