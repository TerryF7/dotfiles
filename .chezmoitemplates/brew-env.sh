printf '%s\n' "[Environment] Loading Homebrew..."
if ! brew_bin=$(PATH="${PATH:+$PATH:}/opt/homebrew/bin:/usr/local/bin" command -v brew); then
  printf '%s\n' "Homebrew is missing. Complete the Homebrew installation step first." >&2
  exit 1
fi

# Let set -e catch shellenv failures before eval.
brew_env=$("$brew_bin" shellenv sh)
eval "$brew_env"
unset brew_bin brew_env
printf '%s\n' "[Environment] Homebrew ready."
