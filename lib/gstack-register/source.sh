# shellcheck shell=bash
# Source skill inventory for the upstream gstack checkout.
#
# Registration work needs a stable view of source skills across generated
# files, target links, and cache fingerprints. Cache the scan per checkout so a
# single sync does not repeatedly walk the same source tree. The optional Grok
# allowlist is loaded with that inventory so Grok registration, prune, and
# cache fingerprints share one parse.

_gstack_register_skill_name() {
  local skill_dir="$1" line rest base
  # Builtins only: this runs once per skill per inventory load, and the old
  # sed/head/tr/basename pipeline forked four processes per call. The loop
  # matches it exactly: the first line starting with `name:`, leading
  # whitespace stripped, then all remaining whitespace deleted; anything
  # else (including an empty value) falls back to the directory name.
  if [ -f "$skill_dir/SKILL.md" ] && [ -r "$skill_dir/SKILL.md" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in
        'name:'*)
          rest=${line#name:}
          rest=${rest#"${rest%%[![:space:]]*}"}
          rest=${rest//[[:space:]]/}
          if [ -n "$rest" ]; then
            printf '%s\n' "$rest"
            return 0
          fi
          break
          ;;
      esac
    done <"$skill_dir/SKILL.md" 2>/dev/null
  fi
  base=${skill_dir%/}
  printf '%s\n' "${base##*/}"
}

# Strip comments and surrounding whitespace from one policy-file line. Exclude
# and Grok-allow parsing share this so a host-edited typo is interpreted the
# same way in both files.
_gstack_register_policy_line() {
  local line="$1"
  line="${line%%#*}"
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  printf '%s\n' "$line"
}

# Say that what to leave out is unknown. A missing list leaves nothing out, and one
# that cannot be read must not look like that.
_gstack_register_exclusions_unreadable() {
  _gstack_register_warn \
    "gstack-register: cannot read $1, which says what to leave out; all registrations stay as they are"
  return 1
}

# Read every list of skills to leave out: the policy file and then, in the order of
# their names, the files in the folder beside it. A sync does this once and uses only
# what it got here, so a list that changes meanwhile cannot make half of it follow
# another policy. The checksum tells the next sync about it.
#
# Only plain names count, as for the parts of a crontab, so that hidden files and
# what an editor leaves behind leave nothing out.
#
# Fails when a list is there and cannot be read.
_gstack_register_read_exclusions() {
  local file folder entry name text LC_ALL=C
  _GSTACK_REGISTER_SKILL_EXCLUDE_LOADED=''
  _GSTACK_REGISTER_EXCLUDE_LISTS=()
  _GSTACK_REGISTER_EXCLUDE_TEXTS=()
  _GSTACK_REGISTER_EXCLUDE_IGNORED=()
  _GSTACK_REGISTER_EXCLUDE_POLICY=''
  file=$(_gstack_register_skill_exclude_file) || return 1
  _GSTACK_REGISTER_EXCLUDE_LISTS=("$file")

  # In a folder that cannot be reached, everything looks as if it were missing.
  folder=${file%/*}
  while [[ "$folder" == /?* && ! -d "$folder" ]]; do
    [[ ! -L "$folder" ]] || {
      _gstack_register_exclusions_unreadable "$folder"
      return 1
    }
    folder=${folder%/*}
  done
  [[ -x "${folder:-/}" ]] || {
    _gstack_register_exclusions_unreadable "$folder"
    return 1
  }

  # A caller that names the policy file names the whole policy.
  if [[ -z "${GSTACK_REGISTER_SKILL_EXCLUDE_FILE:-}" ]] && [[ -e "$file.d" || -L "$file.d" ]]; then
    [[ -d "$file.d" && -r "$file.d" && -x "$file.d" ]] || {
      _gstack_register_exclusions_unreadable "$file.d"
      return 1
    }
    for entry in "$file.d"/*; do
      # A link that leads nowhere is a list that cannot be read.
      [[ -f "$entry" || (-L "$entry" && ! -e "$entry") ]] || continue
      name=${entry##*/}
      case "$name" in
        *[!A-Za-z0-9_-]*)
          case "$name" in
            *'~' | '#'*'#' | *.bak | *.orig | *.rej | *.tmp) ;;
            *) _GSTACK_REGISTER_EXCLUDE_IGNORED+=("$entry") ;;
          esac
          ;;
        *) _GSTACK_REGISTER_EXCLUDE_LISTS+=("$entry") ;;
      esac
    done
  fi

  for entry in "${_GSTACK_REGISTER_EXCLUDE_LISTS[@]}"; do
    text=''
    # Only the policy file can be missing here. The others were there just now.
    if [[ "$entry" != "$file" || -e "$entry" || -L "$entry" ]]; then
      # Around the whole assignment, because Bash itself warns about a NUL byte.
      { text=$(cat "$entry"); } 2>/dev/null || {
        _gstack_register_exclusions_unreadable "$entry"
        return 1
      }
    fi
    _GSTACK_REGISTER_EXCLUDE_TEXTS+=("$text")
  done
  _GSTACK_REGISTER_EXCLUDE_POLICY=$(
    {
      for entry in "${!_GSTACK_REGISTER_EXCLUDE_LISTS[@]}"; do
        printf 'list\t%s\n%s\n' "${_GSTACK_REGISTER_EXCLUDE_LISTS[$entry]}" \
          "${_GSTACK_REGISTER_EXCLUDE_TEXTS[$entry]}"
      done
      printf 'ignored\t%s\n' ${_GSTACK_REGISTER_EXCLUDE_IGNORED[@]+"${_GSTACK_REGISTER_EXCLUDE_IGNORED[@]}"}
    } | _gstack_register_hash_stream
  )
}

