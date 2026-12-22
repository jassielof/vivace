#vivace completion
_vivace_completion() {
  local -a reply
  local line value
  for line in "${(@f)$(vivace __complete "${(@)words[2,-1]}")}"; do
    [[ -n $line ]] || continue
    value=${line%%$'\t'*}
    if [[ $line == *$'\t'* ]]; then
      reply+=("${value//:/\\:}:${line#*$'\t'}")
    else
      reply+=("${value//:/\\:}")
    fi
  done
  _describe 'values' reply
}
compdef _vivace_completion vivace
