#pragma once
/// The shell on a server tells which command ran, where and how it ended, the way the shell on your Mac does. Your own start files run first and are never edited.
/// zsh reads this file first, gives ZDOTDIR back at once and goes on with yours.
static const char MARKS_ZSH[] =
  "# Nokto: tells the terminal which command ran and how it ended. Your own files are read as always.\n"
  "if [[ -n \"$NOKTO_ZD\" ]]; then ZDOTDIR=\"$NOKTO_ZD\"; else unset ZDOTDIR; fi; unset NOKTO_ZD\n"
  "[[ -r \"${ZDOTDIR:-$HOME}/.zshenv\" ]] && source \"${ZDOTDIR:-$HOME}/.zshenv\"\n"
  "if [[ -o interactive ]]; then\n"
  "  typeset -ga precmd_functions preexec_functions\n"
  "  __nokto_preexec() { emulate -L zsh; __nokto_ran=1; local s=\"$1\"; s=\"${s//\\\\/\\\\\\\\}\"; s=\"${s//$'\\n'/\\\\x0a}\"; s=\"${s//;/\\\\x3b}\"; s=\"${s//[[:cntrl:]]/ }\"; print -rn -- $'\\e]633;E;'\"$s\"$'\\a\\e]133;C\\a' }\n"
  "  __nokto_precmd() { local code=$?; [[ -n \"$__nokto_ran\" ]] && print -rn -- $'\\e]133;D;'\"$code\"$'\\a'; __nokto_ran=; print -rn -- $'\\e]7;file://'\"${HOST}${PWD}\"$'\\a\\e]133;A\\a'; return $code }\n"
  "  precmd_functions=(__nokto_precmd $precmd_functions); preexec_functions+=(__nokto_preexec)\n"
  "fi\n";
/// bash runs this before its first prompt, after your files, and only when they left PROMPT_COMMAND in place. It needs bash 4.4.
/// The history leaves out what starts with a space, so a line that may not be the one you typed is marked with F and compared with the screen.
#define MARKS_FIRST "eval \"$NOKTO_BASH\""
static const char MARKS_BASH[] =
  "__nokto_c=$?; unset NOKTO_BASH; export -n PROMPT_COMMAND; __nokto_o=${PROMPT_COMMAND/'eval \"$NOKTO_BASH\"'/:}; PROMPT_COMMAND=$__nokto_o\n"
  "if [ \"${BASH_VERSINFO[0]}${BASH_VERSINFO[1]}\" -ge 44 ] && [ -z \"$PS0\" ]; then\n"
  "__nokto_n() { local h; h=$(HISTTIMEFORMAT= history 1); h=${h#\"${h%%[![:space:]]*}\"}; __nokto_t=${h#*[ \\*] }; __nokto_t=${__nokto_t# }; h=${h%%[!0-9]*}; __nokto_i=${h:-0}; }\n"
  "__nokto_e() { local k=E s; __nokto_n; [ \"$__nokto_i\" = \"$__nokto_h\" ] && k=F; s=${__nokto_t//\\\\/\\\\\\\\}; s=${s//$'\\n'/\\\\x0a}; s=${s//;/\\\\x3b}; s=${s//[[:cntrl:]]/ }; printf '\\033]633;%s;%s\\007\\033]133;C\\007' \"$k\" \"$s\"; }\n"
  "__nokto_p() { local c=$?; [ \"$__nokto_r\" = 1 ] && printf '\\033]133;D;%s\\007' \"$c\"; __nokto_r=0; __nokto_n; __nokto_h=$__nokto_i; printf '\\033]7;file://%s%s\\007\\033]133;A\\007' \"$HOSTNAME\" \"$PWD\"; return $c; }\n"
  "PS0='${__nokto_z[__nokto_r=1]}$(__nokto_e)'; PROMPT_COMMAND=\"__nokto_p;$__nokto_o\"; (exit $__nokto_c); __nokto_p\n"
  "fi; unset __nokto_o __nokto_c\n";