_gstack_register_load_skill_exclusions() {
  local file number line name rest
  file=$(_gstack_register_skill_exclude_file)
  if [ "$_GSTACK_REGISTER_SKILL_EXCLUDE_LOADED" = "$file" ]; then
    return 0
  fi
  [ "${_GSTACK_REGISTER_EXCLUDE_LISTS[0]:-}" = "$file" ] &&
    [ -n "$_GSTACK_REGISTER_EXCLUDE_POLICY" ] ||
    _gstack_register_read_exclusions || return 1

  _GSTACK_REGISTER_SKILL_EXCLUDE_LOADED="$file"
  _GSTACK_REGISTER_SKILL_EXCLUDE=()
  # Tolerate a hand-edited file: strip comments and surrounding whitespace.
  # Entries are stored under the normalized gstack-* link name so either
  # spelling works in the file. Without a here-string, for which Bash can need a
  # temporary file: on a full disk a list would look empty.
  for number in "${!_GSTACK_REGISTER_EXCLUDE_TEXTS[@]}"; do
    rest="${_GSTACK_REGISTER_EXCLUDE_TEXTS[$number]}"$'\n'
    while [ -n "$rest" ]; do
      line=$(_gstack_register_policy_line "${rest%%$'\n'*}")
      rest="${rest#*$'\n'}"
      [ -n "$line" ] || continue
      name=$(_gstack_register_codex_skill_name "$line")
      _GSTACK_REGISTER_SKILL_EXCLUDE["$name"]="${_GSTACK_REGISTER_SKILL_EXCLUDE["$name"]:- }$number "
    done
  done
}

_gstack_register_load_grok_allowlist() {
  local file line
  file=$(_gstack_register_skill_grok_allow_file)
  if [ "$_GSTACK_REGISTER_GROK_ALLOW_LOADED" = "$file" ]; then
    return 0
  fi

  _GSTACK_REGISTER_GROK_ALLOW_LOADED="$file"
  _GSTACK_REGISTER_GROK_ALLOW=()
  _GSTACK_REGISTER_GROK_ALLOW_ACTIVE=''
  [ -f "$file" ] || return 0

  # Same line syntax as skills-exclude. An empty or comment-only file leaves
  # ACTIVE unset so Grok keeps the full non-excluded set; any name activates
  # the allowlist and unmatched names must not fail-open to every skill.
  while IFS= read -r line || [ -n "$line" ]; do
    line=$(_gstack_register_policy_line "$line")
    [ -n "$line" ] || continue
    _GSTACK_REGISTER_GROK_ALLOW["$(_gstack_register_codex_skill_name "$line")"]=1
    _GSTACK_REGISTER_GROK_ALLOW_ACTIVE=1
  done <"$file"
}

_gstack_register_grok_skill_allowed() {
  local link_name="$1"
  _gstack_register_load_grok_allowlist
  [ "$_GSTACK_REGISTER_GROK_ALLOW_ACTIVE" = 1 ] || return 0
  [ -n "${_GSTACK_REGISTER_GROK_ALLOW[$link_name]+x}" ]
}

