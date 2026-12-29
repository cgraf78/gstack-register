# shellcheck shell=bash
# Conservative ownership detection and removal.

# Portable byte-equality for currency checks. `cmp` lives in diffutils, which
# minimal images (Arch, Fedora/RHEL families) do not install; `cksum` is POSIX
# and present everywhere coreutils or busybox is. Prefer cmp when available
# (early exit on first difference), otherwise compare checksums. Missing files
# are never equal, so a deleted target always repairs.
_gstack_register_files_equal() {
  local left="$1" right="$2"
  [[ -f "$left" ]] || return 1
  [[ -f "$right" ]] || return 1
  if command -v cmp >/dev/null 2>&1; then
    cmp -s "$left" "$right"
    return
  fi
  [[ "$(cksum <"$left")" == "$(cksum <"$right")" ]]
}

# Whether a link target is in a gstack checkout. This proves nothing about who
# made the link: neither this provider nor the dotfiles code before it ever
# linked an agent to the checkout. Only _gstack_register_name_kept asks.
_gstack_register_points_to_gstack() {
  case "$1" in
    gstack/* | */garrytan/gstack | */garrytan/gstack/*) return 0 ;;
  esac
  local source_dir
  source_dir=$(gstack_register_source_dir) || return 1
  [[ "$1/" == "$source_dir"/* ]]
}

_GSTACK_REGISTER_GENERATED_ROOTS_FOR=''
_GSTACK_REGISTER_GENERATED_ROOTS=()

_gstack_register_points_to_generated_skills() {
  local roots_for="${HOME:-}:${XDG_DATA_HOME:-}" shared opencode
  # A sync asks this several times for every skill of every agent, and each path
  # costs a few processes.
  if [[ "$_GSTACK_REGISTER_GENERATED_ROOTS_FOR" != "$roots_for" ]]; then
    shared=$(_gstack_register_generated_skills_dir) || return 1
    opencode=$(_gstack_register_opencode_generated_skills_dir) || return 1
    _GSTACK_REGISTER_GENERATED_ROOTS=("$shared" "$opencode")
    _GSTACK_REGISTER_GENERATED_ROOTS_FOR=$roots_for
  fi

  case "$1" in
    "${_GSTACK_REGISTER_GENERATED_ROOTS[0]}" | "${_GSTACK_REGISTER_GENERATED_ROOTS[0]}"/* | \
      "${_GSTACK_REGISTER_GENERATED_ROOTS[1]}" | "${_GSTACK_REGISTER_GENERATED_ROOTS[1]}"/* | \
      .gstack/dotfiles-skills | .gstack/dotfiles-skills/* | \
      */.gstack/dotfiles-skills | */.gstack/dotfiles-skills/* | \
      .gstack/dotfiles-opencode-skills | .gstack/dotfiles-opencode-skills/* | \
      */.gstack/dotfiles-opencode-skills | */.gstack/dotfiles-opencode-skills/*)
      return 0
      ;;
  esac
  return 1
}

_gstack_register_managed_marker() {
  printf '%s/.gstack-register-managed\n' "$1"
}

_gstack_register_legacy_managed_marker() {
  printf '%s/.dotfiles-managed-gstack\n' "$1"
}

_gstack_register_dir_has_managed_marker() {
  local marker
  for marker in "$1/.gstack-register-managed" "$1/.dotfiles-managed-gstack"; do
    [[ -f "$marker" && ! -L "$marker" ]] && return 0
  done
  return 1
}

_gstack_register_mark_managed_dir() {
  local dir="$1" marker
  mkdir -p "$dir" || return 1
  marker=$(_gstack_register_managed_marker "$dir")
  # A link of the user in its place would have its target emptied.
  [[ -e "$marker" || -L "$marker" ]] || : >"$marker" || return 1
  # Once the new marker is durable, discard the old provider identity. Readers
  # keep recognizing it for safe takeover of machines not yet migrated.
  rm -f "$(_gstack_register_legacy_managed_marker "$dir")"
}

_gstack_register_skill_md_is_managed() {
  local skill_md="$1"
  [[ -f "$skill_md" ]] || return 1
  grep -Eq \
    '^<!-- (gstack-register-source|dotfiles-managed-source): .*/garrytan/gstack(/.*/)?SKILL[.]md -->$' \
    "$skill_md" 2>/dev/null
}

_gstack_register_opencode_root_is_managed() {
  local root="$1"
  [[ -d "$root" && ! -L "$root" ]] || return 1
  _gstack_register_dir_has_managed_marker "$root" && return 0
  [[ -L "$root/SKILL.md" ]] &&
    _gstack_register_points_to_generated_skills "$(readlink "$root/SKILL.md")"
}

# Whether DST is a link that this provider made: it names every link after the
# generated gstack-* skill that it points to. Any other link is the user's.
_gstack_register_link_is_managed() {
  local dst="$1" link_dest
  [[ -L "$dst" ]] && _gstack_register_is_prefixed_skill_name "${dst##*/}" || return 1
  link_dest=$(readlink "$dst" 2>/dev/null) || return 1
  [[ "${link_dest##*/}" == "${dst##*/}" ]] &&
    _gstack_register_points_to_generated_skills "$link_dest"
}

