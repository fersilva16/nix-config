#!/usr/bin/env bash

usage="usage: nix-rebuild [HOST...] [--all] [--dry] [-- rebuild args...]

  No HOST    this machine.
  HOST...    one or more machines by name (vega, polaris, altair), in the order given.
  --all      every machine. altair goes last.
  --dry      print what would happen, change nothing: darwin-rebuild check on vega,
             nixos-rebuild dry-activate on the others, and no pull.
  -- ARGS    passed to darwin-rebuild or nixos-rebuild (nix-rebuild polaris -- --show-trace)."
remote=/run/current-system/sw/bin/nix-rebuild
repo="$HOME/nix-config"
# --all's order: altair last, since a switch there restarts the hub the others report to.
known=(vega polaris altair)

hosts=()
all=
dry=
while (($#)); do
  case "$1" in
    --all) all=1 ;;
    --dry) dry=1 ;;
    -h | --help)
      echo "$usage"
      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*)
      printf 'nix-rebuild: unknown option %s\n%s\n' "$1" "$usage" >&2
      exit 2
      ;;
    *)
      if [[ " ${known[*]} " != *" $1 "* ]]; then
        echo "nix-rebuild: unknown host $1; known: ${known[*]}" >&2
        exit 2
      fi
      hosts+=("$1")
      ;;
  esac
  shift
done

if [[ $all ]]; then
  if ((${#hosts[@]})); then
    echo "nix-rebuild: give HOST... or --all, not both" >&2
    exit 2
  fi
  hosts=("${known[@]}")
elif ((${#hosts[@]} == 0)); then
  hosts=("${here:?}")
fi

# The machine that builds each host. altair is too small to build itself.
builder_of() {
  case "$1" in
    vega) echo vega ;;
    polaris | altair) echo polaris ;;
  esac
}

warn() { printf '\033[33m%s\033[0m\n' "$*" >&2; }
alarm() { printf '\a\033[1;31m%s\033[0m\n' "$*" >&2; }

# main with nothing uncommitted follows origin, so a forgotten pull never
# deploys an old main. Any other state builds as it is.
sync_repo() {
  local branch
  branch="$(git -C "$repo" branch --show-current)"
  if [[ $branch == main && -z "$(git -C "$repo" status --porcelain)" ]]; then
    if [[ $dry ]]; then
      warn "Would pull main first; --dry builds it as it is."
    else
      git -C "$repo" pull -q --ff-only || warn "Could not pull main; building it as it is."
    fi
  else
    warn "Building ${branch:-a detached HEAD} in $repo as it is, without a pull."
  fi
}

build_here() {
  local target=$1
  shift
  sync_repo
  if [[ $target == vega ]]; then
    sudo darwin-rebuild "$([[ $dry ]] && echo check || echo switch)" --flake "$repo#vega" "$@"
  else
    local action
    action="$([[ $dry ]] && echo dry-activate || echo switch)"
    if [[ $target == "$here" ]]; then
      sudo nixos-rebuild "$action" --flake "$repo#$target" "$@"
    else
      nixos-rebuild "$action" --flake "$repo#$target" --target-host "$target" --sudo "$@"
    fi
  fi
}

alive() { ssh -o ConnectTimeout=5 -o BatchMode=yes "$1" true 2>/dev/null; }

rebuild() {
  local target=$1 builder
  shift
  builder="$(builder_of "$target")"

  if [[ $here == "$builder" || $here == "$target" ]]; then
    build_here "$target" "$@"
    return
  fi

  local args=("$target")
  [[ $dry ]] && args+=(--dry)
  (($#)) && args+=(-- "$@")

  if alive "$builder"; then
    ssh -t "$builder" "$remote" "${args[@]}"
    return
  fi

  alarm "$builder is not reachable, so it cannot build $target."
  if [[ $builder != "$target" ]] && alive "$target"; then
    local answer
    read -r -p "Build $target on $target itself instead? [y/N] " answer
    if [[ $answer == [yY]* ]]; then
      ssh -t "$target" "$remote" "${args[@]}"
      return
    fi
  fi
  return 1
}

failed=()
for target in "${hosts[@]}"; do
  ((${#hosts[@]} > 1)) && printf '\033[1m==> %s\033[0m\n' "$target" >&2
  rebuild "$target" "$@" || failed+=("$target")
done

if ((${#failed[@]})); then
  alarm "nix-rebuild failed on: ${failed[*]}"
  exit 1
fi
