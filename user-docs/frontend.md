# Bounded frontend protocol

Use this protocol to build a client that loads headings first and issue bodies
as needed. For everyday commands, start with the [user guide](README.md).

`isled frontend --stdin` reads one JSON request and writes one complete,
newline-terminated JSON response. Both use `schema_version: 6`. Invalid input
fails before project discovery; operational failures produce stderr, exit 1,
and no partial JSON.

Version 6 adds Planning and Prepared to the work states, retaining state-entry
times, owner-reason filters, oldest-first ordering and limits. It keeps
Open/Closed lifecycle values and `outcome` reference fields. Older requests are
rejected; update the CLI and frontend together. Existing records need no conversion
for work tracking. Complete schema-6 `snapshot` output is supported separately.

## Request

```json
{"schema_version":6,"mode":"refresh","filter":{"status":"open"},"view_hash":null,"details":[{"id":"0058","hash":null}]}
```

- `mode` is `refresh`, `view`, `details`, or `choices`.
- `filter` is optional; see [filters](#filters) below.
- `choice_filter` optionally supplies independently parsed completion criteria,
  using the same fields and defaults as `filter`. See [completion choices](#filter-selection-and-completion-choices).
- `view_hash` is an optional previous view hash.
- `details` defaults to an empty array. Each entry has a unique canonical
  four-digit nonzero `id` and optional `hash`. Missing or null hashes request
  complete values. Hashes use exactly 16 lowercase hexadecimal digits.

Unknown request fields and duplicate detail IDs are errors. Root discovery and
`--root` retain their normal CLI meaning.

An optional `graph` field requests the [dependency layout](#dependency-layout).
Omitting it preserves the existing flat response and avoids graph extraction.

### Filters

| Field | Selection |
| --- | --- |
| `status` | `open` by default; also `closed` or `all`. |
| `kind`, `work_state`, `work_reason`, `tags` | Metadata constraints with the same semantics as CLI listing. |
| `oldest_first` | False by default; true sorts by Since, then ID, with undated issues last. |
| `limit` | Optional non-negative integer; caps issues after every criterion, including text. Zero returns none; absent means all matches. |

Work filters take IDs from `workflow show --json`. Unknown IDs produce a diagnostic.
The work projection includes a display `label` for the selected reason or state.
The default work states are `not-queued`, `planning`, `prepared`, `queued`, `in-progress` and `awaiting-owner`.
The default owner reasons are `review` and `clarification`. Rust filters summaries;
tags are not sent per summary. See [text and completion](#filter-selection-and-completion-choices)
for `text`, conjunctive `kinds` and scoped choices.

### Read scopes

| Mode | Read scope |
| --- | --- |
| `refresh` | Reconcile the whole ledger, then get filtered summaries, ledger-wide unreadable diagnostics and requested details under one lock. |
| `view` | Select cached summaries with ordinary best-effort freshness. |
| `details` | Inspect requested records and their direct neighbors, sharing reads and parsing. |
| `choices` | Return completion choices without selecting a view or inspecting requested details. |

Choices-only requests need absent/null `view_hash` and absent/empty `details`.
Detail requests reject `choice_filter`.

Normal cache membership reconciliation may enumerate filenames and inspect new
or pending files. It does not reread every existing body.

Missing, incompatible, or corrupt
caches can require a full rebuild before completing any mode. Rust owns that
recovery; clients need no recovery handshake or successful-rebuild notice.
Unrecoverable failures remain errors.

## Response

The top-level fields are `schema_version`, losslessly encoded `root`,
`view_hash`, `view`, `changes`, `first_warning`, and `warning_targets`. Byte objects use the
[snapshot encodings](snapshot.md); paths are canonical absolute paths.

`first_warning` is independent of the filter and conditional view hash. It is
null when no retained issue findings exist, otherwise the lowest affected ID as
`{"type":"issue","issue":SUMMARY}` or `{"type":"problem","problem":PROBLEM}`.
Summary/problem shapes are the same as below.

This field was introduced in
schema 3; schema-6 consumers may still treat absence as unavailable warning
navigation. It is returned even when `view` and `changes` are unchanged.

`warning_targets` contains every affected issue once, ordered by ID, using the
same summary/problem shapes. It is independent of filtering and conditional
view hashes and reads only cached metadata; destinations load bodies as needed.
Older executables may omit it, in which case consumers can use `first_warning`
for single-target navigation. Empty arrays mean no known findings.

Known state is not proof of a whole-ledger check. Detail warnings include retained
findings that cannot yet be disproved because a related record is unreadable.

### Summaries and changed details

For refresh/view requests, `view_hash` identifies the current view; `view` is
null when it matches the supplied hash, otherwise an object with:

- `issues`: summaries in the requested order (ascending ID by default) containing `id`, `status`, `ready`, `kind`,
  encoded `title`, encoded `path`, and `work` with `state`, nullable `reason`
  and `question`, nullable UTC `since`, optional UTC `paused_since`, completed `recorded_seconds` and nullable `running_since`.
  Complete detail issues also contain `work.spans`; see [work tracking](work-tracking.md#files-and-agent-data).
- `unavailable`: ledger-wide unreadable entries, with `id`, encoded `path`, and
  actual `error`, including files outside the filter.

Detail-only and choices-only replies have null `view_hash` and `view`.
Choices-only replies have an empty `changes` array. `changes` contains only
requested IDs whose current live hash differs, in ascending order. Each has
`id`, `hash`, and `type`:

- `issue`: `detail` contains `issue` in the complete snapshot issue format,
  `targets` with referenced/diagnostic target summaries, and `unavailable` with
  relevant unreadable targets. Targets can be outside the filtered view; target
  summaries remain ordered by ID.
- `deleted`: the requested identity is absent.
- `problem`: `problem` has `id`, `path`, and `error`. A null path means identity
  could not be established safely; offer no file action for it.

Omission confirms unchanged data only after the whole request succeeds and the
client verifies its root, requested IDs, and request generation. Do not apply
partial output. Full views reject unsafe or ambiguous identities as snapshots
do. Targeted lookups report uncertain absence as a problem, not a deletion.

## Freshness and hashes

Hashes are XXH3-64 of the compact JSON representation of the complete view or
of a detail payload including its `type`. Detail identity is the request/map key.

The hash covers content, readiness, reference resolutions, relation warnings,
and returned target summaries/problems. A dependency changing can therefore
invalidate detail data while the selected issue's authored bytes stay equal.
Clients treat hashes as opaque conditional tokens, not authenticated identities.

The accepted negligible accidental collision risk is the same as the disposable
content cache; these hashes are not security checks.

Direct neighbors are inspected before constructing requested detail semantics.
Prose-only target summaries use cached metadata and its existing best-effort
external-edit freshness. A full refresh reconciles all source records. There is
no atomic snapshot against external editors and no recursive graph read for
ordinary scrolling. Copied-title repair, lossless prose, warnings, and readiness
retain their existing contracts.

## Dependency layout

Graph data remains opt-in in schema 6 (introduced in schema 3). Dependency layout
rules remain unchanged. `view.issues` follows the requested selection order,
ascending ID by default. Graph clients use `graph.plan.rows` for display order,
keeping complete heading metadata separate from bounded body requests:

```sh
isled frontend --stdin <<'EOF'
{"schema_version":6,"mode":"view","filter":{"status":"open"},"graph":{"direction":"prerequisites"}}
EOF
```

`graph` accepts `direction` (`prerequisites` or `dependents`) and an optional
previous `hash`, with the same 16-lowercase-hex syntax as other conditional tokens.
It is valid only with `view` or `refresh`.

All filter criteria apply before layout, including work state, owner reason,
tags, kind, text, oldest-first selection and issue limits. Layout then orders
that selected set by dependencies; it does not promise FIFO row order.
Emacs requests a graph only in hierarchy mode. Flat mode uses summaries alone.

For a filtered Open graph:

```sh
isled frontend --stdin <<'EOF'
{"schema_version":6,"mode":"view","filter":{"status":"open","tags":["rust"],"text":["timeout"]},"graph":{"direction":"prerequisites"}}
EOF
```

A graph request returns `graph` containing `hash`, `direction`, and `plan`.
The plan is null only when the supplied graph token matches. A changed plan has:

- `lanes`: the number of logical columns, zero for an empty selection.
- `rows`: each selected readable issue exactly once, in deterministic topological
  display order. Every row has canonical string `id`, zero-based `lane`, `start`
  and `targets`, plus omitted-connection counts when nonzero.
- `start`: the earliest incoming source row index, or null for a root.
- `targets`: sorted unique absolute row indices for direct outgoing display
  routes. Targets follow their source row. The target row supplies its lane;
  edges sharing a destination share its vertical track.
- `filtered_prerequisites`, `filtered_dependents`: nonnegative counts of direct
  neighbors inside the status selection but excluded by additional filters.
  Each field is omitted when zero, keeping unfiltered plans compact. Their semantic direction
  is independent of the display direction. Neighbors excluded by status or
  unreadability never contribute; either surviving relation half counts once.
- `drawing`: physical lane assignments and sparse routing-only junctions for
  the text gutter, described below. The fields above retain their direct-edge
  meaning independently of the drawing.

Connected components stay contiguous and are placed by their smallest issue ID;
independent issues are singleton components in that same order. Inside each
component, dependency order takes precedence and newly unblocked branches are
followed first, using issue ID among nodes unblocked together. The number of
outgoing edges does not determine which branch comes first.

Lane zero is reserved for roots (`start: null`); incoming tracks and their
terminal issues occupy higher lanes. Algorithm changes invalidate the graph
token; the current drawing layout uses algorithm version 6, with lane
reservations kept independent for each connected component.

### Drawing routes

The paired 0.37.0 CLI and frontend replace the old unversioned drawing format.
`drawing.version` is `1`; older formats are rejected with an instruction to use
matching versions. Flat data, complete snapshots and issue files are unchanged.

`drawing` contains `lanes`, ordered `steps`, and sorted `routes`:

- A step has `row` (an index into `plan.rows`, or null for a routing-only line)
  and `lane`. Real rows occur exactly once, in semantic order.
- A route has `source` and `target` **step indices**, and `lane` for its vertical
  track. It goes right from the source, down that track, then right to the target.
  Routes are sorted by `(source, target)` with no duplicate pairs.
- A source with only one destination may merge into that destination's existing
  track. Otherwise incoming branches remain separate until their intended merge.
- Sources with identical complete sets of at least two destinations may share a
  routing-only fork. When its incoming tracks need merging, a separate merge
  line immediately precedes the fork. Routing lines have no selectable issue or
  loaded body. Each source must still reach exactly its semantic `targets`.

Headings carry horizontal connections where possible. Pure merges and forks use
corners and T junctions; `┼` is forbidden. `╪` crosses two independent paths and
never joins them. Every path moves right or down, including in the reversed view.
There is no per-scroll route planning or full rows-by-lanes glyph matrix.

Clients eagerly validate row identity/order, direct paths, right/down geometry,
column-zero roots and interval occupancy. Overlapping tracks are allowed only
for a one-destination source joining the same target. A passing track cannot
intersect an unrelated node. These checks are independent of semantic row lanes,
which retain their previous meaning and need not match physical drawing lanes.

Prerequisites-first routes run from prerequisites to dependents. Dependents-first
reverses display traversal only; stored wait meaning does not change. Draw an
edge only when both readable endpoints meet the complete filter. Never
bridge an excluded intermediate node. Readiness retains its actual-ledger meaning.
Unreadable records and retained warnings use the existing independent fields.

### Graph freshness and bounds

The graph token covers algorithm version, status, direction, selected identities
and direct edges, plus omitted-connection counts. Title/prose changes do not
change it unless they change text-filter membership; relevant edge changes do even when
headings and readiness remain equal.

Thus a response can have null `view` and a
changed graph plan, or changed headings and null `graph.plan`. Validate a retained
or supplied plan against the current heading membership before displaying it.

Rust obtains status-selected edges from metadata, counts connections cut by
additional filters in one indexed pass, and lays out the remaining direct edges.
Warm metadata-only graph selection does not read issue bodies; refresh, explicit detail requests and text matching retain
their existing read scopes. Emacs retains the logical plan; ordinary scrolling
and expansion make no layout request. No persistent Rust layout cache is used.

Transport and retained logical storage grow with nodes plus edges, without a
dense row-by-lane matrix. A provisional 1,000,000-edge budget retains the measured
candidate's allocation bound for status-selected edges before additional filters:
exceeding it rejects the graph request, preserving
the previous view. No edge is silently omitted, and lane width has no fixed cap.

Cycles are errors. Clients keep their last good view on failure.

Graph view requires the matching CLI and frontend. There is no graph fallback for
older CLIs. Flat and graph clients both use the current wire schema.
Graph layout itself does not change issue files. Optional work tracking is a
separate schema-6 boundary shared with complete snapshots.

## Filter selection and completion choices

The optional `filter.text` array adds case-insensitive literal terms. Every term
must occur somewhere in the candidate's complete Markdown record; terms may match
across different sections, including relation reasons. A term containing spaces
is a phrase. Empty or multiline terms are invalid.

`filter.kinds` adds conjunctive
kind constraints alongside the existing optional `kind`; incompatible kinds
produce no matches. Existing request defaults and CLI `search` behavior remain.

Metadata selection runs first. Text selection reads those candidate files through
the existing per-operation reader; no persistent text index is introduced.
Read/encoding failures fail the response without partial results. Metadata keeps
its existing freshness boundary. Text filtering does not refresh unrelated bodies
or validate dependency neighborhoods. A full refresh remains the reconciliation
boundary.

Refresh/view responses also contain `choices`, an array of prefixed strings:
`t:NAME`, `k:NAME`, `s:open`, `s:closed`, `w:STATE` for work states, and `r:REASON` for configured reasons. Choices cover the ledger's cached
metadata, independently of the current filter, and are returned even when `view`
is null.

`s:closed` is a frontend label for stored status `closed`; request
`filter.status` still uses `closed`. Detail responses omit choices. Clients
may ignore this additive field. The human filter grammar belongs to the Emacs
frontend; this protocol transports its parsed criteria.

Supplying `choice_filter` scopes choices to readable cached issues matching all
of those criteria, including Unicode text terms and literal phrases. Tags and
kinds come only from those matching issues. Status choices ignore the supplied
status constraint, because choosing a status replaces status rather than adding
another constraint. With no matching issue, that category has no choices;
an empty ledger yields an empty array.

Statuses appear first (`open`, `closed`),
then work states in `not-queued`, `planning`, `prepared`, `queued`, `in-progress`, `awaiting-owner`
order when configured. Additional states follow by ID, then configured reasons
(Review first, then by ID), then unique alphabetically
ordered tags and kinds.

Work-state choices
ignore the supplied work-state constraint while respecting the other criteria.
Owner-reason choices similarly ignore the reason constraint. Limits never cap
completion choices; they describe matching metadata, not just displayed rows.

Cached tag and kind values
are fully validated in that order before contextual choices return, including
when no issue matches. Text read failures still fail the complete response.

Elapsed time alone does not change hashes: completed seconds and the running
start are stable; clients calculate elapsed running time when needed.

Clients send the criteria remaining after removing the exact token occurrence
being edited. For status completion they remove every status token. The full
`filter` still describes the actual typed query for the preview.

A cursor move
or partial token can request `choices` alone; valid text edits can obtain both
the preview and contextual choices in one `view` request. Both selections share
the command's retained file reads.

There is no persistent completion cache or
text index. Omitting `choice_filter` retains the older ledger-wide choices,
including both status labels, Not queued and all configured states and reasons.