# Single owner of "which upstream directories are not registrable skills".
# The source scan and the cache watch-entry scan both consult this, so the two
# cannot drift apart and leave an excluded skill watched but unregistered.
#
# Matching is on the directory basename rather than the SKILL.md name field:
# the watch-entry pass runs on every warm sync and must not pay a file
# read per directory. Upstream keeps the two in sync, and a mismatch fails open
# (the skill stays registered) rather than silently dropping something.
_gstack_register_skill_dir_is_skipped() {
  local base="$1"
  case "$base" in
    node_modules | browser-skills | openclaw | test) return 0 ;;
  esac
  _gstack_register_load_skill_exclusions
  [ -n "${_GSTACK_REGISTER_SKILL_EXCLUDE["$(_gstack_register_codex_skill_name "$base")"]+x}" ]
}

# Exclusions are keyed by the normalized gstack-* link name, but upstream
# directories are normally unprefixed. Accept either spelling so the check
# stays correct if upstream ever ships an already-prefixed directory.
_gstack_register_source_skill_dir_exists() {
  local gstack_dir="$1" link_name="$2"
  [ -f "$gstack_dir/$link_name/SKILL.md" ] && return 0
  [ -f "$gstack_dir/${link_name#gstack-}/SKILL.md" ]
}

_gstack_register_each_source_skill() {
  local gstack_dir="$1" skill_dir base
  for skill_dir in "$gstack_dir"/*/; do
    [ -f "$skill_dir/SKILL.md" ] || continue
    base=${skill_dir%/}
    base=${base##*/}
    _gstack_register_skill_dir_is_skipped "$base" && continue
    printf '%s\n' "${skill_dir%/}"
  done
}

_gstack_register_load_source_skills() {
  local gstack_dir="$1" skill_dir name
  if [ "$_GSTACK_REGISTER_SOURCE_CACHE_DIR" = "$gstack_dir" ]; then
    return 0
  fi

  _GSTACK_REGISTER_SOURCE_CACHE_DIR="$gstack_dir"
  _GSTACK_REGISTER_SOURCE_SKILL_DIRS=()
  _GSTACK_REGISTER_SOURCE_SKILL_NAMES=()
  _GSTACK_REGISTER_SOURCE_NAME_EXISTS=()
  _GSTACK_REGISTER_SOURCE_CODEX_NAME_EXISTS=()
  # Load exclusions and the Grok allowlist here, in the parent shell. The scan
  # below reads from a process substitution, so anything
  # _gstack_register_each_source_skill populates lives only in that subshell and
  # would be invisible to the warning check.
  _gstack_register_load_skill_exclusions || {
    _gstack_register_reset_source_cache
    return 1
  }
  _gstack_register_load_grok_allowlist

  while IFS= read -r skill_dir; do
    [ -n "$skill_dir" ] || continue
    name=$(_gstack_register_skill_name "$skill_dir")
    _GSTACK_REGISTER_SOURCE_SKILL_DIRS+=("$skill_dir")
    _GSTACK_REGISTER_SOURCE_SKILL_NAMES+=("$name")
    _GSTACK_REGISTER_SOURCE_NAME_EXISTS["$name"]=1
    _GSTACK_REGISTER_SOURCE_CODEX_NAME_EXISTS["$(_gstack_register_codex_skill_name "$name")"]=1
  done < <(_gstack_register_each_source_skill "$gstack_dir")

  _gstack_register_warn_unmatched_skill_exclusions "$gstack_dir"
  _gstack_register_warn_unmatched_grok_allowlist "$gstack_dir"
}

