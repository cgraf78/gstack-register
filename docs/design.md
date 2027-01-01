# Design and ownership

## Boundary

gstack-register owns behavior reusable across configuration managers:

- source-skill discovery, name normalization, built-in non-skill exclusions,
  user exclusion parsing, and the optional Grok allowlist;
- shared, Grok, and OpenCode-specific generated skill transforms;
- Claude, Codex, Grok, Muse, OpenCode, and Pi registration shapes;
- agent availability, managed ownership markers, collision policy, stale
  cleanup, and uninstall;
- source and target fingerprints, warm-cache validation, and repair; and
- safe takeover of the historical dotfiles-generated install shape.

Consumers own the upstream and provider dependency declarations, the actual
exclusion choices, and activation timing. A consumer may run `sync` after a
dependency update and from its normal reconciliation loop. gstack-register
must not learn that consumer's overlay, fleet, host, or policy-fragment model.

## Why generation is provider-owned

The committed gstack checkout uses Claude-oriented skill content. Codex
needs globally unique `gstack-*` names, while OpenCode requires a smaller
frontmatter schema. Grok has no upstream host, so the
Claude-shaped bodies would tell it to call Claude tools, `--model "claude"`,
`ExitPlanMode`, and `CLAUDE.md`. Linking the upstream files directly would
either mutate the checkout or make each consumer reimplement the same
transforms.

The shared generated tree rewrites only the runtime paths that historically
referenced a global Claude gstack root. Project-relative `.claude/skills` paths
remain project-relative. Grok dests are rewritten copies of that shared tree,
not links into it, so Claude/Codex never observe Grok tool names.
OpenCode generation recovers routing text for its description, allowlists
frontmatter, rewrites global skill paths, and omits the Codex wrapper so
OpenCode cannot recursively invoke another agent. Every agent's `SKILL.md` names
files in the checkout itself: a skill keeps parts of its text in files of its
own, and upstream adds and moves those at will.

No transform runs gstack `setup` or Bun. Upstream changes that affect generated
host contracts must be reviewed here and covered by a synthetic fixture rather
than silently adding a build-time dependency.

## Skill provenance

Every sync writes `SKILLS.md` into the shared generated tree from the same
source scan that drives generation, so the index cannot drift from the
registrations it describes. Each section maps one agent-visible link name to
its generated body (with the generator version) and the upstream `SKILL.md`
that body tracks. The upstream `guard/SKILL.md`, for example, would
materialize as:

```text
## gstack-guard
- claude: ~/.claude/skills/gstack-guard -> <data>/gstack-register/skills/gstack-guard
- generated: <data>/gstack-register/skills/gstack-guard/SKILL.md (gstack-register-skill-v1)
- upstream: <checkout>/guard/SKILL.md
```

(One `- <agent>:` row exists per destination; only the `claude` row is shown.)

