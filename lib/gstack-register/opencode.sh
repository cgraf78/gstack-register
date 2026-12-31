# shellcheck shell=bash
# Dependency-free OpenCode skill transformation and registration.
#
# Upstream's native OpenCode artifacts require Bun and are not committed. This
# module mirrors the stable host contract with Bash/Awk: allowlisted frontmatter,
# absolute runtime paths, the root router, and the runtime assets beside it.

_gstack_register_opencode_name_is_codex() {
  case "$1" in
    codex | gstack-codex) return 0 ;;
  esac
  return 1
}

# OpenCode discovers skills from the description but does not consume the
# upstream trigger metadata. Fold the human-readable routing section into that
# description so generation preserves trigger-rich discovery without copying
# host-specific frontmatter. Keep an upstream `(gstack)` marker at the very end
# instead of stranding the provider tag between the summary and routing text.
_gstack_register_opencode_routing_description() {
  local skill_md="$1"
  awk '
    function append(current, value) {
      return current == "" ? value : current " " value
    }
    function trim(value) {
      sub(/^[[:space:]]+/, "", value)
      sub(/[[:space:]]+$/, "", value)
      return value
    }
    NR == 1 && $0 == "---" {
      in_frontmatter = 1
      next
    }
    in_frontmatter && $0 == "---" {
      in_frontmatter = 0
      in_description_block = 0
      next
    }
    in_frontmatter && $0 ~ /^description:[[:space:]]*/ {
      value = $0
      sub(/^description:[[:space:]]*/, "", value)
      in_description_block = value ~ /^[|>][-+]?$/
      if (!in_description_block) description = trim(value)
      next
    }
    in_frontmatter && in_description_block && ($0 == "" || $0 ~ /^[[:space:]]/) {
      value = trim($0)
      if (value != "") description = append(description, value)
      next
    }
    in_frontmatter {
      in_description_block = 0
      next
    }
    $0 == "## When to invoke this skill" {
      in_routing = 1
      next
    }
    in_routing && $0 ~ /^##[[:space:]]/ {
      in_routing = 0
    }
    in_routing {
      value = trim($0)
      if (value != "") routing = append(routing, value)
    }
    END {
      double_quote = sprintf("%c", 34)
      single_quote = sprintf("%c", 39)
      if (substr(description, 1, 1) == double_quote &&
        substr(description, length(description), 1) == double_quote) {
        description = substr(description, 2, length(description) - 2)
      } else if (substr(description, 1, 1) == single_quote &&
        substr(description, length(description), 1) == single_quote) {
        description = substr(description, 2, length(description) - 2)
      }
      has_suffix = description ~ /[[:space:]]*[(]gstack[)][[:space:]]*$/
      sub(/[[:space:]]*[(]gstack[)][[:space:]]*$/, "", description)
      output = description
      if (routing != "") output = append(output, routing)
      if (has_suffix) output = append(output, "(gstack)")
      print output
    }
  ' "$skill_md"
}

# RUNTIME_ROOT is the checkout, as for the other agents. Skills keep parts of
# their text in files of their own, which upstream adds and moves at will, so a
# folder that holds a fixed list of links would leave them with dead paths.
_gstack_register_write_opencode_skill_md() {
  local src="$1" dst="$2" name="$3" runtime_root="$4"
  local skills_root full_description tmp
  skills_root=$(_gstack_register_opencode_skills_dir) || return 1
  full_description=$(_gstack_register_opencode_routing_description "$src/SKILL.md") || return 1

  if { [ -e "$dst" ] || [ -L "$dst" ]; } &&
    ! _gstack_register_skill_dir_is_managed "$dst" && ! rmdir "$dst" 2>/dev/null; then
    _gstack_register_warn \
      "gstack-register: warning: skipping unmanaged generated OpenCode skill at $dst"
    return 1
  fi
  if [ -L "$dst" ]; then
    rm -f "$dst" || return 1
  fi
  _gstack_register_mark_managed_dir "$dst" || return 1
  _gstack_register_sibling_tmp_for "$dst/SKILL.md" || return 1
  tmp="$REPLY"

  awk -v new_name="$name" -v source="$src/SKILL.md" \
    -v runtime_root="$runtime_root" -v skills_root="$skills_root" \
    -v full_description="$full_description" \
    -v generator="$_GSTACK_REGISTER_OPENCODE_SKILL_VERSION" '
    function rewrite_runtime_paths(line) {
      gsub(/~\/[.]claude\/skills\/gstack/, runtime_root, line)
      gsub(/[$]HOME\/[.]claude\/skills\/gstack/, runtime_root, line)
      gsub(/[$][{]HOME[}]\/[.]claude\/skills\/gstack/, runtime_root, line)
      gsub(/~\/[.]claude\/skills\/review/, runtime_root "/review", line)
      gsub(/[$]HOME\/[.]claude\/skills\/review/, runtime_root "/review", line)
      gsub(/[$][{]HOME[}]\/[.]claude\/skills\/review/, runtime_root "/review", line)
      gsub(/~\/[.]claude\/skills/, skills_root, line)
      gsub(/[$]HOME\/[.]claude\/skills/, skills_root, line)
      gsub(/[$][{]HOME[}]\/[.]claude\/skills/, skills_root, line)
      return line
    }
    BEGIN {
      in_frontmatter = 0
    }
    NR == 1 && $0 == "---" {
      in_frontmatter = 1
      print
      next
    }
    in_frontmatter && $0 == "---" {
      print "name: " new_name
      print "description: |"
      print "  " rewrite_runtime_paths(full_description)
      print
      print "<!-- gstack-register-source: " source " -->"
      print "<!-- gstack-register-generator: " generator " -->"
      in_frontmatter = 0
      next
    }
    in_frontmatter {
      next
    }
    { print rewrite_runtime_paths($0) }
  ' "$src/SKILL.md" >"$tmp" || {
      _gstack_register_remove_temp "$tmp" || true
      return 1
    }

  if [ -f "$dst/SKILL.md" ] && _gstack_register_files_equal "$tmp" "$dst/SKILL.md"; then
    _gstack_register_remove_temp "$tmp" || true
  else
    mv "$tmp" "$dst/SKILL.md" || {
      _gstack_register_remove_temp "$tmp" || true
      return 1
    }
    _gstack_register_forget_temp "$tmp"
  fi
}

