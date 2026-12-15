# GitHub publish (Factory-made apps)

Implemented in `Sources/HarnessCore/GitHubPublish.swift`
(`GitHubPublishService`), 2026-12-15. GUI wiring is intentionally left for
the Saturday GUI pass; this is the headless core.

## Authentication design

Factory never stores, reads, or displays credentials.

- **New repository**: delegated to the `gh` CLI
  (`gh repo create <name> --private|--public --source=. --remote=origin --push`).
  Sign-in is performed by the user themselves (`gh auth login`, browser /
  device flow, passkey-compatible); `gh` keeps the credential in the system
  keychain. Factory checks only the exit code of `gh auth status` and never
  asks `gh` to print a token.
- **Existing `origin`**: plain `git push -u origin <branch>`, authenticated by
  whatever the user already configured (SSH key or git credential helper).
  Non-GitHub origins are refused.
- `GIT_TERMINAL_PROMPT=0` / `GH_PROMPT_DISABLED=1`: a missing credential
  fails fast with a typed error (`ghUnavailable`, `ghNotAuthenticated`,
  `gitIdentityMissing`) instead of hanging on an invisible prompt.
- URL userinfo is redacted from every error and log line. Pushes are never
  forced.

## Safety gates before the first commit

- Repository name validated (ASCII letters/digits/`.`/`-`/`_`, no `.git` suffix).
- Secret-like files (`.env*`, `credentials*`, `id_rsa*`, `id_ed25519*`,
  `*.pem`, `*.key`, `*.p12`) anywhere in the tracked/untracked set abort the
  publish with `secretFilesPresent`.
- Default visibility is **private**.
- A dirty tree is committed only when the request opts in; otherwise
  `dirtyWorkingTree`.
- Missing git identity is an error, never invented.

## Flow

1. `git init -b main` if the project is not a work tree yet.
2. Secret scan, then initial/pending commit if needed.
3. Existing GitHub `origin` → push. Otherwise `gh repo create … --push`.
4. Result carries the web URL, branch, and whether the repo was created.