# Whether DIR is a skill folder that this provider wrote. A marker or a source
# line alone does not say so, because a copy that the user made and renamed has
# them too: the folder must have one of our names, and its skill the same one.
_gstack_register_copy_is_managed() {
  local dir="$1" base="${1##*/}" name
  [[ -d "$dir" && ! -L "$dir" && ! -L "$dir/SKILL.md" ]] || return 1
  case "$base" in
    gstack | gstack-*) ;;
    *) return 1 ;;
  esac
  # The generated trees are not a place for skills of the user, so a sync repairs
  # whatever is in them.
  if _gstack_register_points_to_generated_skills "$dir"; then
    _gstack_register_dir_has_managed_marker "$dir" ||
      _gstack_register_skill_md_is_managed "$dir/SKILL.md"
    return
  fi
  if ! _gstack_register_skill_md_is_managed "$dir/SKILL.md"; then
    _gstack_register_dir_has_managed_marker "$dir" || return 1
    # The marker came along with a copy in which the user wrote a skill that has
    # no name yet. An empty or missing SKILL.md is a write that broke off.
    [[ ! -s "$dir/SKILL.md" ]] || grep -q '^name:' "$dir/SKILL.md" 2>/dev/null || return 1
  fi
  # Skills that OpenCode got keep the source name, without the prefix.
  name=$(_gstack_register_skill_name "$dir")
  [[ "$name" == "$base" || "gstack-$name" == "$base" ]]
}

_gstack_register_skill_dir_is_managed() {
  if [[ -L "$1" ]]; then
    _gstack_register_link_is_managed "$1"
  else
    _gstack_register_copy_is_managed "$1"
  fi
}

# Whether DIR holds anything besides what this provider writes into a skill
# folder, SKILL.md and its marker, and what a file manager does.
_gstack_register_has_other_files() {
  local entry
  for entry in "$1"/* "$1"/.[!.]* "$1"/..?*; do
    [[ -e "$entry" || -L "$entry" ]] || continue
    case "${entry##*/}" in
      SKILL.md | .gstack-register-managed | .dotfiles-managed-gstack | .DS_Store)
        [[ -f "$entry" && ! -L "$entry" ]] || return 0
        ;;
      # An interrupted write. Elsewhere the user can have made such a file.
      SKILL.md.tmp.??????) _gstack_register_points_to_generated_skills "$1" || return 0 ;;
      *) return 0 ;;
    esac
  done
  return 1
}

# Remove one registration that this provider made. Anything else stays, also a
# folder of ours in which the user keeps files: _gstack_register_name_kept says
# so for the whole skills folder.
_gstack_register_remove_skill_link() {
  local dst="$1"
  if _gstack_register_link_is_managed "$dst"; then
    rm -f -- "$dst"
  elif _gstack_register_copy_is_managed "$dst" &&
    ! _gstack_register_has_other_files "$dst"; then
    rm -rf -- "$dst"
  fi
}

# Name what looks like gstack in SKILLS_DIR but stays, because nothing shows
# that this provider made it or because the user has files in it. After a sync
# (GSTACK_DIR given), the skills that the agent gets are left out: registering
# them has already warned about a folder that is in their way.
_gstack_register_name_kept() {
  local skills_dir="$1" gstack_dir="${2:-}" dst base kept='' link_dest opencode_root opencode_generated grok_dir
  local -A mentions=()
  [[ -d "$skills_dir" ]] || return 0
  opencode_root=$(_gstack_register_opencode_skills_dir)/gstack || return 1
  opencode_generated=$(_gstack_register_opencode_generated_skills_dir) || return 1
  grok_dir=$(_gstack_register_grok_skills_dir) || return 1
  while IFS= read -r dst; do
    dst=${dst%/SKILL.md}
    dst=${dst##*/}
    # The rest of a folder name with a line break in it can be empty.
    [[ -z "$dst" ]] || mentions["$dst"]=1
  done < <(grep -lE '/garrytan/gstack/|AUTO-GENERATED from SKILL[.]md[.]tmpl|^<!-- (gstack-register|dotfiles-managed)-source: ' \
    "$skills_dir"/*/SKILL.md 2>/dev/null)
  for dst in "$skills_dir"/*; do
    [[ -e "$dst" || -L "$dst" ]] || continue
    base=${dst##*/}
    # OpenCode's runtime root, which is also in the folder of another agent when
    # one links to the other, is ours or has its own warning.
    if [[ "$dst" -ef "$opencode_root" ]] &&
      { [[ -n "$gstack_dir" ]] || _gstack_register_opencode_root_is_managed "$opencode_root"; }; then
      continue
    fi
    if [[ -n "$gstack_dir" ]] && _gstack_register_codex_skill_name_exists "$gstack_dir" "$base"; then
      # Grok has an allowlist, and OpenCode does not get every skill.
      case "$skills_dir" in
        "$grok_dir") _gstack_register_grok_skill_allowed "$base" && continue ;;
        "${opencode_root%/*}") [[ -f "$opencode_generated/$base/SKILL.md" ]] && continue ;;
        *) continue ;;
      esac
    fi
    if [[ -L "$dst" ]]; then
      link_dest=$(readlink "$dst" 2>/dev/null || true)
    else
      link_dest=$(readlink "$dst/SKILL.md" 2>/dev/null || true)
    fi
    case "$base" in
      gstack | gstack-*) ;;
      *)
        [[ -n "${mentions[$base]+x}" ]] ||
          _gstack_register_points_to_gstack "$link_dest" ||
          _gstack_register_points_to_generated_skills "$link_dest" || continue
        ;;
    esac
    kept+=" $base"
  done
  [[ -z "$kept" ]] || _gstack_register_warn \
    "gstack-register: kept in $skills_dir, not made by gstack-register or with files of yours in it:$kept"
}
