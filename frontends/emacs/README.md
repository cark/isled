# Isled for Emacs

<a id="emacs-frontend"></a>

See what is ready, understand what is blocked, and keep the next step in reach.
Isled brings your project's issues into Emacs, with a dependency view and an
editor for creating and updating them.

Your issues stay in ordinary Markdown files under `.issues/`. You and your
coding agents can work on the same ledger; the view follows changes on disk.

[Install](#installation) · [Open a ledger](#getting-started) ·
[Browse](#navigation-and-folding) · [Filter](#issue-filtering) ·
[Edit](#add-edit-and-close-issues) · [Track work](#work-state-and-time) ·
[Customize](#customization)

**See what is ready and what is waiting.** Expand an issue for its details, follow
a dependency, and return to where you were.

![Browsing a sample project's dependency hierarchy and expanding an issue](images/hierarchy.gif)

**Find the work you need.** Filter by status, work state, tags, kind, or words anywhere in an
issue, with results updating as you type.

![Filtering the sample project's issues by tag and text](images/filtering.gif)

**Write it down while it is fresh.** Create an issue, add a useful detail, and
save it back to the ledger.

![Creating a download-size issue, editing its statement and reading the saved result](images/editing.gif)

**Pick up work and keep its history.** Queue an issue, start its timer, pause
for a break, and hand it over for review. Each work session keeps its own span.

![Queueing an issue, timing work, pausing and resuming, then inspecting its work history](images/work-tracking.gif)

The demos use a fictional project, Trail Notes. The interface shown is the actual
Emacs package.

## Installation

You need **Emacs 30.1+** with built-in TLS and zlib support. Your package
manager installs **markdown-mode 2.6+** and **Transient 0.8.0+**. On first use,
Isled automatically downloads the matching CLI; no Rust compiler, PATH setup or
separate verification tools are needed.

### With your package manager

Use the [Elpaca, straight.el or built-in package-vc recipes](packaging.md).
They support the `release` branch, a fixed tag or commit, and development on
`main`. Isled is not yet listed on MELPA.

<a id="package-archive"></a>

### From the release archive

Download **`isled-0.39.1.tar`** from the [release page](https://github.com/cark/isled/releases).
Make the dependencies available through your configured GNU/NonGNU ELPA or
MELPA archives, and allow upgrades to bundled packages:

```emacs-lisp
(setq package-install-upgrade-built-in t)
```

Run `M-x package-refresh-contents`, then `M-x package-install-file` and select
the downloaded tar.

Emacs 30's bundled Transient is too old for Isled. Restart Emacs if an older
Transient was already loaded when you upgraded it.

### First use

Visit your project and run **`M-x isled`**. Its matching CLI downloads automatically
on first use, with progress and cancellation.
You can also run `M-x isled-setup-cli` to prepare it separately.

Setup opens a side window with the full executable and agent skill paths through
`current`. It stays visible while the ledger opens. Copy the paths into your shell
or agent setup, or follow **Open installation folder** to browse them.

Press **`q`** in that window when you are done; **`M-x isled-show-installation`**
brings it back. The paths follow upgrades; Emacs keeps using its exact compatible CLI.

Managed downloads support x86-64 Linux and Windows, and Apple Silicon macOS;
see [platform requirements](../../README.md#requirements) for minimum versions
and test limits. [CLI setup and recovery](user-guide.md#cli-setup-and-upgrades)
covers cancellation, upgrades, offline reuse and separately installed executables.

<a id="local-configuration"></a>

For a source build or development checkout, follow the
[contributor setup](CONTRIBUTING.md#source-development-setup).

## Getting started

Open the ledger that fits your work:

- **`M-x isled`** uses the project you are visiting.
- **`C-x p i`** chooses a known project.
- **`M-x isled-open-directory`** opens any local directory.

If the directory has no ledger, you can create one or use a parent ledger.
A new view shows open issues, arranged by dependency.

The `C-x p i` shortcut is installed only if that key is free;
`M-x isled-open-project` is always available.

<a id="opening-projects-and-directories"></a>

Use `C-u C-x p i` for an additional view with independent filters and folds.
The [project and view guide](user-guide.md#opening-projects-and-directories)
explains parent ledgers, view reuse and duplication.

## Navigation and folding

| Key | Action |
| --- | --- |
| `TAB` / `S-TAB` | Move between issue headings and links. |
| `RET` | Expand or collapse an issue; follow a link at point. |
| `C-TAB` / `C-S-TAB` | Move directly to the next or previous issue. |
| `j` | Find an issue by ID or title, including issues outside the filter. |
| `M-,` / `C-M-,` | Go back / forward through issue navigation. |
| `C-RET` | Collapse all issues. |
| `w` | Queue, time or review work; see its history. |
| `S` | Choose hierarchy, issue ID or oldest first. |
| `g` | Refresh. |
| `?` | Show commands and keys. |
| `q` | Quit the view. |

Some modified Tab keys depend on terminal support; all commands are also
available through `M-x`.

<a id="dependency-graph-view"></a>

The hierarchy puts prerequisites before the work they unblock. Use **`d`** to
reverse it or **`v`** for a flat list. ID colors distinguish ready, waiting and
closed issues.

Filters can hide dependencies: an issue at the top may still be waiting.
See [reading the graph](user-guide.md#dependency-graph-view).

<a id="issue-search"></a>
<a id="opening-issue-files"></a>
<a id="open-markdown-source"></a>

Opening a local issue file normally reveals it in the issue view. Press `s` to
open its Markdown source instead. See [file links and source access](user-guide.md#opening-issue-files).

## Work state and time

Press **`w`** on an issue to plan it, queue it, start or pause work, ask a
question, or request review. For a customized workflow, `w w` lets you choose
a project state and reason. `w t` starts its clock when you pick up the work.

**Plan** marks an approach being discussed. **Mark prepared** means it is settled
enough to implement. Both are untimed. Find them with `w:planning` or `w:prepared`;
queueing replaces the preparation stage.

**Start in progress** moves the issue to In progress and starts a timer.
**Pause clock** ends the session. **Resume clock** starts another in the same state. **Work history** shows every span and their total. Use
**Start without timing** when the state is all you need.

Headings keep it brief: **Planning**, **Prepared**, **Queued**, **In progress**,
**Question** or **Review**,
with elapsed work time. Running timers count up in the heading about once a second.
Read the pending question in Work history.

For a queue, filter with `s:open w:queued` or `s:open r:review`, then press
**`S`** and choose **Oldest first**. The flat list puts the earliest arrivals
first; hierarchy follows dependencies.

This is optional: ordinary issues need no extra fields. See the
[work guide](user-guide.md#work-state-and-time) for clocks and corrections.

## Issue filtering

Press **`f`** to edit the current query. Results preview while you type;
**`RET`** keeps the query and **`C-g`** restores the previous view.

<a id="search-examples"></a>
<a id="filter-examples"></a>

| Query | Find |
| --- | --- |
| `s:open t:sync` | Open issues tagged `sync`. |
| `s:open w:queued` | The work queue. |
| `s:open r:review o:oldest-first` | The review queue, earliest arrivals first. |
| `k:bug` | Bugs, open or closed. |
| `s:closed "disk full"` | Closed issues containing the phrase “disk full”. |
| `t:mobile t:sync downloads` | Issues with both tags and the word “downloads”. |

All terms must match. These are complete queries: replace the existing text to
try one. No status term means both statuses. `O`, `C` and `A` choose Open, Closed
or All while keeping the other terms.

<a id="completion-interfaces"></a>
<a id="search-and-preview"></a>
<a id="filter-memory"></a>

`TAB` completes tags, kinds, statuses, work states, owner reasons and ordering.
The [filter guide](user-guide.md#issue-filtering)
covers quoting, completion interfaces and previews. Ordinary `C-s` searches text
already loaded in the buffer; use `f` to search complete issues across the ledger.

## Add, edit and close issues

Press **`a`** to add an issue or **`e`** to edit one. Give the draft a title and
describe the concern. Add tags, dependencies and evidence as the work takes shape.

| In the editor | Action |
| --- | --- |
| `C-x C-s` | Save and keep editing. |
| `C-c C-c` | Save and return to the ledger. |
| `C-c C-k` | Cancel unsaved edits after confirmation. |
| `C-TAB` / `C-S-TAB` | Move between fields and buttons. |
| `TAB` | Complete a value or indent multiline text. |
| `C-c ?` | Show editor help. |

When the work is resolved, press **`c`** in the view. Record the evidence and
outcome, then save to close the issue. Closure is permanent; ordinary saves keep
an open issue open.

Errors appear beside the fields that need attention. If someone else changed
the issue, press `C-c ? r` to open the latest version alongside a read-only
copy of your draft. The
[editing guide](user-guide.md#add-edit-and-close-issues) covers recovery and completion.

## Customization

Run `M-x customize-group RET isled RET` for options and faces. Common choices are
the [filter completion interface](user-guide.md#completion-interfaces),
[colors and fonts](user-guide.md#theme-and-identity-styling), and
[key bindings](user-guide.md#key-binding).

<a id="theme-and-identity-styling"></a>
<a id="face-reference"></a>
<a id="key-binding"></a>
<a id="presentation"></a>
<a id="identity-header"></a>
<a id="help-menu"></a>

The [user guide](user-guide.md) contains the full interaction and configuration
reference. `?` in a view and `C-c ?` in a draft keep help close at hand.

## Refresh and warnings

<a id="automatic-refresh"></a>
<a id="known-warnings"></a>

The view refreshes when issue files change and keeps your filter. Press **`g`**
to refresh manually. If **Known warnings** appears, press **`!`** to see what
needs attention. See the [warning guide](user-guide.md#known-warnings) for details.

## Working with an agent

Give your coding agent the [Isled skill](../../skills/isled/SKILL.md) to manage
the same ledger through the CLI. Use Emacs to read its findings, adjust a draft
or follow the next dependency.

The matching skill is installed alongside the CLI. Run
**`M-x isled-show-installation`** and use the displayed `current/skill/` directory
in your agent setup. Keep its reference files with it. After an upgrade, an agent
that already loaded the skill may need to reload it or start a new conversation.

## AI use

Isled is developed with substantial help from AI coding agents, including its
code, tests and documentation. The GIFs above are recordings of the real frontend
using fictional issues.

## Contributing

<a id="bounded-loading"></a>
<a id="code-map"></a>
<a id="validation"></a>
<a id="private-graphical-checks"></a>
<a id="interactive-candidate-previews"></a>

Implementation, the code map, package building, isolated tests and demo recording
live in the [frontend contributor guide](CONTRIBUTING.md).
