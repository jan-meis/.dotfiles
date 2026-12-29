#!/usr/bin/env bash

# Link tracked home configuration files, never directories or repository tooling.
# System configuration under etc/ and usr/ is deliberately not installed here.
set -u

abort() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P) || abort 'Cannot locate script directory.'
repo=$(git -C "$script_dir" rev-parse --show-toplevel 2>/dev/null) || abort 'Script must be inside the dotfiles Git repository.'
script="$script_dir/$(basename -- "${BASH_SOURCE[0]}")"
case "$script" in
    "$repo"/*) ;;
    *) abort 'Script must be inside the dotfiles Git repository.' ;;
esac
git -C "$repo" ls-files --error-unmatch -- "${script#"$repo"/}" >/dev/null 2>&1 ||
    abort 'Script must belong to the dotfiles Git repository.'
[[ -n ${HOME:-} && $HOME = /* ]] || abort 'HOME must be an absolute path.'

failures=()
linked=0
unchanged=0
while IFS= read -r -d '' relative; do
    case "$relative" in
        .gitignore) continue ;;
        .config/*) ;;
        .*) [[ $relative != */* ]] || continue ;;
        *) continue ;;
    esac

    source="$repo/$relative"
    # Ignore tracked files deleted locally, and never link directories.
    [[ -f $source ]] || continue
    destination="$HOME/$relative"

    if [[ -L $destination && $destination -ef $source ]]; then
        unchanged=$((unchanged + 1))
        continue
    fi
    if [[ -e $destination || -L $destination ]]; then
        failures+=("$destination: already exists (wanted a symlink to $source)")
        continue
    fi
    if ! mkdir -p -- "$(dirname -- "$destination")" 2>/dev/null; then
        failures+=("$destination: could not create parent directory")
        continue
    fi
    if ln -s -- "$source" "$destination" 2>/dev/null; then
        linked=$((linked + 1))
    else
        failures+=("$destination: could not create symlink to $source")
    fi
done < <(git -C "$repo" ls-files -z)

printf 'Linked %d files; %d already linked.\n' "$linked" "$unchanged"
if (( ${#failures[@]} )); then
    printf '\nCould not link %d files (existing paths were left untouched):\n' "${#failures[@]}" >&2
    printf '  %s\n' "${failures[@]}" >&2
    exit 1
fi
