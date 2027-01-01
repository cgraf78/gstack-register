# Tests

`test/run` executes ten standalone suites:

- `cli-test` covers the public command, XDG roots, absolute-path validation,
  legacy takeover ordering, source-absent uninstall, and signal cleanup;
- `gstack-cache-test` covers the cold/warm sync lifecycle, fingerprint rescue of
  mtime-only touches, target repair, new, gone, and unseen agents,
  fingerprint input goldens, and the target-fingerprint skip on source-only
  trips;
- `gstack-register-test` covers discovery, built-in skips, every exclusion-file
  and Grok-allowlist syntax, unmatched warnings, and cache invalidation;
- `gstack-opencode-test` covers dependency-free transforms, routing
  descriptions, runtime assets, collisions, partial failures, repair, and agent
  removal;
- `gstack-agents-test` covers Claude, Codex, Grok, Muse, Pi, generated
  content, Grok allowlist and rewrite, cache fast paths and races, stale
  cleanup, uninstall, and historical state migration;
- `gstack-ownership-test` covers what a sync, a gone agent, and an uninstall
  remove and what they keep and name, for every agent: links and copies that the
  user made of gstack skills, and files of theirs inside our folders;
- `gstack-unseen-test` covers a Muse that works in another home than `HOME`, and
  agents whose command a run cannot find: their
  registrations stay for every agent, with and without a cache, until the caller
  names an agent as gone, and wrong names change nothing;
- `gstack-failure-test` covers syncs in which one agent or one skill fails: all
  the others get their update, the failed one is named, and a later sync repairs
  it; also what a sync leaves that was stopped halfway, links that must not
  disappear during one, and exclusion lists that come, go, change, or cannot be read;
- `gstack-provenance-test` covers the generated `SKILLS.md` provenance index
  against the provider's own source scan, guard-shaped absolute runtime path
  rewrites, checkout relocation repair, index pruning and repair, and index
  uninstall; and
- `install-test` covers the checkout-backed symlink, custom install roots,
  idempotence, and refusal to overwrite a user-owned command.

The first provider commit imported 156 assertions from public dotfiles before
the implementation was refactored. Those assertions remain the behavior
contract; provider-only CLI and packaging assertions extend it.

Every fixture uses synthetic skill content and a validated temporary HOME. No
suite reads installed agent configuration, a live gstack checkout, private
overlays, or network services. Tests assert resulting content, symlink graphs,
ownership markers, preserved unmanaged paths, and cache behavior rather than
merely checking that a mock command was called.