_gstack_register_prune_stale_opencode_generated() {
  local gstack_dir="$1" generated_dir="$2" dst base rc=0
  while IFS= read -r dst; do
    base=$(basename "$dst")
    [ "$base" = "gstack" ] && continue
    if [ "$base" != "gstack-codex" ] &&
      _gstack_register_codex_skill_name_exists "$gstack_dir" "$base"; then
      continue
    fi
    _gstack_register_skill_dir_is_managed "$dst" || continue
    _gstack_register_remove_skill_link "$dst" || rc=1
  done < <(_gstack_register_each_prefixed_skill_target "$generated_dir")
  return "$rc"
}

_gstack_register_write_opencode_skills() {
  local gstack_dir="$1" generated_dir i skill_dir source_base name
  local link_name skill_name rc=0
  generated_dir=$(_gstack_register_opencode_generated_skills_dir) || return 1
  _gstack_register_mark_managed_dir "$generated_dir" || return 1

  _gstack_register_write_opencode_skill_md "$gstack_dir" "$generated_dir/gstack" \
    "gstack" "$gstack_dir" || rc=1

  _gstack_register_load_source_skills "$gstack_dir" || return 1
  for i in "${!_GSTACK_REGISTER_SOURCE_SKILL_DIRS[@]}"; do
    skill_dir="${_GSTACK_REGISTER_SOURCE_SKILL_DIRS[$i]}"
    source_base=$(basename "$skill_dir")
    name="${_GSTACK_REGISTER_SOURCE_SKILL_NAMES[$i]}"
    if [ "$source_base" = "codex" ] ||
      _gstack_register_opencode_name_is_codex "$name"; then
      continue
    fi
    link_name=$(_gstack_register_codex_skill_name "$name")
    _gstack_register_is_umbrella_link "$link_name" && continue

    skill_name="$name"
    if [ "$name" = "gstack-$source_base" ] && [ "$source_base" != "gstack" ]; then
      skill_name="$source_base"
    fi
    _gstack_register_write_opencode_skill_md "$skill_dir" "$generated_dir/$link_name" \
      "$skill_name" "$gstack_dir" || rc=1
  done

  _gstack_register_prune_stale_opencode_generated "$gstack_dir" "$generated_dir" || rc=1
  return "$rc"
}

# Every source-side opencode runtime asset candidate, existing or not, as
# `source`-tab-`rel`-tab-`kind` lines. The target fingerprint's opencode
# entries are keyed by which candidates exist, so the source fingerprint
# records each candidate's existence from this same list: a runtime asset
# appearing or disappearing must invalidate the source proof, or a warm sync
# could skip the target recomputation that notices the new link. Kind is
# `file` for regular-file assets and `any` for directory-or-link assets,
# matching the existence predicates below.
_gstack_register_each_opencode_runtime_source_candidate() {
  local gstack_dir="$1" rel file
  for rel in \
    bin \
    browse/dist \
    browse/bin \
    design/dist \
    review/specialists \
    qa/templates \
    qa/references; do
    printf '%s\t%s\tany\n' "$gstack_dir/$rel" "$rel"
  done

  for file in checklist.md design-checklist.md greptile-triage.md TODOS-format.md; do
    printf '%s\t%s\tfile\n' "$gstack_dir/review/$file" "review/$file"
  done

  for rel in plan-devex-review/dx-hall-of-fame.md ETHOS.md; do
    printf '%s\t%s\tfile\n' "$gstack_dir/$rel" "$rel"
  done
}

