# GitHub settings for the fork

Settings of `akserg/uncharted_pc` that the owner applies by hand. [README.md](../../README.md) on branch `macos` is
written for them.

State on 2026-12-26, before applying: default branch `main`, Issues off, no website, no topics, description
"Fork of Supermedo/uncharted_pc with an Apple Silicon macOS port (branch macos, see Releases).".

**Until Issues are enabled, the README's "report on this fork" links do not work.** Until the default branch is
`macos`, the front page shows upstream's README.

## Values

| Setting | Where on GitHub | Value |
|---|---|---|
| Description | repository page, **About** (gear) | the text below |
| Website | **About** | `https://github.com/akserg/uncharted_pc/releases` |
| Topics | **About** | `macos`, `apple-silicon`, `moltenvk`, `rosetta`, `uncharted` |
| Default branch | **Settings > General > Default branch** | `macos` (`main` stays a clean copy of upstream) |
| Issues | **Settings > General > Features** | enabled |

Description:

```
Unofficial macOS (Apple Silicon) port of Supermedo/uncharted_pc: Uncharted: The Nathan Drake Collection. Fork; Windows/Linux users see upstream.
```

## The same with `gh`

```bash
gh repo edit akserg/uncharted_pc --description "Unofficial macOS (Apple Silicon) port of Supermedo/uncharted_pc: Uncharted: The Nathan Drake Collection. Fork; Windows/Linux users see upstream."
gh repo edit akserg/uncharted_pc --homepage "https://github.com/akserg/uncharted_pc/releases"
gh repo edit akserg/uncharted_pc --add-topic macos --add-topic apple-silicon --add-topic moltenvk --add-topic rosetta --add-topic uncharted
gh repo edit akserg/uncharted_pc --default-branch macos
gh repo edit akserg/uncharted_pc --enable-issues
```

`macos` must be pushed first, so that the default branch has this README.

Check:

```bash
gh repo view akserg/uncharted_pc --json description,homepageUrl,repositoryTopics,defaultBranchRef,hasIssuesEnabled
```

After the default branch changes, a new pull request on the fork proposes `macos` as its base, and `gh` commands run
in a clone may do the same. Keep `main` for upstream only.
