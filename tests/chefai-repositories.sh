#!/usr/bin/env bash
set -Eeuo pipefail

bootstrap=$(cd "$(dirname "$0")/.." && pwd)/scripts/wsl-bootstrap.sh
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
real_git=$(command -v git)
mkdir -p "$fixture/bin"

cat > "$fixture/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -eu
case "$*" in
  *user/memberships/orgs/Chefai-Solucoes*) printf 'active\n' ;;
  *--paginate*orgs/Chefai-Solucoes/repos\?type=all\&per_page=100*)
    printf '%s\n' 'git@github.com:Chefai-Solucoes/alpha.git' 'git@github.com:Chefai-Solucoes/beta.git' ;;
  *) exit 1 ;;
esac
EOF
cat > "$fixture/bin/git" <<'EOF'
#!/usr/bin/env bash
set -eu
if [[ "${1:-}" == '-c' && "${3:-}" == 'clone' ]]; then
  [[ "$2" == 'core.sshCommand=ssh -o IdentitiesOnly=yes -i test-key' ]]
  [[ "$4" == '--' ]]
  "$REAL_GIT" init -q "$6"
  "$REAL_GIT" -C "$6" remote add origin "$5"
  [[ "${5##*/}" != "${FAIL_REPO:-}" ]] || exit 1
  printf '%s\n' "$5" >> "$CLONE_LOG"
else
  exec "$REAL_GIT" "$@"
fi
EOF
chmod +x "$fixture/bin/gh" "$fixture/bin/git"

prepare_home() {
  mkdir -p "$1"
  touch "$1/.gitconfig"
  "$real_git" config --file "$1/.gitconfig-chef-ai" core.sshCommand 'ssh -o IdentitiesOnly=yes -i test-key'
}

run_clone() {
  env HOME="$1" PATH="$fixture/bin:$PATH" REAL_GIT="$real_git" CLONE_LOG="$fixture/clones" FAIL_REPO="${2:-}" \
    bash "$bootstrap" chefai-repositories
}

fresh="$fixture/fresh"
prepare_home "$fresh"
if run_clone "$fresh" beta.git; then
  echo 'FAIL: a failed clone must leave the step pending' >&2
  exit 1
fi
[[ -d "$fresh/development/chefai/alpha/.git" ]]
[[ ! -e "$fresh/development/chefai/beta" ]]
printf 'local work\n' > "$fresh/development/chefai/alpha/unfinished.txt"
run_clone "$fresh"
run_clone "$fresh"
[[ -d "$fresh/development/chefai/beta/.git" ]]
[[ $(wc -l < "$fixture/clones") -eq 2 ]]
[[ $(cat "$fresh/development/chefai/alpha/unfinished.txt") == 'local work' ]]
[[ $("$real_git" config --file "$fresh/.gitconfig" --get "includeIf.gitdir:$fresh/development/chefai/.path") == "$fresh/.gitconfig-chef-ai" ]]

legacy="$fixture/legacy"
prepare_home "$legacy"
mkdir -p "$legacy/development/chef-ai"
"$real_git" init -q "$legacy/development/chef-ai/alpha"
"$real_git" -C "$legacy/development/chef-ai/alpha" remote add origin 'https://github.com/Chefai-Solucoes/alpha.git'
run_clone "$legacy"
[[ "$legacy/development/chefai/alpha" -ef "$legacy/development/chef-ai/alpha" ]]
[[ -d "$legacy/development/chefai/beta/.git" ]]
[[ $(wc -l < "$fixture/clones") -eq 3 ]]

conflict="$fixture/conflict"
prepare_home "$conflict"
mkdir -p "$conflict/development/chefai/alpha"
printf 'keep me\n' > "$conflict/development/chefai/alpha/local.txt"
if run_clone "$conflict"; then
  echo 'FAIL: an unrelated destination must not be overwritten' >&2
  exit 1
fi
[[ $(cat "$conflict/development/chefai/alpha/local.txt") == 'keep me' ]]

echo 'PASS: ChefAI clones, retry, existing work and legacy layout'
