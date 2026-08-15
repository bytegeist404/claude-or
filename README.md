# claude-or

Run [Claude Code](https://docs.claude.com/en/docs/claude-code) against
[OpenRouter](https://openrouter.ai) — any model OpenRouter serves, including
the completely free ones.

Claude Code normally talks to Anthropic's API with an Anthropic account.
OpenRouter exposes an **Anthropic-compatible endpoint**
(`https://openrouter.ai/api`), so Claude Code can be pointed at it with a few
environment variables. Two things make that awkward in practice, and
`claude-or` handles both:

1. Claude Code picks its model from a whole *set* of environment variables
   (one per internal tier: main model, opus, sonnet, haiku, subagents, …).
   They all need to be aimed at your OpenRouter model.
2. Claude Code **refuses to start** when it finds an API key in both its
   login state (`primaryApiKey` in `~/.claude.json`) and the
   environment/settings. You also don't want any request accidentally billed
   to your Anthropic account while you think you're on OpenRouter.

`claude-or` sets all the env vars **for the claude process only** (nothing is
exported into your shell) and temporarily removes `primaryApiKey` from
`~/.claude.json` while claude runs — putting it back automatically when claude
exits.

```
claude-or                  # default model from the settings file
claude-or -m vendor/model  # any OpenRouter model id
claude-or -l               # list free models that work with Claude Code
```

---

## How it works

This section is the "what was I thinking" documentation. Read it if you
haven't touched the tool in a while.

### The model env vars

Claude Code reads several environment variables to decide which model to use
for different kinds of requests. `claude-or` knows all of them:

| tier flag   | environment variable               | used for                                  |
|-------------|------------------------------------|-------------------------------------------|
| `-m`/`--model` | `ANTHROPIC_MODEL`               | the main model                            |
| `--opus`    | `ANTHROPIC_DEFAULT_OPUS_MODEL`     | when the opus tier is requested           |
| `--sonnet`  | `ANTHROPIC_DEFAULT_SONNET_MODEL`   | when the sonnet tier is requested         |
| `--fable`   | `ANTHROPIC_DEFAULT_FABLE_MODEL`    | when the fable tier is requested          |
| `--haiku`   | `ANTHROPIC_DEFAULT_HAIKU_MODEL`    | background/cheap tasks                    |
| `--fast`    | `ANTHROPIC_DEFAULT_FAST_MODEL`     | fast tier                                 |
| `--subagent`| `CLAUDE_CODE_SUBAGENT_MODEL`       | spawned subagents                         |

`-m/--model MODEL` fills **every** variable with `MODEL`; the per-tier flags
override individual ones afterwards. This matters for cost: if you forget a
tier, requests for that tier go to OpenRouter under a model name it may not
know (they fail rather than silently cost money — but the session misbehaves).

Additionally, every key/value pair in the settings file's `"env"` block is
passed through. That's where the routing itself happens:

```json
"env": {
  "ANTHROPIC_BASE_URL": "https://openrouter.ai/api",
  "ANTHROPIC_AUTH_TOKEN": "sk-or-..."
}
```

With `ANTHROPIC_BASE_URL` set, *every* request (main loop, subagents,
background tasks) goes to OpenRouter — never to Anthropic.

### The `primaryApiKey` strip/restore (the delicate part)

`~/.claude.json` is Claude Code's own state file. If it contains
`primaryApiKey` while an env/settings key is also present, Claude Code refuses
to start. So the lifecycle is:

1. **Strip.** Read `~/.claude.json`, pop `primaryApiKey`, save it to
   `~/.claude.json.primaryApiKey.bak` (mode 600), and rewrite `.claude.json`
   atomically (write a `.tmp`, then `os.replace` — never a half-written file).
2. **Run.** Start `claude` as a child process with the prepared environment.
3. **Restore.** In a `finally` block after claude exits, read the backup and
   put the key back into `~/.claude.json` (which is re-read first, so changes
   claude made to the file during the session are preserved).

Edge cases that are handled:

- **Already stripped** (e.g. another `claude-or` session is running): the
  strip is skipped and the existing backup is *not* clobbered.
- **Concurrent sessions:** the first session to exit restores the key; later
  exits see it's already in place and do nothing.
- **Ctrl-C:** the wrapper ignores `SIGINT` (the keystroke reaches claude
  directly, same process group — if the wrapper died on it, the restore would
  be skipped). `SIGTERM` is forwarded to claude as `terminate()`, and the
  restore still runs in the `finally`.
- **`kill -9` / power loss:** the key stays stripped. That's the safe
  direction (nothing can be billed to Anthropic); plain `claude` will complain
  about a missing key until you run `claude-or -r` (`--restore`).
- **`--no-restore`:** skips the wrapper entirely via `os.execvpe` (claude
  replaces the script, no restore step). For scripting; requires a manual
  `claude-or -r` afterwards.

The key is never deleted, only moved aside — so after `claude-or` exits,
plain `claude` with your Anthropic login works exactly as before.

### Settings file

Looked up in this order:

1. `$CLAUDE_OR_SETTINGS` (explicit path)
2. `~/.config/claude-or/settings.json`
3. `<dir of the script>/settings.json`
4. `<dir of the script>/openrouter.settings.local.json` (legacy name)

Schema (see `openrouter.settings.json.example`):

```jsonc
{
  "default_model": "openrouter/free",   // used when no -m is given
  "aliases": { "free": "openrouter/free", ... },  // shorthand names
  "env": { ... }                        // passed to claude verbatim
}
```

- **`aliases`** can be used anywhere a model is expected:
  `claude-or -m gemma`. `-a/--aliases` lists them (`*` marks the default).
- **`default_model`** precedence: `$CLAUDE_OR_MODEL` env var > `--model`
  flag > `default_model` > `ANTHROPIC_MODEL` in the env block (old configs).
- `--set-default M` rewrites the settings file (and removes any legacy
  per-tier model pins from the env block, which would otherwise shadow it).

### Context windows

Claude Code assumes a 200k context for models it doesn't know, which would
auto-compact a 1M-context model four times too early. So `claude-or` looks up
the model's real window from OpenRouter's model list and exports it as
`CLAUDE_CODE_MAX_CONTEXT_TOKENS`. The lookup is cached in
`$XDG_CACHE_HOME/claude-or/context-lengths.cache.json` (usually
`~/.cache/claude-or/`); every `--list` refreshes the cache. If neither
config nor shell pins `CLAUDE_CODE_MAX_CONTEXT_TOKENS`, it's guessed this way;
if OpenRouter is unreachable, claude just starts with its default.

### What lives where

| path                                        | what it is                                   |
|---------------------------------------------|----------------------------------------------|
| `~/.claude.json`                            | Claude Code's state (temporarily without `primaryApiKey`) |
| `~/.claude.json.primaryApiKey.bak`          | the stashed key while a session runs (mode 600) |
| `~/.config/claude-or/settings.json`         | your settings (API key inside — keep it 600) |
| `~/.cache/claude-or/context-lengths.cache.json` | generated cache, safe to delete          |
| `~/.local/bin/claude-or`                    | recommended symlink to the script            |

---

## Install

Requires: `python3` (standard library only), Claude Code on `PATH`, and an
OpenRouter API key (free account is enough for free models).

```sh
git clone <this repo> claude-or
cd claude-or

mkdir -p ~/.config/claude-or
cp openrouter.settings.json.example ~/.config/claude-or/settings.json
chmod 600 ~/.config/claude-or/settings.json
$EDITOR ~/.config/claude-or/settings.json   # enter your sk-or-... key

ln -s "$PWD/claude-or" ~/.local/bin/claude-or   # make sure ~/.local/bin is on PATH
```

Check it without starting claude:

```sh
claude-or -n        # dry run: prints the env that would be applied
claude-or -l        # list free, tool-capable models
```

## Usage

```
claude-or [options] [--] [claude args...]
```

Everything after the first unknown flag (or after `--`) is passed to claude
verbatim, so `claude-or --model gemma --continue` or
`claude-or -- --dangerously-skip-permissions` both work.

| flag | effect |
|------|--------|
| `-m, --model M` | use `M` for every model tier |
| `--opus/--sonnet/--haiku/--fast/--subagent M` | override a single tier |
| `--set-default M` | write `M` into the settings file as the default, exit |
| `-l, --list [Q]` | list free, tool-capable models (optionally matching `Q`) |
| `--all` | with `--list`: include paid models |
| `-a, --aliases` | show aliases from the settings file |
| `-r, --restore` | put `primaryApiKey` back into `~/.claude.json` |
| `--no-restore` | leave the key stripped after claude exits |
| `-n, --dry-run` | print the env that would be applied, don't run claude |
| `-h, --help` | help |

Environment overrides: `CLAUDE_OR_MODEL` (default model),
`CLAUDE_OR_SETTINGS` (settings file path).

## Free vs. paid — where money moves

- The default, `openrouter/free`, is OpenRouter's **free auto-router**: it
  only routes to `$0`-priced models. Every alias in the example config ends
  in `:free` and costs nothing.
- Free models are rate-limited by OpenRouter (requests per day), not billed.
- Anything passed to `-m` that is *not* free is billed per token against your
  OpenRouter credits. That includes switching models mid-session via Claude
  Code's `/model` command. If you want a hard ceiling, set a **spend limit**
  on the key in the OpenRouter dashboard (Settings → Keys).
- While `claude-or` runs, requests cannot reach your Anthropic account:
  `ANTHROPIC_BASE_URL`/`ANTHROPIC_AUTH_TOKEN` override the endpoint, and the
  Anthropic key is out of the file for the duration. There is no automatic
  fallback to Anthropic if OpenRouter errors — requests just fail.

## Troubleshooting

| symptom | cause / fix |
|---------|-------------|
| plain `claude` says it has no API key | a crashed/killed `claude-or` left the key stripped → `claude-or -r` |
| `no settings file found` | copy `openrouter.settings.json.example` to `~/.config/claude-or/settings.json` |
| `claude not found on PATH` | install Claude Code, or fix your `PATH` |
| model keeps erroring | Claude Code needs tool calling; check the model appears in `claude-or -l` (`--all` shows paid ones) |
| context seems small / compacts early | pin `CLAUDE_CODE_MAX_CONTEXT_TOKENS` in the settings `env` block |

## Files

| file | purpose |
|------|---------|
| `claude-or` | the tool (single-file, stdlib-only Python 3) |
| `openrouter.settings.json.example` | settings template (copy & add your key) |
| `LICENSE` | MIT |

## License

MIT — see [LICENSE](LICENSE).
