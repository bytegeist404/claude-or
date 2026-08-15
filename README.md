# claude-or

**Run [Claude Code](https://claude.com/claude-code) with any model on
[OpenRouter](https://openrouter.ai) — including the completely free ones.**

`claude-or` is a small wrapper that starts Claude Code with OpenRouter as its
backend instead of Anthropic's own API. It is one command with no permanent
changes: when the session ends, the system is left exactly as it was before.

```
claude-or                  # start Claude Code on the default model
claude-or -m vendor/model  # any OpenRouter model id
claude-or -l               # list free models that work with Claude Code
```

## Why this exists

Claude Code is Anthropic's command-line coding agent. Out of the box it talks
to Anthropic's API and uses Anthropic's models. Pointing it elsewhere is
possible because of two facts:

- OpenRouter is a gateway to hundreds of models from many providers, and it
  exposes an **Anthropic-compatible endpoint**
  (`https://openrouter.ai/api`). Anything that speaks the Anthropic API —
  Claude Code included — can be aimed at it.
- OpenRouter offers a selection of models priced at $0 (ids ending in
  `:free`, plus `openrouter/free`, a router that automatically picks free
  models). This makes it possible to use Claude Code without paying per
  token.

However, pointing Claude Code at OpenRouter is not just one environment
variable:

1. Claude Code chooses its models from a **set** of environment variables,
   one per internal "tier" (main model, opus tier, haiku tier, subagents,
   …). If some of them are left unset, the corresponding requests try to use
   model names that OpenRouter doesn't know.
2. Claude Code stores the API key from its Anthropic login as
   `primaryApiKey` inside `~/.claude.json` — and it **refuses to start** if
   a key is additionally supplied via the environment. Even if it didn't,
   leaving both in place would risk requests being billed to the wrong
   account.

`claude-or` solves both problems: it sets all the model variables to the
chosen OpenRouter model, points the endpoint at OpenRouter, and temporarily
removes the stored Anthropic key while the session runs. The key is put back
automatically when Claude Code exits, so plain `claude` works exactly as
before afterwards.

## Requirements

- Linux or macOS with `python3` (only the standard library is used)
- Claude Code installed and available as `claude` on the `PATH`
- An OpenRouter account and API key — a free account is enough for the $0
  models. Keys are created at *openrouter.ai → Settings → Keys*.

## Quick start

```sh
curl -fsSL https://raw.githubusercontent.com/bytegeist404/claude-or/main/install.sh | bash
```

This installs the script to `~/.local/share/claude-or`, puts a `claude-or`
symlink in `~/.local/bin`, and creates a settings file from a template. Then:

1. Create an API key on OpenRouter (*Settings → Keys*).
2. Enter it in `~/.config/claude-or/settings.json` (the
   `ANTHROPIC_AUTH_TOKEN` field).
3. Run `claude-or`.

Claude Code starts on the default model from the settings file
(`openrouter/free`, the free auto-router) and otherwise behaves like a normal
Claude Code session.

## Installation

### One-line install

```sh
curl -fsSL https://raw.githubusercontent.com/bytegeist404/claude-or/main/install.sh | bash
```

The installer downloads the latest version from GitHub, so it also serves as
the **update** command — it is idempotent and never overwrites the settings
file (which contains the API key). Options can be passed with `bash -s --`:

```sh
curl -fsSL .../install.sh | bash -s -- --bin ~/bin        # custom symlink dir
curl -fsSL .../install.sh | bash -s -- --uninstall        # remove again
```

| option | meaning | default |
|--------|---------|---------|
| `--dir DIR` | installation directory | `~/.local/share/claude-or` |
| `--bin DIR` | directory for the `claude-or` symlink | `~/.local/bin` |
| `--config DIR` | settings directory | `~/.config/claude-or` |
| `--uninstall` | remove installation (settings are kept) | |

The installer prints a note if the symlink directory is not on the `PATH` or
if the `claude` CLI is not installed yet.

### From a git checkout

```sh
git clone https://github.com/bytegeist404/claude-or
cd claude-or
bash install.sh     # same installer, uses the checked-out files
```

### Uninstalling

```sh
curl -fsSL .../install.sh | bash -s -- --uninstall
# or from a checkout:
bash install.sh --uninstall
```

This removes the installation directory and the symlink. The settings file is
deliberately kept, since it contains the API key; the output says where it
lives.

## Usage

```
claude-or [options] [--] [claude args...]
```

Everything after the first unrecognized option (or after `--`) is passed to
Claude Code unchanged, so Claude Code's own flags always work.

```sh
claude-or                            # default model from the settings file
claude-or -m gemma                   # alias (see -a)
claude-or -m google/gemma-4-31b-it:free
claude-or --opus ultra               # default model, but opus tier on "ultra"
claude-or -l qwen                    # list free models matching "qwen"
claude-or -l --all                   # include paid models
claude-or -a                         # show configured aliases
claude-or -n                         # dry run: print the env, don't start
claude-or -- --continue              # resume the last Claude Code session
claude-or -r                         # restore the Anthropic key after a crash
```

| flag | effect |
|------|--------|
| `-m, --model M` | use model `M` for every model tier |
| `--opus/--sonnet/--fable/--haiku/--fast/--subagent M` | override a single tier |
| `--set-default M` | write `M` into the settings file as the default, exit |
| `-l, --list [Q]` | list free, tool-capable models (optionally matching `Q`) |
| `--all` | with `--list`: include paid models |
| `-a, --aliases` | show the aliases from the settings file |
| `-r, --restore` | put `primaryApiKey` back into `~/.claude.json` |
| `--no-restore` | leave the key stripped after Claude Code exits |
| `-n, --dry-run` | print the environment that would be applied, don't start |
| `-h, --help` | help |

Two environment variables override the settings file: `CLAUDE_OR_MODEL`
(default model) and `CLAUDE_OR_SETTINGS` (settings file path).

## How it works

### Endpoint and authentication

Claude Code sends all of its requests to the URL in `ANTHROPIC_BASE_URL`,
authenticating with `ANTHROPIC_AUTH_TOKEN`. The settings file points both at
OpenRouter:

```json
"env": {
  "ANTHROPIC_BASE_URL": "https://openrouter.ai/api",
  "ANTHROPIC_AUTH_TOKEN": "sk-or-..."
}
```

Every key/value pair in the `env` block is passed to the Claude Code process
— and only to that process; nothing is exported into the calling shell. While
these variables are in effect, all traffic (main conversation, subagents,
background tasks) goes to OpenRouter.

### Model tiers

Claude Code reads several environment variables to decide which model handles
which kind of request. `claude-or` knows all of them:

| tier flag | environment variable | used for |
|-----------|----------------------|----------|
| `-m/--model` | `ANTHROPIC_MODEL` | the main model |
| `--opus` | `ANTHROPIC_DEFAULT_OPUS_MODEL` | requests for the opus tier |
| `--sonnet` | `ANTHROPIC_DEFAULT_SONNET_MODEL` | requests for the sonnet tier |
| `--fable` | `ANTHROPIC_DEFAULT_FABLE_MODEL` | requests for the fable tier |
| `--haiku` | `ANTHROPIC_DEFAULT_HAIKU_MODEL` | cheap/background tasks |
| `--fast` | `ANTHROPIC_DEFAULT_FAST_MODEL` | the fast tier |
| `--subagent` | `CLAUDE_CODE_SUBAGENT_MODEL` | spawned subagents |

`-m MODEL` fills **every** variable with `MODEL`; the per-tier flags override
individual ones afterwards. Setting all of them matters: a tier left at a
default Anthropic model name would produce requests for a model OpenRouter
cannot serve.

### The settings file

Looked up in this order:

1. `$CLAUDE_OR_SETTINGS` (explicit path)
2. `~/.config/claude-or/settings.json`
3. `<directory of the script>/settings.json`
4. `<directory of the script>/openrouter.settings.local.json` (legacy name)

Schema (see `openrouter.settings.json.example`):

```jsonc
{
  "default_model": "openrouter/free",          // used when -m is not given
  "aliases": { "free": "openrouter/free" },    // shorthand names for models
  "env": { ... }                               // passed to Claude Code verbatim
}
```

- **Aliases** can be used anywhere a model is expected (`claude-or -m gemma`).
  `-a` lists them; `*` marks the current default.
- **Default model precedence:** `-m` flag > `$CLAUDE_OR_MODEL` >
  `default_model` > `ANTHROPIC_MODEL` in the env block (old configs).
- `--set-default M` rewrites the settings file accordingly.

### What happens to the Anthropic key

`~/.claude.json` is Claude Code's own state file; the key from its Anthropic
login lives in its `primaryApiKey` field. Because Claude Code refuses to
start when a key is present there *and* supplied via the environment, the key
is moved aside for the duration of the session:

1. **Strip.** Read `~/.claude.json`, remove `primaryApiKey`, save it to
   `~/.claude.json.primaryApiKey.bak` (mode 600), and rewrite the file
   atomically (write to `.tmp`, then rename — never a half-written file).
2. **Run.** Start `claude` as a child process with the prepared environment.
3. **Restore.** After Claude Code exits — guaranteed by a `finally` block —
   the key is written back. The file is re-read first, so any changes Claude
   Code made to it during the session are preserved.

Edge cases this design covers:

- **Already stripped** (e.g. another `claude-or` session is running): the
  strip is skipped and the existing backup is not overwritten.
- **Concurrent sessions:** the first one to exit restores the key; later
  exits see it already in place and do nothing.
- **Ctrl-C:** the wrapper ignores `SIGINT`, so the keystroke reaches Claude
  Code directly and the wrapper survives to run the restore step.
- **`SIGTERM`:** forwarded to Claude Code; the restore still runs afterwards.
- **`kill -9` / power loss:** the key stays stripped. That is the safe
  direction — nothing can be billed to the Anthropic account — and plain
  `claude` will report a missing key until `claude-or -r` is run.
- **`--no-restore`:** the wrapper replaces itself with Claude Code
  (`os.execvpe`), so there is no restore step; `claude-or -r` is needed
  afterwards. Intended for scripting.

The key is only ever moved, never deleted.

### Context windows

Claude Code assumes a 200k-token context for models it doesn't know, which
would make it compact the conversation of a 1M-context model four times too
early. `claude-or` therefore looks up the model's real context window from
OpenRouter's model list and passes it as `CLAUDE_CODE_MAX_CONTEXT_TOKENS`.
The lookup is cached in
`$XDG_CACHE_HOME/claude-or/context-lengths.cache.json` (usually
`~/.cache/claude-or/`). If the settings file or the shell already sets
`CLAUDE_CODE_MAX_CONTEXT_TOKENS`, that value wins; if OpenRouter is
unreachable, Claude Code simply starts with its own default.

### Where state lives

| path | what it is |
|------|------------|
| `~/.claude.json` | Claude Code's state (temporarily without `primaryApiKey`) |
| `~/.claude.json.primaryApiKey.bak` | the stashed key while a session runs (mode 600) |
| `~/.config/claude-or/settings.json` | settings incl. the OpenRouter key (mode 600) |
| `~/.cache/claude-or/context-lengths.cache.json` | generated cache, safe to delete |
| `~/.local/share/claude-or` | default installation directory |
| `~/.local/bin/claude-or` | symlink to the script |

## Models and cost

- `openrouter/free` and any id ending in `:free` are priced at **$0**; they
  are rate-limited by OpenRouter (requests per day), not billed.
- `--list` shows free models *with tool support* only, because Claude Code
  cannot work with a model that cannot call tools. `--all` includes paid
  models.
- Passing a paid model to `-m` bills tokens against the OpenRouter account's
  credits — as does switching models mid-session via Claude Code's `/model`
  command. For a hard ceiling, set a spending limit on the key in the
  OpenRouter dashboard (*Settings → Keys*).
- While `claude-or` runs, requests cannot reach the Anthropic account: the
  endpoint and authentication are overridden, and the Anthropic key is out of
  the state file for the duration. There is also no hidden fallback — if
  OpenRouter returns an error, the request fails rather than going somewhere
  else.

## Troubleshooting

| symptom | cause / fix |
|---------|-------------|
| plain `claude` reports a missing API key | a crashed/killed `claude-or` left the key stripped → run `claude-or -r` |
| `no settings file found` | install, or copy `openrouter.settings.json.example` to `~/.config/claude-or/settings.json` |
| `claude not found on PATH` | install Claude Code, or fix the `PATH` |
| a model keeps failing | Claude Code needs tool calling; check the model appears in `claude-or -l` (`--all` includes paid ones) |
| context seems small / compacts early | pin `CLAUDE_CODE_MAX_CONTEXT_TOKENS` in the settings `env` block |
| free models refuse requests | OpenRouter's free-tier rate limit; wait or use a paid model |

## Repository layout

| file | purpose |
|------|---------|
| `claude-or` | the tool itself (single file, stdlib-only Python 3) |
| `install.sh` | installer/updater/uninstaller used by the one-liner above |
| `openrouter.settings.json.example` | settings template (copied on install) |
| `README.md` | this document |
| `LICENSE` | MIT license |

## License

MIT — see [LICENSE](LICENSE).