# An exclusion that matches no upstream directory is almost always a typo, and
# it fails open, so the skill stays registered and the user sees no effect.
# Warn once per scan and list rather than letting a list rot silently. A file in the
# folder that does not count because of its name has the same effect.
_gstack_register_warn_unmatched_skill_exclusions() {
  local gstack_dir="$1" number file name joined unmatched missing=()
  for name in "${!_GSTACK_REGISTER_SKILL_EXCLUDE[@]}"; do
    _gstack_register_source_skill_dir_exists "$gstack_dir" "$name" || missing+=("$name")
  done
  for number in "${!_GSTACK_REGISTER_EXCLUDE_LISTS[@]}"; do
    unmatched=()
    for name in ${missing[@]+"${missing[@]}"}; do
      case "${_GSTACK_REGISTER_SKILL_EXCLUDE["$name"]}" in
        *" $number "*) unmatched+=("$name") ;;
      esac
    done
    [ "${#unmatched[@]}" -gt 0 ] || continue

    # Sort for a stable message; associative-array key order is unspecified.
    joined=$(printf '%s\n' "${unmatched[@]}" | LC_ALL=C sort | tr '\n' ' ')
    _gstack_register_warn \
      "gstack: exclusion matched no upstream skill: ${joined% } (${_GSTACK_REGISTER_EXCLUDE_LISTS[$number]})"
  done
  for file in ${_GSTACK_REGISTER_EXCLUDE_IGNORED[@]+"${_GSTACK_REGISTER_EXCLUDE_IGNORED[@]}"}; do
    _gstack_register_warn \
      "gstack: not read as a list of exclusions, because its name has other characters than letters, digits, - and _: $file"
  done
}

# An allowlist typo fails closed for Grok (no extra skills) rather than
# registering everything. Warn once per scan so the list cannot rot silently.
_gstack_register_warn_unmatched_grok_allowlist() {
  local gstack_dir="$1" name joined unmatched=()
  [ "$_GSTACK_REGISTER_GROK_ALLOW_ACTIVE" = 1 ] || return 0
  for name in "${!_GSTACK_REGISTER_GROK_ALLOW[@]}"; do
    _gstack_register_source_skill_dir_exists "$gstack_dir" "$name" && continue
    unmatched+=("$name")
  done
  [ "${#unmatched[@]}" -gt 0 ] || return 0

  joined=$(printf '%s\n' "${unmatched[@]}" | LC_ALL=C sort | tr '\n' ' ')
  _gstack_register_warn \
    "gstack: grok allowlist matched no upstream skill: ${joined% } ($(_gstack_register_skill_grok_allow_file))"
}

_gstack_register_reset_source_cache() {
  _GSTACK_REGISTER_SOURCE_CACHE_DIR=''
  _GSTACK_REGISTER_SOURCE_SKILL_DIRS=()
  _GSTACK_REGISTER_SOURCE_SKILL_NAMES=()
  _GSTACK_REGISTER_SOURCE_NAME_EXISTS=()
  _GSTACK_REGISTER_SOURCE_CODEX_NAME_EXISTS=()
  _GSTACK_REGISTER_EXCLUDE_POLICY=''
  _GSTACK_REGISTER_SKILL_EXCLUDE_LOADED=''
  _GSTACK_REGISTER_SKILL_EXCLUDE=()
  _GSTACK_REGISTER_GROK_ALLOW_LOADED=''
  _GSTACK_REGISTER_GROK_ALLOW=()
  _GSTACK_REGISTER_GROK_ALLOW_ACTIVE=''
}

_gstack_register_is_prefixed_skill_name() {
  case "$1" in
    gstack-*) return 0 ;;
    *) return 1 ;;
  esac
}

_gstack_register_codex_skill_name() {
  if _gstack_register_is_prefixed_skill_name "$1"; then
    printf '%s\n' "$1"
  else
    printf 'gstack-%s\n' "$1"
  fi
}

_gstack_register_each_prefixed_skill_target() {
  local skills_dir="$1" dst
  [ -d "$skills_dir" ] || return 0

  # The gstack-* namespace is how the provider distinguishes generated skills
  # from unrelated user-installed skills. Keep the filesystem discovery contract
  # beside the name-normalization policy so cleanup and cache code cannot drift.
  for dst in "$skills_dir"/gstack-*; do
    [ -e "$dst" ] || [ -L "$dst" ] || continue
    printf '%s\n' "$dst"
  done
}

# The upstream root "gstack" skill maps to the link name "gstack-gstack".
# gstack-register treats it as the umbrella rather than a child skill, so it is never
# linked, generated, fingerprinted, or watched as a registration target. This
# is the single owner of that rule; every registration loop consults it instead
# of retyping the literal.
_gstack_register_is_umbrella_link() {
  [ "$1" = "gstack-gstack" ]
}

_gstack_register_codex_skill_name_exists() {
  local gstack_dir="$1" expected="$2"
  _gstack_register_load_source_skills "$gstack_dir"
  [ -n "${_GSTACK_REGISTER_SOURCE_CODEX_NAME_EXISTS[$expected]+x}" ]
}
