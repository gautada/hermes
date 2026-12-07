# SKIN.md — Hermes Agent Skin Customization

How to give a gautada Hermes agent its own identity in the TUI, CLI, and
desktop app. One YAML file controls the title banner, hero art, response
labels, spinner, and full color palette across every surface.

## Quick start

1. Create an `agent-skin.yaml` in the agent's container repo (e.g.
   `gautada/rennakatomi`, `gautada/moira`).
2. In the Containerfile, COPY it into the image's skins directory:

       ARG USER=ren
       COPY --chown=${USER}:${USER} agent-skin.yaml \
            /home/${USER}/.hermes/skins/<skin-name>.yaml

3. Set the skin as default in the agent's hermes `config.yaml` (on the
   PVC or via a bootstrap hook):

       hermes config set display.skin <skin-name>

   Or pre-seed `config.yaml` in the image with `display.skin: <skin-name>`.

The gateway's skin watcher picks up changes live — no restart needed for
tweaks pushed to the PVC copy.

## Skin file anatomy

    name: blue-infra                          # lowercase, hyphen-safe
    description: Cool blues — agent identity  # one-liner shown in /skin list

    colors:
      background: "#0a1628"       # app background (TUI + GUI)
      ui_accent: "#5b9bf5"        # headings, links, chevrons
      banner_accent: "#5b9bf5"    # banner accent color
      ui_tool: "#3dc9f0"          # tool-call marker (the dot/spinner)
      ui_thinking: "#6a7fa8"      # reasoning text
      banner_title: "#a0d2ff"     # heading / primary text
      banner_text: "#d0dff0"      # body text
      ui_text: "#d0dff0"          # user messages
      ui_primary: "#a0d2ff"       # primary labels
      ui_label: "#8baac8"         # secondary labels
      banner_dim: "#4a6a8a"       # muted / secondary
      banner_border: "#1e3554"    # borders
      ui_border: "#1e3554"        # borders
      ui_ok: "#4ae0a0"            # success (keep recognizably green)
      ui_warn: "#f0c050"          # warning (keep recognizably amber)
      ui_error: "#f06070"         # error (keep recognizably red)
      prompt: "#5b9bf5"           # prompt symbol color
      input_rule: "#3d7ad0"       # input separator line
      response_border: "#3dc9f0"  # response frame border
      status_bar_bg: "#061020"    # status bar background
      status_bar_text: "#d0dff0"  # status bar text
      status_bar_good: "#4ae0a0"  # status bar healthy
      status_bar_warn: "#f0c050"  # status bar warning
      status_bar_critical: "#f06070"  # status bar critical
      session_label: "#a0d2ff"    # session label color
      session_border: "#1e3554"   # session border
      diff_added: "#4ae0a0"       # diff added line
      diff_removed: "#f06070"     # diff removed line
      diff_added_word: "#60f0b0"  # diff added word highlight
      diff_removed_word: "#ff8090" # diff removed word highlight
      syntax_string: "#7ec8e3"    # code syntax: strings
      syntax_number: "#a0d2ff"    # code syntax: numbers
      syntax_keyword: "#5b9bf5"   # code syntax: keywords
      syntax_comment: "#4a6a8a"   # code syntax: comments
      completion_menu_bg: "#0e1e38"        # autocomplete menu bg
      completion_menu_current_bg: "#1e3554" # autocomplete selected bg

    # Custom spinner (optional — omit to keep defaults)
    spinner:
      waiting_faces: ["(⚙)", "(▶)", "(⟳)"]
      thinking_faces: ["(⚙)", "(◈)", "(⟳)"]
      thinking_verbs:
        - "scanning nodes"
        - "tracing routes"
        - "resolving state"
      wings:
        - ["◇", "◇"]
        - ["⟨", "⟩"]

    # Branding — this is the identity section
    branding:
      agent_name: "Ren Nakatomi"               # shown in welcome box, status bar
      welcome: "Ren Nakatomi online."           # welcome message
      goodbye: "Ren out. ◇"                     # exit message
      response_label: " ◇ Ren "                 # label on every response (replaces " ☤ Hermes ")
      prompt_symbol: "❯"                        # input prompt character
      help_header: "(◇) Available Commands"     # /help header

    tool_prefix: "┊"     # prefix on tool-call output lines

    # Title banner — Rich-markup ASCII art replacing the HERMES AGENT block letters.
    # Use [bold #hex]...[/] or [#hex]...[/] Rich tags for color.
    # Generate block letters at https://patorjk.com/software/taag/ (font: ANSI Shadow)
    banner_logo: "[bold #5b9bf5]██████╗ ███████╗███╗   ██╗[/]\n..."

    # Hero art — Rich-markup braille/ASCII art replacing the caduceus.
    # Keep it roughly 14-16 lines tall and 30-40 braille chars wide.
    banner_hero: "[#5b9bf5]⠀⠀⠀⠀art here⠀⠀⠀⠀[/]\n..."