_gstack_register_each_opencode_runtime_asset() {
  local gstack_dir="$1" generated_dir source rel kind
  generated_dir=$(_gstack_register_opencode_generated_skills_dir) || return 1

  while IFS=$'\t' read -r source rel kind; do
    [ -n "$source" ] || continue
    if [ "$kind" = file ]; then
      [ -f "$source" ] || continue
    else
      [ -e "$source" ] || [ -L "$source" ] || continue
    fi
    printf '%s\t%s\n' "$source" "$rel"
  done < <(_gstack_register_each_opencode_runtime_source_candidate "$gstack_dir")

  source="$generated_dir/gstack/SKILL.md"
  [ -f "$source" ] && printf '%s\t%s\n' "$source" "SKILL.md"
  source="$generated_dir/gstack-upgrade/SKILL.md"
  [ -f "$source" ] && printf '%s\t%s\n' "$source" "gstack-upgrade/SKILL.md"
}

_gstack_register_link_opencode_runtime_asset() {
  local root="$1" source="$2" rel="$3" dst parent
  dst="$root/$rel"
  # What the user has in the place of an asset or of its folder stays.
  [ ! -e "$dst" ] && [ ! -L "$dst" ] || return 0
  parent=${dst%/*}
  if [ -L "$parent" ] || { [ -e "$parent" ] && [ ! -d "$parent" ]; }; then
    return 0
  fi
  mkdir -p "$(dirname "$dst")" || return 1
  # -n: another sync may have made the link in the meantime.
  ln -sfn "$source" "$dst"
}

# Whether the entry REL of a runtime root is a link that this provider made. It
# ends like REL and leads to a generated OpenCode tree or to a checkout, also to
# those of an earlier configuration. One that leads nowhere has to be an asset
# by name.
_gstack_register_opencode_asset_is_managed() {
  local root="$1" rel="$2" link_dest base
  [ -L "$root/$rel" ] || return 1
  link_dest=$(readlink "$root/$rel" 2>/dev/null) || return 1
  base=${link_dest%"/$rel"}
  [ "$base" != "$link_dest" ] || return 1
  case "$rel:$base" in
    SKILL.md:*/gstack-register/opencode-skills/gstack | \
      gstack-upgrade/SKILL.md:*/gstack-register/opencode-skills) return 0 ;;
  esac
  _gstack_register_points_to_gstack "$link_dest" ||
    _gstack_register_points_to_generated_skills "$link_dest" && return 0
  if [ -e "$root/$rel" ]; then
    [ "$rel" != SKILL.md ] && [ -f "$base/SKILL.md" ] &&
      [ "$(_gstack_register_skill_name "$base")" = gstack ]
    return
  fi
  case "$rel" in
    SKILL.md | gstack-upgrade/SKILL.md) return 0 ;;
  esac
  _gstack_register_each_opencode_runtime_source_candidate "$base" | cut -f 2 | grep -qxF -- "$rel"
}

# Remove the assets from a runtime root of ours. They are all links, in the root
# or in a folder of it; anything else there is the user's, which stays and is
# named. _GSTACK_REGISTER_KEPT_ASSETS is the list.
_gstack_register_clear_opencode_runtime_assets() {
  local root="$1" name entry rc=0
  [ -n "$root" ] || return 1
  _GSTACK_REGISTER_KEPT_ASSETS=''
  for name in SKILL.md bin browse design gstack-upgrade review qa plan-devex-review ETHOS.md; do
    if [ -d "$root/$name" ] && [ ! -L "$root/$name" ]; then
      for entry in "$root/$name"/*; do
        entry="$name/${entry##*/}"
        ! _gstack_register_opencode_asset_is_managed "$root" "$entry" ||
          rm -f -- "$root/$entry" || rc=1
      done
      rmdir -- "$root/$name" 2>/dev/null || true
    elif _gstack_register_opencode_asset_is_managed "$root" "$name"; then
      rm -f -- "$root/$name" || rc=1
    fi
  done
  for entry in "$root"/* "$root"/.[!.]* "$root"/..?*; do
    [ -e "$entry" ] || [ -L "$entry" ] || continue
    case "${entry##*/}" in
      .gstack-register-managed | .dotfiles-managed-gstack | .DS_Store) ;;
      *) _GSTACK_REGISTER_KEPT_ASSETS="$_GSTACK_REGISTER_KEPT_ASSETS ${entry##*/}" ;;
    esac
  done
  [ -z "$_GSTACK_REGISTER_KEPT_ASSETS" ] || _gstack_register_warn \
    "gstack-register: kept in $root, not made by gstack-register:$_GSTACK_REGISTER_KEPT_ASSETS"
  return "$rc"
}

