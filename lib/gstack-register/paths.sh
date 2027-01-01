# shellcheck shell=bash
# Provider paths, environment overrides, and small shared primitives.

_gstack_register_home_path() {
  local suffix="$1" home=${HOME:-}
  if [[ -z "$home" || "$home" != /* ]]; then
    printf 'gstack-register: HOME must be an absolute path\n' >&2
    return 1
  fi
  printf '%s/%s\n' "${home%/}" "$suffix"
}

_gstack_register_xdg_root() {
  local configured="$1" fallback="$2"
  case "$configured" in
    /*) printf '%s\n' "${configured%/}" ;;
    *) _gstack_register_home_path "$fallback" ;;
  esac
}

_gstack_register_config_home() {
  _gstack_register_xdg_root "${XDG_CONFIG_HOME:-}" .config
}

_gstack_register_data_home() {
  _gstack_register_xdg_root "${XDG_DATA_HOME:-}" .local/share
}

_gstack_register_state_home() {
  _gstack_register_xdg_root "${XDG_STATE_HOME:-}" .local/state
}

_gstack_register_cache_home() {
  _gstack_register_xdg_root "${XDG_CACHE_HOME:-}" .cache
}

_gstack_register_override_path() {
  local variable="$1" value="$2"
  case "$value" in
    /*) printf '%s\n' "${value%/}" ;;
    *)
      printf 'gstack-register: %s must be an absolute path\n' "$variable" >&2
      return 1
      ;;
  esac
}

gstack_register_source_dir() {
  local data_home
  if [[ -n "${GSTACK_REGISTER_SOURCE_DIR:-}" ]]; then
    _gstack_register_override_path GSTACK_REGISTER_SOURCE_DIR \
      "$GSTACK_REGISTER_SOURCE_DIR"
    return
  fi
  data_home=$(_gstack_register_data_home) || return 1
  printf '%s/garrytan/gstack\n' "$data_home"
}

gstack_register_migration_stamp() {
  local state_home
  state_home=$(_gstack_register_state_home) || return 1
  printf '%s/gstack-register/legacy-dotfiles-v1\n' "$state_home"
}

# ~/.gstack belongs to upstream gstack. This provider touches it only to repair
# the historical install where dotfiles made it a checkout symlink.
_gstack_register_upstream_state_dir() {
  _gstack_register_home_path .gstack
}

_gstack_register_generated_skills_dir() {
  local data_home
  data_home=$(_gstack_register_data_home) || return 1
  printf '%s/gstack-register/skills\n' "$data_home"
}

_gstack_register_opencode_generated_skills_dir() {
  local data_home
  data_home=$(_gstack_register_data_home) || return 1
  printf '%s/gstack-register/opencode-skills\n' "$data_home"
}

_gstack_register_legacy_generated_skills_dir() {
  local state_dir
  state_dir=$(_gstack_register_upstream_state_dir) || return 1
  printf '%s/dotfiles-skills\n' "$state_dir"
}

_gstack_register_legacy_opencode_generated_skills_dir() {
  local state_dir
  state_dir=$(_gstack_register_upstream_state_dir) || return 1
  printf '%s/dotfiles-opencode-skills\n' "$state_dir"
}

_gstack_register_claude_skills_dir() {
  _gstack_register_home_path .claude/skills
}

_gstack_register_skill_exclude_file() {
  local config_home
  if [[ -n "${GSTACK_REGISTER_SKILL_EXCLUDE_FILE:-}" ]]; then
    _gstack_register_override_path GSTACK_REGISTER_SKILL_EXCLUDE_FILE \
      "$GSTACK_REGISTER_SKILL_EXCLUDE_FILE"
    return
  fi
  config_home=$(_gstack_register_config_home) || return 1
  printf '%s/gstack-register/skills-exclude\n' "$config_home"
}

_gstack_register_skill_grok_allow_file() {
  local config_home
  if [[ -n "${GSTACK_REGISTER_SKILL_GROK_ALLOW_FILE:-}" ]]; then
    _gstack_register_override_path GSTACK_REGISTER_SKILL_GROK_ALLOW_FILE \
      "$GSTACK_REGISTER_SKILL_GROK_ALLOW_FILE"
    return
  fi
  config_home=$(_gstack_register_config_home) || return 1
  printf '%s/gstack-register/skills-grok-allow\n' "$config_home"
}

_gstack_register_codex_skills_dir() {
  _gstack_register_home_path .codex/skills
}

_gstack_register_grok_skills_dir() {
  _gstack_register_home_path .grok/skills
}

# Pi's default directory. One moved by PI_CODING_AGENT_DIR belongs to a single run
# of Pi.
_gstack_register_pi_skills_dir() {
  _gstack_register_home_path .pi/agent/skills
}

_gstack_register_opencode_skills_dir() {
  local config_home
  config_home=$(_gstack_register_config_home) || return 1
  printf '%s/opencode/skills\n' "$config_home"
}

_gstack_register_muse_skills_dir() {
  local config_home
  config_home=$(_gstack_register_config_home) || return 1
  printf '%s/muse/skills\n' "$config_home"
}

_gstack_register_warn() {
  printf '%s\n' "$*" >&2
}

_gstack_register_log() {
  printf '%s\n' "$*"
}

_GSTACK_REGISTER_SOURCE_CACHE_DIR=''
_GSTACK_REGISTER_SOURCE_SKILL_DIRS=()
_GSTACK_REGISTER_SOURCE_SKILL_NAMES=()
declare -A _GSTACK_REGISTER_SOURCE_NAME_EXISTS=()
declare -A _GSTACK_REGISTER_SOURCE_CODEX_NAME_EXISTS=()
# The lists of skills to leave out as they were when this run read them, and a
# checksum over all of that. The policy file is always the first.
_GSTACK_REGISTER_EXCLUDE_LISTS=()
_GSTACK_REGISTER_EXCLUDE_TEXTS=()
_GSTACK_REGISTER_EXCLUDE_IGNORED=()
_GSTACK_REGISTER_EXCLUDE_POLICY=''
# For each skill to leave out the numbers of the lists that name it, as ` 0 2 `.
declare -A _GSTACK_REGISTER_SKILL_EXCLUDE=()
_GSTACK_REGISTER_SKILL_EXCLUDE_LOADED=''
declare -A _GSTACK_REGISTER_GROK_ALLOW=()
_GSTACK_REGISTER_GROK_ALLOW_LOADED=''
_GSTACK_REGISTER_GROK_ALLOW_ACTIVE=''
_GSTACK_REGISTER_GENERATED_SKILL_VERSION='gstack-register-skill-v1'
_GSTACK_REGISTER_GROK_SKILL_VERSION='gstack-register-grok-skill-v2'
_GSTACK_REGISTER_OPENCODE_SKILL_VERSION='gstack-register-opencode-skill-v1'
_GSTACK_REGISTER_SKILLS_INDEX_VERSION='gstack-register-skills-index-v2'
# v2: Grok allowlist is a source input and Grok dests are rewritten copies.
# A v1 watch inventory can still look current after that contract change.
# v3: the caller chooses the Claude target. A v2 cache recorded Claude as absent
# without a `claude` command although its skills were registered, so it would
# look current to a caller that wants them removed.
# v4: Gemini is no longer a target. An older cache would look current and keep
# the sync from removing what was registered for it.
# v5: Pi is a target, and the index has a row for it.
# v6: OpenCode's skills name files in the checkout. The sources are the same, so
# an older cache would keep the old paths.
# v7: more lists say what to leave out. An older version does not know them, and a
# cache that it believes would hide that.
_GSTACK_REGISTER_REGISTRATION_CACHE_VERSION='gstack-register-registration-v7'
# Every agent the provider can register. The watch fast path requires each of
# these to be inventoried in the cache, so a cache written before an agent
# gained support can never read as current once that agent appears.
_GSTACK_REGISTER_KNOWN_AGENTS=(claude codex muse opencode grok pi)
_GSTACK_REGISTER_TARGET_FRESHNESS_CACHE_FILE=''

_gstack_register_cksum_file() {
  local file="$1"
  if [[ -f "$file" ]]; then
    cksum <"$file" 2>/dev/null || printf 'unreadable 0\n'
  else
    printf 'missing 0\n'
  fi
}

_gstack_register_hash_stream() {
  cksum | awk '{ print $1 ":" $2 }'
}

_gstack_register_registration_cache_file() {
  local cache_home
  cache_home=$(_gstack_register_cache_home) || return 1
  printf '%s/gstack-register/registration-v1\n' "$cache_home"
}

_gstack_register_legacy_registration_cache_file() {
  local state_dir
  state_dir=$(_gstack_register_upstream_state_dir) || return 1
  printf '%s/.dotfiles-registration-cache-v1\n' "$state_dir"
}

_gstack_register_legacy_migration_stamp() {
  local state_dir
  state_dir=$(_gstack_register_upstream_state_dir) || return 1
  printf '%s/.dot-agent-agnostic-install-v1\n' "$state_dir"
}

# Whether to maintain the Claude-compatible target. Other programs can read
# that directory, and Claude Code can run without a `claude` command, so only
# the caller can say that nobody needs it; without a choice it is maintained.
# `keep` is for a caller that cannot tell: maintain what is there, add nothing.
_gstack_register_wants_claude() {
  local skills_dir dst
  case "${GSTACK_REGISTER_CLAUDE:-yes}" in
    yes) return 0 ;;
    keep) ;;
    *) return 1 ;;
  esac
  skills_dir=$(_gstack_register_claude_skills_dir) || return 1
  # Every managed entry counts, not only current names: a retired one is
  # replaced only while the target is maintained. A folder that stayed because of
  # files of the user in it says nothing.
  for dst in "$skills_dir"/*; do
    [[ -e "$dst" || -L "$dst" ]] || continue
    _gstack_register_link_is_managed "$dst" && return 0
    _gstack_register_copy_is_managed "$dst" && ! _gstack_register_has_other_files "$dst" && return 0
  done
  return 1
}

# Refuse a value that would otherwise read as "no" and remove registrations.
_gstack_register_validate_claude_choice() {
  case "${GSTACK_REGISTER_CLAUDE:-yes}" in
    yes | no | keep) return 0 ;;
  esac
  _gstack_register_warn \
    "gstack-register: GSTACK_REGISTER_CLAUDE must be yes, no, or keep"
  return 1
}

# "yes" when the `muse` of this run works in another home than ours.
_GSTACK_REGISTER_MUSE_ELSEWHERE=no

# Set REPLY to the home directory that the system has for this account, whatever
# HOME says. Fail when there is none to compare with.
_gstack_register_account_home() {
  # A Bash that starts without HOME asks the system. This one does not on macOS,
  # where it goes on with the HOME that it started with.
  REPLY=$(
    unset HOME BASH_ENV
    "$BASH" -c 'printf %s ~'
  ) || return 1
  # `/` stands for none, and Android can give an app `/data`.
  [[ "$REPLY" == /* && "$REPLY" != / && "$REPLY" != /data && -d "$REPLY" ]]
}

# Find out whether `muse` works in HOME. Unlike the other agents, whose folders we
# write ourselves, Muse installs its skills, and it takes the home directory from
# the account. With another HOME, as in an experiment, it would change the skills
# that the account's owner works with.
#
# A stand-in that does follow HOME says so with GSTACK_REGISTER_MUSE_FOLLOWS_HOME.
_gstack_register_check_muse_home() {
  _GSTACK_REGISTER_MUSE_ELSEWHERE=no
  [[ "${GSTACK_REGISTER_MUSE_FOLLOWS_HOME:-}" != 1 ]] || return 0
  command -v muse >/dev/null 2>&1 || return 0
  _gstack_register_account_home || return 0
  [[ ! "$REPLY" -ef "$HOME" ]] || return 0
  _GSTACK_REGISTER_MUSE_ELSEWHERE=yes
  _gstack_register_warn \
    "gstack-register: warning: leaving Muse alone: it would use $REPLY, not HOME ($HOME)"
}

_gstack_register_has_agent() {
  case "$1" in
    claude) _gstack_register_wants_claude ;;
    codex) command -v codex >/dev/null 2>&1 ;;
    muse)
      [[ "$_GSTACK_REGISTER_MUSE_ELSEWHERE" == no ]] &&
        command -v muse >/dev/null 2>&1
      ;;
    opencode)
      command -v "${GSTACK_REGISTER_OPENCODE_COMMAND:-opencode}" >/dev/null 2>&1
      ;;
    # Grok's CLI is `grok`. A generic `agent` executable is too common to
    # treat as this runtime.
    grok) command -v grok >/dev/null 2>&1 ;;
    pi) command -v pi >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
}

# A set-but-unusable GSTACK_REGISTER_OPENCODE_COMMAND must never read as
# "opencode absent": sync would then skip the agent, or remove its working
# registrations if the caller calls it gone. Validate up front and fail closed.
_gstack_register_check_opencode_override() {
  local override="${GSTACK_REGISTER_OPENCODE_COMMAND:-}"
  local resolved=""
  [[ -z "$override" ]] && return 0
  # The caller says that this command was uninstalled.
  ! _gstack_register_called_gone opencode || return 0
  case "$override" in
    */*)
      # `-f` as well as `-x`: directories are `-x` but `command -v` rejects
      # them, so without it a directory override would pass here yet still
      # read absent and uninstall.
      if [[ -f "$override" && -x "$override" ]]; then
        return 0
      fi
      _gstack_register_warn \
        "gstack-register: invalid GSTACK_REGISTER_OPENCODE_COMMAND (not executable): $override; refusing to update opencode registrations"
      return 1
      ;;
  esac
  resolved=$(command -v "$override" 2>/dev/null) || resolved=""
  case "$resolved" in
    */*) [[ -x "$resolved" ]] || resolved="" ;;
    "") resolved="" ;;
  esac
  if [[ -n "$resolved" ]]; then
    return 0
  fi
  _gstack_register_warn \
    "gstack-register: invalid GSTACK_REGISTER_OPENCODE_COMMAND (not found): $override; refusing to update opencode registrations"
  return 1
}

# Say which names in GSTACK_REGISTER_GONE have no effect. That is no failure:
# ignoring a name only leaves files in place.
_gstack_register_check_gone_agents() {
  local -a gone=()
  local agent
  read -r -d '' -a gone <<<"${GSTACK_REGISTER_GONE:-}" || true
  for agent in ${gone[@]+"${gone[@]}"}; do
    case "$agent" in
      codex | muse | opencode | grok | pi) ;;
      claude)
        _gstack_register_warn \
          "gstack-register: warning: GSTACK_REGISTER_GONE ignores claude; use GSTACK_REGISTER_CLAUDE=no"
        ;;
      *)
        _gstack_register_warn \
          "gstack-register: warning: GSTACK_REGISTER_GONE names an unknown agent: $agent"
        ;;
    esac
  done
}

_gstack_register_called_gone() {
  local gone=" ${GSTACK_REGISTER_GONE:-} "
  [[ "${gone//[[:space:]]/ }" == *" $1 "* ]]
}

# Set REPLY to what a sync does with an agent's target: register, keep or
# remove.
#
# A command that this run cannot find does not prove that its agent was
# uninstalled: a scheduled job or a plain ssh command can have a shorter PATH
# than the terminal in which the agent was registered. So the target then stays
# as it is, and only the caller can say that the agent is gone.
_gstack_register_agent_action() {
  local agent="$1"
  if _gstack_register_has_agent "$agent"; then
    REPLY=register
    return 0
  fi
  # Claude has its own choice, which never depends on a command.
  if [[ "$agent" != claude ]] && ! _gstack_register_called_gone "$agent"; then
    REPLY=keep
    return 0
  fi
  # Pi's folder can be a link to this agent's. A Pi out of sight still needs
  # what is in it.
  if [[ "$agent" != pi && "$(_gstack_register_pi_skills_dir)" -ef "$("_gstack_register_${agent}_skills_dir")" ]]; then
    _gstack_register_agent_action pi
    [[ "$REPLY" != keep ]] || return 0
  fi
  REPLY=remove
}

# What the registration cache says about each agent, while a sync checks whether
# that cache is current.
declare -A _GSTACK_REGISTER_CACHED_AGENTS=()

# Print the state of an agent as the cache records it: 0 registered, 1 removed,
# keep for one that the sync left as it was.
#
# A sync does nothing for a kept agent, so whatever the cache says about it is
# still right. Taking that over lets runs that see an agent and runs that do not
# alternate without a full pass each time.
_gstack_register_agent_state() {
  _gstack_register_agent_action "$1"
  case "$REPLY" in
    register) printf '0\n' ;;
    remove) printf '1\n' ;;
    *) printf '%s\n' "${_GSTACK_REGISTER_CACHED_AGENTS[$1]:-keep}" ;;
  esac
}

_gstack_register_agent_registered() {
  [[ "$(_gstack_register_agent_state "$1")" == 0 ]]
}

_gstack_register_validate_runtime_paths() {
  # Resolve every mutable or watched root before the first filesystem change.
  # Individual helpers also validate, but this prevents a late invalid HOME or
  # override from leaving a partially generated tree behind.
  gstack_register_migration_stamp >/dev/null || return 1
  _gstack_register_upstream_state_dir >/dev/null || return 1
  _gstack_register_generated_skills_dir >/dev/null || return 1
  _gstack_register_opencode_generated_skills_dir >/dev/null || return 1
  _gstack_register_claude_skills_dir >/dev/null || return 1
  _gstack_register_skill_exclude_file >/dev/null || return 1
  _gstack_register_skill_grok_allow_file >/dev/null || return 1
  _gstack_register_codex_skills_dir >/dev/null || return 1
  _gstack_register_grok_skills_dir >/dev/null || return 1
  _gstack_register_pi_skills_dir >/dev/null || return 1
  _gstack_register_muse_skills_dir >/dev/null || return 1
  _gstack_register_opencode_skills_dir >/dev/null || return 1
  _gstack_register_registration_cache_file >/dev/null || return 1
}