## Key branding fields

| Field | What it controls | Default |
|-------|-----------------|---------|
| `agent_name` | Welcome box title, status bar, anywhere "Hermes Agent" appears | "Hermes Agent" |
| `response_label` | The label on every assistant response (e.g. " ☤ Hermes ") | " ☤ Hermes " |
| `prompt_symbol` | The character at the input prompt | "❯" |
| `welcome` | The greeting shown at session start | "Welcome to Hermes Agent!..." |
| `goodbye` | The message shown on /exit | "Goodbye! ☤" |
| `help_header` | The header above /help output | "(^_^)? Available Commands" |
| `banner_logo` | ASCII art title banner (Rich markup) | "HERMES AGENT" block letters |
| `banner_hero` | ASCII art beside the tools/skills panel (Rich markup) | Caduceus (☤) braille art |

## Design guidelines

- Pick a `background` first, then an `ui_accent` with good contrast
  (~4.5:1 WCAG AA) so labels stay legible.
- Keep `ui_ok`/`ui_warn`/`ui_error` recognizably green/amber/red —
  don't theme them into ambiguity.
- Use `#rrggbb` hex only — shorthand `#rgb` and named colors don't
  parse on every surface.
- Choose a `name` that doesn't collide with built-in skins: `mono`,
  `slate`, `cyberpunk`, `nous`, `midnight`, `ember`, `ares`,
  `poseidon`, `sisyphus`, `charizard`, `daylight` are taken.
- The `banner_logo` should be 6 lines of block letters (ANSI Shadow
  font works well). Use gradient colors from dark to light for depth.
- The `banner_hero` should be ~14 lines of braille art. Pick imagery
  that reflects the agent's role, not generic symbols.
- The `response_label` appears on every single response — keep it
  short (< 12 chars including the symbol).

## Containerfile integration

In the agent's Containerfile, after the USER section and before the
final WORKDIR:

    # ╭――――――――――――――――――――╮
    # │ SKIN               │
    # ╰――――――――――――――――――――╯
    RUN mkdir -p /home/${USER}/.hermes/skins
    COPY --chown=${USER}:${USER} agent-skin.yaml \
         /home/${USER}/.hermes/skins/<skin-name>.yaml

The skin file is then baked into the image. On first run, set it active:

    hermes config set display.skin <skin-name>

Or have the agent's bootstrap hook do it. Once set, the config persists
on the PVC and survives image upgrades.

## Iterating on a skin

For live iteration without rebuilds:

- Edit the PVC copy directly: `~/.hermes/skins/<name>.yaml`
- Use `hermes skin set <key> <hex>` to tweak one color at a time
- Changes repaint within ~1 second across all surfaces

Once satisfied, copy the final version back to the repo as
`agent-skin.yaml` and rebuild the image.

## Per-agent examples

| Agent | Repo | Skin name | Symbol | Accent |
|-------|------|-----------|--------|--------|
| Ren Nakatomi | gautada/rennakatomi | blue-infra | ◇ | #5b9bf5 (cool blue) |

Add your agent to this table when creating a new skin.
