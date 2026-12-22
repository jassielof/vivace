function __vivace_complete
  set -l tokens (commandline -opc)
  set -l current (commandline -ct)
  set -e tokens[1]
  vivace __complete $tokens "$current"
end
complete -f -c vivace -a "(__vivace_complete)"
