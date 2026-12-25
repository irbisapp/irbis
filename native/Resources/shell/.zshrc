ZDOTDIR="$CUE_USER_ZDOTDIR"
# /etc/zshrc already picked a history file from Cue's folder. Put it back where yours lives.
[[ "$HISTFILE" == "$CUE_SHELL_DIR"/* ]] && HISTFILE="$ZDOTDIR/.zsh_history"
[[ -r "$ZDOTDIR/.zshrc" ]] && source "$ZDOTDIR/.zshrc"

if [[ -o interactive ]]; then
  autoload -Uz add-zsh-hook
  __cue_enc() { local s="$1"; s="${s//\\/\\\\}"; s="${s//$'\n'/\\x0a}"; s="${s//;/\\x3b}"; s="${s//[[:cntrl:]]/ }"; print -rn -- "$s" }
  __cue_preexec() { __cue_ran=1; print -rn -- $'\e]633;E;'"$(__cue_enc "$1")"$'\a\e]133;C\a' }
  __cue_precmd() {
    local code=$?
    [[ -n "$__cue_ran" ]] && print -rn -- $'\e]133;D;'"$code"$'\a'
    __cue_ran=
    print -rn -- $'\e]7;file://'"${HOST}${PWD}"$'\a\e]133;A\a'
    return $code
  }
  add-zsh-hook preexec __cue_preexec
  precmd_functions=(__cue_precmd $precmd_functions)
fi
# Non-login shells never reach .zlogin, so hand ZDOTDIR back here.
[[ -o login ]] && ZDOTDIR="$CUE_SHELL_DIR"
true