_gstack_register_prune_stale_opencode() {
  local gstack_dir="$1" skills_dir="$2" generated_dir dst base rc=0
  generated_dir=$(_gstack_register_opencode_generated_skills_dir) || return 1
  while IFS= read -r dst; do
    base=$(basename "$dst")
    [ -f "$generated_dir/$base/SKILL.md" ] && continue
    # One that could not be generated this time keeps what it has.
    [ "$base" != gstack-codex ] &&
      _gstack_register_codex_skill_name_exists "$gstack_dir" "$base" && continue
    _gstack_register_remove_skill_link "$dst" || rc=1
  done < <(_gstack_register_each_prefixed_skill_target "$skills_dir")
  return "$rc"
}

_gstack_register_link_opencode_skills() {
  local skills_dir="$1" generated_dir skill_dir link_name dst rc=0
  generated_dir=$(_gstack_register_opencode_generated_skills_dir)
  for skill_dir in "$generated_dir"/gstack-*/; do
    [ -f "$skill_dir/SKILL.md" ] || continue
    link_name=$(basename "$skill_dir")
    dst="$skills_dir/$link_name"
    if [ -L "$dst" ] && [ "$(readlink "$dst")" = "${skill_dir%/}" ]; then
      continue
    fi
    if { [ -e "$dst" ] || [ -L "$dst" ]; } &&
      ! _gstack_register_skill_dir_is_managed "$dst"; then
      _gstack_register_warn \
        "gstack-register: warning: skipping unmanaged OpenCode skill at $dst"
      continue
    fi
    _gstack_register_remove_skill_link "$dst" || {
      rc=1
      continue
    }
    if { [ -e "$dst" ] || [ -L "$dst" ]; } && ! _gstack_register_link_is_managed "$dst"; then
      _gstack_register_warn \
        "gstack-register: warning: skipping OpenCode skill at $dst: it has files of yours in it"
      continue
    fi
    ln -sfn "${skill_dir%/}" "$dst" || rc=1
  done
  return "$rc"
}

_gstack_register_opencode() {
  local gstack_dir="$1" skills_dir root source rel rc=0 manage_root=1
  skills_dir=$(_gstack_register_opencode_skills_dir) || return 1
  root="$skills_dir/gstack"

  if { [ -e "$root" ] || [ -L "$root" ]; } &&
    ! _gstack_register_opencode_root_is_managed "$root" && ! rmdir "$root" 2>/dev/null; then
    _gstack_register_warn \
      "gstack-register: warning: preserving unmanaged OpenCode root at $root"
    manage_root=0
  fi

  _gstack_register_write_opencode_skills "$gstack_dir" || rc=1
  mkdir -p "$skills_dir" || return 1
  if [[ "$manage_root" -eq 1 ]]; then
    _gstack_register_mark_managed_dir "$root" || return 1
    _gstack_register_clear_opencode_runtime_assets "$root" || rc=1
    while IFS=$'\t' read -r source rel; do
      [ -n "$source" ] || continue
      _gstack_register_link_opencode_runtime_asset "$root" "$source" "$rel" || rc=1
    done < <(_gstack_register_each_opencode_runtime_asset "$gstack_dir")
  fi

  _gstack_register_prune_stale_opencode "$gstack_dir" "$skills_dir" || rc=1
  _gstack_register_link_opencode_skills "$skills_dir" || rc=1
  _gstack_register_name_kept "$skills_dir" "$gstack_dir" || rc=1
  return "$rc"
}

_gstack_register_unregister_opencode_generated() {
  local generated_dir
  generated_dir=$(_gstack_register_opencode_generated_skills_dir) || return 1
  _gstack_register_unregister_generated_tree "$generated_dir"
}

_gstack_register_unregister_opencode() {
  local skills_dir root dst rc=0
  skills_dir=$(_gstack_register_opencode_skills_dir) || return 1
  root="$skills_dir/gstack"

  while IFS= read -r dst; do
    _gstack_register_remove_skill_link "$dst" || rc=1
  done < <(_gstack_register_each_prefixed_skill_target "$skills_dir")

  if _gstack_register_opencode_root_is_managed "$root"; then
    _gstack_register_clear_opencode_runtime_assets "$root" || rc=1
    # The marker goes last, so that the next run finishes an interrupted one. It
    # stays with files of the user, so that a later sync finds its root again.
    if [ "$rc" -eq 0 ] && [ -z "$_GSTACK_REGISTER_KEPT_ASSETS" ]; then
      rm -rf -- "$root" || rc=1
    fi
  fi
  _gstack_register_name_kept "$skills_dir" || rc=1
  _gstack_register_unregister_opencode_generated || rc=1
  return "$rc"
}