The generated body carries `gstack-register-source` and
`gstack-register-generator` markers repeating the `upstream` and `generated`
rows. Its historical `$HOME`/`~` Claude-root references to sibling
directories (such as guard's hook commands into `careful/` and `freeze/`) are
rewritten to checkout-absolute references, while project-relative
`.claude/skills` checks keep their relative form. Because generated bodies
bake in the absolute checkout path, the source fingerprint includes the
checkout root itself: renaming or relocating the checkout invalidates the
warm cache and the next sync regenerates every reference.

To re-verify a misbehaving skill, resolve the agent-visible link with
`readlink`, compare the generated body's markers against its index section,
and run `gstack-register sync` to repair. The index header repeats these
steps wherever the generated tree is inspected. Index generation, marker
agreement, relocation repair, and uninstall cleanup are covered by
`test/gstack-provenance-test`, which asserts the index against the
provider's own source scan.

## XDG ownership

Configuration, durable generated data, cache, and migration state have separate
roots:

```text
config  $XDG_CONFIG_HOME/gstack-register/{skills-exclude,skills-exclude.d/*,skills-grok-allow}
data    $XDG_DATA_HOME/gstack-register/{skills,opencode-skills}
cache   $XDG_CACHE_HOME/gstack-register/registration-v1
state   $XDG_STATE_HOME/gstack-register/legacy-dotfiles-v1
```

Generated trees use the data root rather than cache because agent links must
remain valid even when a cache cleaner runs. The cache is fully derived. The
state marker records a completed one-time takeover, while `$HOME/.gstack`
remains exclusively upstream gstack runtime state after migration.

Unset or relative XDG variables use the standard absolute HOME fallback.
Explicit integration overrides must already be absolute. This makes the same
configuration deterministic regardless of the command's working directory.

## Ownership and conservative cleanup

New directories carry `.gstack-register-managed`; generated skill bodies carry
`gstack-register-source` and `gstack-register-generator` comments. The provider
also recognizes the exact historical `.dotfiles-managed-gstack`,
`dotfiles-managed-*`, and `$HOME/.gstack/dotfiles-*` shapes. In the skills
folder of every agent, a sync and an uninstall remove only:

- a `gstack-*` link that is named like the generated skill it points to; and
- a `gstack-*` directory with the marker or the generated-body signature whose
  skill has the name of the directory, and which holds nothing but the files
  that the provider writes.

Everything else is the user's. A link into the upstream checkout, a link or a
copy under another name, a copy without a marker, or a text that mentions a
gstack path proves nothing about who made it, although an older installation
by upstream's own `setup` can have left the same. Such entries remain untouched
and are named in one line per skills folder, by every sync that has work to do
and by an uninstall. The names `gstack-*` are the provider's: a copy that a
user renames within them, in the directory and in the skill, counts as
provider-owned.

Unmanaged collisions are not errors because a user may intentionally own a
same-named skill. They warn and remain untouched. The OpenCode runtime root
holds only links to its assets and folders of such links; whatever else is in it
is the user's and stays, too, with the marker, so that a later sync finds its
root again.

The generated trees in the data root are not a place for user content: a sync
repairs any marked directory there, whatever is in its `SKILL.md`.

A run can be stopped at any point. What it leaves must not look like the user's
to the next one: where a skill folder of ours belongs, an empty folder without a
marker is replaced, and temporary files of the shared tree are written beside
the skill folders, because Muse copies a folder with everything in it. A link
that is right stays untouched, so that an agent that starts during a sync finds
all its skills.

Takeover ordering is transactional at the tree level: generate new XDG data,
relink every managed target, validate the registration pass, and only then
remove recognized legacy generated roots and record completion. A missing
completion stamp disables the warm fast path so interrupted cleanup is retried.

## Cache correctness

The source fingerprint includes every registrable `SKILL.md`, runtime asset,
agent availability state, and the exclusion-file and Grok-allowlist checksums.
The target fingerprint includes each expected agent link, generated file,
marker, and unexpected managed child. A cache entry also stores mtime watch
records for the relevant sources, outputs, and parent directories, and the
places that the run used: a warm sync with another `HOME`, XDG root, checkout, or
policy file is a full one, although every path that the cache names is unchanged.

A sync reads every exclusion list once, before it asks the cache, and goes only by
what it got there. The cache holds one checksum over their names and contents, and
over the names in `skills-exclude.d` that do not count. So the next sync notices a
list that was away for a moment, was replaced by an older file, or changed during
the sync before.

A full sync takes the source fingerprint before it reads the first skill and
again at the end. If they differ, the checkout changed in between, no cache is
written, and the next sync does a full pass.

An agent's state is present, gone, or out of sight. Only the caller can say that
an agent is gone, because a missing command may only mean a shorter `PATH`. A
sync does nothing for an agent out of sight, so the check takes over what the
cache recorded about it: runs that see an agent and runs that do not can
alternate without a full pass. A full pass in between records that it skipped
the agent, and the next run that sees the agent brings its target up to date.

An unchanged watch inventory is the cheapest fast path. A newer path falls
back to source and target fingerprints. When those still match, the cache is
re-armed to a timestamp captured before validation so a concurrent mutation
cannot be hidden by a later completion time. The launcher's temporary registry
removes the fence on success, failure, or a terminal signal.

## Packaging

The repository ships one thin Bash launcher and provider-private sourced
modules. `install.sh` symlinks the launcher instead of copying it, so a checkout
update cannot leave the command and implementation at different versions.
Bash 4.0 is the minimum because associative arrays keep source lookup and stale
target checks linear rather than rescanning the checkout for every agent.
