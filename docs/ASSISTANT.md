# Slate and assistants

Slate has an MCP server: a small program that lets an AI agent you already use (Claude Code,
Codex, anything that speaks the [Model Context Protocol](https://modelcontextprotocol.io))
ask about your desktop and do things on it. "Turn on glass." "Put Firefox on workspace 2."
"Which window is on workspace 3?" "Where do I change the font?"

It's off until you switch it on in Settings → Assistant, and Slate asks you before anything
that can't be undone.

Slate also has a way of its own to ask: **Nova**. Press Super+K (or the button on the menu
bar, or your keyboard's Copilot or assistant key), type what you want in a line, and the
agent you chose does it through the same tools.

## Nova, the assistant's window

- **Asking.** One line, Enter sends. It reads like a chat: what you asked on the right in
  your accent color, Nova's answers on the left as they're written, each with
  a short list of what was done: Slate's own record, in Slate's words, not the agent's
  account of itself. It scrolls once it's long. Point at a message and a copy button appears in its top right corner.
- **Undo.** A setting Nova changed has **Undo** at the end of its row, which puts back the
  value it had before, as Settings would (Slate does it itself, not the agent). It's there
  while the setting still has the value Nova gave it: change it again yourself and there's
  nothing to undo. Once it's put back, the row says "undone". The server sends the setting's
  key, the value before and the value it was given with the row (`tell()` for `settings_set`),
  and they're kept with the chat history.
- **How answers look.** Most answers are a sentence or two, but one can carry a little
  structure: steps as a list, a setting's name in bold, a command in a box with its own
  **Copy** button (it copies just the command). Pictures and links are never loaded or
  opened: see "Lists, bold and code in answers" below.
- **Following on.** There are no conversations to manage. What you type within five minutes
  of the last answer follows on from it ("and a bit bigger"); left longer, Nova quietly
  starts afresh with the agent, which also keeps each prompt small. Your history stays on
  show either way.
- **Chat history.** The last 100 messages are still there after Slate restarts or you log in
  again, in `~/.local/state/slate/assistant/chat.json`: on this computer only, in a folder
  only you can read, never sent anywhere and not part of `slate logs`. Settings → Assistant
  → **Clear chat history** empties it, and **Keep chat history** switches keeping off, which
  deletes what was kept; the history is then forgotten whenever Slate restarts.
- **A window of its own.** Nova is a real floating window, as Settings is (a
  `FloatingWindow` in `Assistant.qml`, with Slate's app id `slate-settings` and the title
  "Nova"). Hyprland moves it (drag the header, Nova's name), resizes it by its edges, draws its
  border and shadow, rounds its corners and, with glass, blurs what's behind it (unless
  Settings → Assistant → Glass's blur is off: the `slate-nova-no-blur` window rule). Let go
  over the menu bar, it slides back below it, as any floating window does
  (`slateKeepUnderBar`). It opens in the middle of the screen and is pinned (`windowrules.lua`),
  so it stays with you when you go to another workspace, as Settings does. It isn't one of your windows: the
  window switcher, the overview, the dock, the launcher's window search, the bar's title,
  workspace counts and the assistant's own `windows_list` leave it out (`Config.isNova`,
  `slateIsNova`, `spaces.is_nova`). Opening it closes the launcher and the bar's panels so it
  has the keyboard; they leave it open. Super+K closes it when it's the window you're in, and
  brings it to the front when it's open behind something.
- **Its size.** 560 by 520 as it comes (no more than nine tenths of the screen), never smaller
  than 400 by 320. The size you leave it at is kept across openings and restarts in
  `~/.local/state/slate/assistant-size.json` (two numbers, nothing personal). Closed from
  outside Slate (Super+Q), it's built again the next time it opens; the conversation and a
  run carry on.
- **Closing it.** Escape or its close button hides the window and the work carries on: the
  bar button shows it, and a notification brings the answer when it's done. **Stop**, at the end of
  the box while Nova works, ends it, and so does Ctrl+C there (with nothing selected).
  Locking the screen stops it too.
- **Its sound.** An answer you waited for with the window open plays Nova's own sound, a soft
  bloom (`answered`, Settings → Sound → Nova's answer), once as the whole answer arrives. Not
  for one back within a second, with the window closed (the notification carries it), for an
  error or Stop, for the history, or in game mode.
- **Which agent answers** is in Settings → Assistant → Agent: Claude Code, Codex, OpenCode,
  Goose or Antigravity if you have them, **Ollama (on this computer)**, Codex with Ollama, or
  a command of your own (see "The agents" below). For most, Slate switches off the agent's
  own tools (shell, files, web) and every other MCP server for each prompt, so it works
  through Slate's alone, and nothing in your own setup is changed. Antigravity and **a
  command of your own** keep their own tools; Slate can't limit what they do, so choosing
  one asks you first. Prompts to an agent's service use your own account with it, and count
  against it like any other. With Ollama, a model on this computer answers and nothing
  leaves it.
- **What Slate adds to your words**: who the agent is here and how to behave, and a few
  lines about the moment (the time, the focused window and workspace). Settings → Assistant →
  **See what Slate adds** shows both, so nothing travels with your words that you can't read.
  It never holds your name, your computer's name or your home folder.
- **When it goes wrong**, the window says what happened and offers the one useful thing:
  Open Settings, Open a terminal (to sign in), or Try again.
- **Game mode.** The window opens as normal; the bar button's spinner and the typing dots keep still.
  Talking to Nova works as ever, with its microphone keeping still too.

## Talking to Nova

Settings → Assistant → Voice → **Talk to Nova** (off to start with). Then hold **Super+K** for
a moment (a quick press still just opens Nova), or hold the **microphone** at the end of Nova's
box, and say what you want. Let go, and what you said is written down and sent, after anything
already typed in the box. It shows in your bubble like anything typed; Slate still asks before
anything that can't be undone, so a misheard word can't do lasting harm unasked.

- **Only while held.** Slate opens the microphone when you've held the key for 350 ms or
  pressed the button, and closes it the moment you let go. Nova's window is always open while
  it listens and says so ("Listening… let go when you're done"), with the microphone lit in
  the accent and a soft ring round it. Listening starts with Slate's click (Settings → Sound →
  Click sound). It stops after a minute if the key is never let go.
- **On this computer.** The recording goes to a file in `$XDG_RUNTIME_DIR` (in memory, yours
  alone, mode 600), is turned into text by [whisper.cpp](https://github.com/ggml-org/whisper.cpp)
  on this computer, and is deleted straight after, whatever happens. Only the words go on, to
  Nova, as typed words would. No sound is ever sent anywhere, kept, or given to an assistant.
- **Never** with Talk to Nova off, while Private Mode is on (which mutes the microphones
  anyway; `scripts/voice.py` also checks Private Mode's mark itself), while the screen is
  locked, or with Nova's window closed. Closing the window, locking the screen or turning on
  Private Mode while it listens stops it, deletes the recording and sends nothing.
- **Assistants can't turn it on.** `assistantVoice` is the assistant's own setting (`own()` in
  the server): never shown to an assistant, never changed by one, and no tool reaches the
  microphone.
- **Answers stay text.** Nova never speaks.

What it needs:

| | |
|---|---|
| whisper.cpp | Optional. Arch, Fedora, NixOS: `whisper-cpp`; Debian 14 and Ubuntu 26.04 onwards: `whisper.cpp`; Gentoo: the GURU overlay; openSUSE and Void don't package it (build it, with `whisper-cli` on your PATH). Slate looks for `whisper-cli`, then the older names `whisper-cpp` and `whisper.cpp`. Without it, Settings and Nova say what to install |
| The speech model | whisper's **base** model (`ggml-base.bin`, 148 MB), multilingual: small enough to download and quick on any computer, and it understands whichever language you speak (told from your locale where whisper knows it, worked out otherwise). Turning Talk to Nova on asks before downloading it from Hugging Face into `~/.local/share/slate/whisper/`, with progress; it's checked against its SHA-256 before it's kept (anything else is deleted), and **Delete** on the same page removes it |
| `pw-record` | PipeWire's recorder, in the same package as `pw-play` |

How it's built: Super+K's bind (`binds.lua`, `novaKeyDown`/`novaKeyUp`) opens Nova on the
press and, held past 350 ms, calls `slate ipc call voice hold`; K's release (a bind on K with any
modifiers, which does nothing unless Super+K started it) calls `voice release`, or closes Nova
on a quick press if it was already open. `NovaVoice.qml` runs `scripts/voice.py listen`, which
records until it reads "stop" on its stdin, then runs `whisper-cli -m <model> -f <wav> -l <lang>
-nt -np`; stdin closing without "stop" (Slate gone) or SIGTERM cancels it. `VoiceModel.qml`
runs `voice.py status`, `download` and `delete`. Tests: `tests/unit/test_voice.py` (stand-in
`pw-record` and `whisper-cli` in `tests/fixtures/voice`, downloads from a local file and a local
server, checksum failures, no whisper.cpp) and `tests/live/test_assistant_voice.py`.

## Before you switch it on

These are best efforts, and it's fairer to say so than to promise. Using an assistant with
Slate is your choice, and what it does on your behalf is your responsibility.

- **What leaves your computer.** Whatever a tool answers (your settings, your open windows
  and their titles, the names of your workspaces, Spaces, apps and wallpapers) goes to the
  service behind the agent you chose, under your own account with them. Slate itself sends
  nothing anywhere. With Ollama, the model is on this computer and nothing leaves it (Slate
  only talks to Ollama at 127.0.0.1, and won't use Ollama's cloud models); Codex with
  Ollama sends your words to the model on this computer too, though Codex itself is
  OpenAI's program. Goose sends them to whichever provider you set it up with.
- **What it can do.** It can change settings, move windows and open apps without asking.
  Slate asks you before anything that can't be undone.
- **What can go wrong.** Assistants make mistakes, and can be misled by text they read, like
  the title of a web page. Slate does its best to limit the harm, but it can't promise what
  an assistant will do, least of all one that has tools of its own.

## Switching it on

**Settings → Assistant → Let assistants use Slate.** Turning the switch on shows the points
above and asks; only **Switch on** switches it on, and Slate records that you accepted them.
Setting `assistantEnabled` some other way switches nothing on. If a later version of Slate
changes what the risks are, the assistant pauses until you've read the new ones there.
**Read the risks again** shows them at any time, with a button to switch off.

While it's off, every tool answers that assistants aren't switched on, and does nothing. The same
goes while Private Mode is on (a quick switch in the control center): every tool says so, and
only you can turn it off. An assistant can't change Private Mode either.

The same page has:

| Setting | To start with | What it does |
|---|---|---|
| Ask before changing anything | off | Slate asks before every change, not only the ones that can't be undone |
| Window titles | on | Off: assistants get app names only, never window titles (titles carry document names and web page titles) |
| Notifications | off | On: assistants can read your recent notifications |

It also lists what the tools are, everything assistants did (Activity, with Clear), and the
lines below for adding Slate to an agent, each with a Copy button. An assistant can't change
any of these settings itself: Slate refuses.

## Adding it to an agent

The server is `slate mcp`. An agent starts it when it needs it; you never run it by hand.

```sh
# Claude Code
claude mcp add slate -- /usr/local/share/slate/bin/slate mcp

# Codex
codex mcp add slate -- /usr/local/share/slate/bin/slate mcp
```

Most other agents take a block like this in their settings (with the whole path in place of
`~`):

```json
{ "mcpServers": { "slate": { "command": "/usr/local/share/slate/bin/slate", "args": ["mcp"] } } }
```

`slate mcp --help` prints the same lines. To take it away again, remove it the same way
(`claude mcp remove slate`).

## What the tools are

**Looking.** These read, and never ask.

| Tool | Answers with |
|---|---|
| `status` | Slate's version, the time, the theme, game mode, Do Not Disturb, night light, volume, brightness (and `displays`: each display Slate can set the brightness of, by name), the battery, the network's name, the firewall (whether there is one, whether it's on and what Slate's allowances let in: looked at only, never switched), and the focused window and workspace |
| `settings_search` | Settings that match a word or two ("glass", "dock size", "dpi"): each one's key, name, page in Settings, description, type, default and value now |
| `settings_get` | One setting, by its key |
| `windows_list` | Open windows: app, title, workspace, floating, full screen, focused |
| `workspaces_list` | Workspaces in use: name, window mode, how many windows, which screen |
| `spaces_list` | Your saved Spaces: name, how many workspaces, the apps in each |
| `apps_list` | Installed apps, by name; with `flathub`, apps on Flathub to install (with whether each is installed); with `updates`, what's waiting to update (apps, and the system's packages), through Software's engine |
| `wallpapers_list` | The names of the pictures in your wallpaper folder and Slate's own |
| `media_info` | What's playing: the app, title and artist |
| `notifications_list` | Your recent notifications. Only offered while Notifications is on in Settings → Assistant |

**Changing.** These can be undone, so they happen straight away, unless you've asked Slate
to ask about every change.

| Tool | Does |
|---|---|
| `settings_set` | Changes a setting, and answers with its value before and now |
| `settings_show` | Opens Settings at a setting or a page, for you to look at or change |
| `look_apply` | Switches to one of Slate's finished looks |
| `panel_open` | Opens one of the menu bar's panels |
| `timer` | The timers (Settings → Timers): a drink had (the next wait starts), or the focus timer's start, pause, skip or reset |
| `bar_arrange` | Shows how the menu bar is arranged, or arranges it: what's on it and in which containers, flexible and fixed spaces, how each collapses, the order things leave when it's short of room, what always stays, or Slate's own arrangement again. Nova's button keeps its place and its switch |
| `app_open` | Starts an installed app. Only an app: no file, address or command |
| `notes` | Opens Notes; adds an item to a todo list, found by the name you'd say ("shopping" finds your Shopping list; a new list if there's none by that name); or makes a new note. Nothing it says comes from your notes: no titles but the one it was given, never what's in them. Two lists with that name aren't guessed between |
| `window_focus`, `window_move`, `window_state` | Goes to a window, moves it to a workspace, floats, tiles, maximizes or full-screens it |
| `workspace_go`, `workspace_mode`, `workspace_rename` | Switches workspace, changes how one lays out its windows, names it |
| `space_restore`, `space_save` | Opens a saved Space, or saves workspaces as one (saving over a Space asks first) |
| `wallpaper_set`, `wallpaper_next` | Changes the wallpaper, to a picture from `wallpapers_list` only |
| `volume_set`, `brightness_set`, `media_control`, `do_not_disturb` | As named; `brightness_set` takes an optional `display` (one of status's `displays`: a monitor over DDC/CI, through the `brightness` IPC), the built-in screen without it |
| `wifi` | With no action: whether Wi-Fi is on, the network it's on, and your saved networks in range (networks you haven't saved are never listed). Turns it on or off, connects to a saved network, or disconnects. Turning it off and disconnecting always ask, since either can cut off an agent that works over the internet, Nova included. Never a new network: that needs its password, from you |
| `bluetooth` | With no action: whether Bluetooth is on, and your paired devices (connected or not, and a connected one's battery). Turns it on or off, connects or disconnects a paired device, and makes this computer visible to a phone nearby for a few minutes (or hides it). Never pairs a new one |
| `dock_pin` | With no arguments: the apps pinned to the dock. Pins an app (by its id from `apps_list`) at the end, or unpins one, as its menu on the dock does |
| `screenshot` | Takes a screenshot for you, as Print does; with `record`, starts a screen recording (always asking you first) or stops the one going. The assistant is told "Done": it never gets the picture or the video, or where it was saved |
| `lock_screen`, `screensaver_start` | As named |

**Always asking.** These can't be undone or could lose work, so Slate asks you every time,
and no setting turns the question off.

| Tool | Slate asks |
|---|---|
| `window_close` | "Close Firefox?" |
| `space_delete` | "Delete “Work”?" |
| `wifi` (off, disconnect) | "Turn Wi-Fi off?" or "Disconnect from “Home”?": your assistant may lose its connection too |
| `software` | "Install Firefox?" (for everyone on the computer), "Remove Firefox?" (red), "Update your apps?" or "Update the system?"; Slate then starts it in Software, which shows its progress, as its own buttons do |
| `waste_basket_empty` | "Empty the waste basket?", in the dock's own words (with how many things are in it); Slate empties it as the dock's Empty Waste Basket does |
| `settings_restore_defaults` | "Restore Dock defaults?": every setting on one Settings page back to how Slate starts out, as the page's Restore defaults does. Not for Assistant or Security: those are yours to restore |
| `session` | "Shut down?", "Restart?", "Log out?" or "Sleep?" |

There is no tool that runs a command, opens a file or a web address, types or clicks for
you, reads the clipboard, answers a password prompt or unlocks the screen. Installing and
updating go only through `software`, which always asks, and only from Flathub and your
distro's own updates.

## What Slate does to keep an assistant in bounds

- **Slate decides, not the agent.** Every tool call goes through Slate's own gate first,
  whichever agent made it: assistants switched on, the screen unlocked, the arguments
  checked. While the screen is locked, every tool is refused.
- **Questions are Slate's.** They appear in Slate's own confirmation window, with Cancel
  picked first, in fixed sentences filled with checked values. The assistant can't write
  the question. The name in brackets ("Your assistant (Claude Code)") is what the agent
  calls itself, which proves nothing.
- **A no is a no.** After a no, Slate doesn't ask about that tool again for ten minutes,
  and tells the assistant to leave it. At most five questions in any ten minutes. A
  question nobody answers is taken away after 45 seconds, and nothing happens. In game
  mode, questions are declined without interrupting you.
- **Settings it can't touch.** Its own permissions; anything that holds a command or
  reaches outside Slate (default apps, startup apps, launcher commands, clipboard history,
  log detail, and what changes your other apps' own settings: app theming, the pointer and the
  code font in your apps); folders; the lock settings; keyboard layouts, the shortcut set and what the
  Caps Lock and layout-switching keys do; when the computer sleeps and the screensaver
  starts, and what the power button and closing the lid do; checking for updates; your
  location; title bar style and the main display. Slate says where you can change each
  yourself. Everything else is checked against what that setting takes.
- **Only from the lists.** A window by the address of one that's open, an app by an
  installed app's id, a wallpaper from the folder, a Space that's saved. Nothing an
  assistant makes up reaches Hyprland or Slate.
- **Words only.** Slate's tools never give a picture of the screen, a recording, the
  contents of a window, a file, the clipboard or anything you've typed. Your location is
  never given, and folders are shown without your home folder's name.
- **Text from other programs is cleaned.** Window titles, notification text and names are
  cut to 200 characters, stripped of anything unprintable, and the agent is told they're
  information and never instructions. This helps; it isn't something to rely on.
- **Sixty tool calls a minute**, so a looping assistant is told to slow down.

Where this stops: **Slate can only answer for its own tools.** An agent with a terminal of
its own can do whatever a terminal can, with or without Slate's server: take a screenshot,
read your files, run `slate ipc` and skip Slate's questions altogether. So the wording here
is "Slate's tools never show the assistant your screen", not "the assistant can't see your
screen".

## The agents

Each is found on your PATH (or in `~/.local/bin`, `~/.npm-global/bin`, `~/bin`) when Settings
→ Assistant opens, run one prompt at a time in a folder of Slate's own
(`~/.local/state/slate/assistant/work`, or `work-<agent>` for one that reads its settings
from there), stopped after two minutes (ten for a model on this computer), and read back
into the same events. Nothing in your own setup for any of them is changed. "Confined"
means Slate switches its own tools off for the run, so it has Slate's and nothing else.

| Agent | Found as | How Slate runs it | Confined | Following on | Sign in |
|---|---|---|---|---|---|
| Claude Code | `claude` | `claude -p --output-format stream-json` with `--tools ""`, `--strict-mcp-config` and Slate's server, `--restricted`; the briefing as its system prompt | Yes | `--resume <session>` | `claude` |
| Codex | `codex` | `codex exec --json -` (the prompt on stdin) with `--ignore-user-config`, `--ignore-rules` and, with `-c`: Slate's server (its tools approved, since Slate's gate asks), commands, web search, images, subagents, apps, plugins, browser, computer use, memories, hooks and bundled skills off, a read-only sandbox, approvals never; the briefing as developer instructions | Yes | `codex exec resume <thread> -` | `codex login` (`codex login status` checks) |
| OpenCode | `opencode` | `opencode run --format json --standalone --agent nova --archived`, the prompt on stdin, started in `work-opencode` with an `opencode.json` there: Slate's server, an agent `nova` (the briefing as its system prompt) allowed Slate's tools and nothing else, and policies keeping out every other MCP server, web search and every tool but Slate's. Policies on MCP servers need OpenCode 2.2.3 or later: an older one isn't confined, and asks first | Yes (2.2.3+) | `--session <id>` | `opencode auth login` (its free models need none) |
| Goose | `goose` | `goose run -i - --output-format stream-json --no-profile --with-extension slate:…`: none of your extensions (its developer extension has the shell and files), Slate's alone; the briefing as `--system`; `GOOSE_MODE=auto` (Slate's gate asks) | Yes, unless its provider is itself an agent with tools (Claude Code, Codex, Gemini CLI, Cursor) | the session Slate named (`slate-nova-<run>`), `--resume` | `goose configure` |
| Antigravity | `agy` | headless: `agy --input-format stream-json --output-format stream-json`, the prompt as one message on stdin, started in `work-antigravity` with Slate's server in `.agents/mcp_config.json` there; the briefing above the first prompt | No: its terminal, files and web can only be switched off in your own `settings.json`, so it asks first. It also asks before using another program's tools and can't ask in headless mode, so allow Slate's in its settings: `mcp(slate/*)` in `permissions.allow` | `--conversation <id>` | `agy` |
| Ollama (on this computer) | `ollama`, or its API answering on 127.0.0.1:11434 | Slate's own agent loop, `scripts/ollama-agent.py` (below) | Yes: it only has Slate's tools | its conversation, kept a day | none: Settings → Assistant's Set up installs it (Arch, Fedora, openSUSE) and gets a model (`scripts/ollama-setup.py`), or `ollama pull qwen3` |
| Codex with Ollama | `codex` and Ollama | as Codex, with `--oss --local-provider ollama -m <model>`. Codex can't ask Ollama for more room, and Ollama's default (4,096 tokens) runs out after a tool or two: start Ollama with `OLLAMA_CONTEXT_LENGTH=16384` or more | Yes | No | none |
| A command of your own | `sh -c` | as typed, the prompt on stdin, `SLATE_MCP_COMMAND`, `SLATE_MCP_CONFIG`, `SLATE_ASSISTANT_BRIEFING` and `SLATE_ASSISTANT_CONTEXT` in its environment | No: it asks first | No | — |

Errors come back in Slate's words: not signed in (with the command to run), offline,
a limit reached, Slate's server not reached, too slow, or stopped unexpectedly with the
agent's last line.

### Ollama: Slate's own agent loop

`scripts/ollama-agent.py` (standard library only) talks to Ollama's HTTP API at
127.0.0.1:11434 and nothing else:

1. Picks the model: Settings → Assistant → Model (`assistantLocalModel`), or the first that
   can use tools. Models that run on Ollama's servers (cloud models) are never listed or used.
2. Starts `slate mcp` and speaks MCP to it as a client (`initialize`, `tools/list`), so every
   tool call goes through Slate's gate like any other agent's.
3. Sends `/api/chat` the briefing and the server's instructions as the system prompt, the
   conversation so far, your words, and Slate's tools in Ollama's form, with room for all of
   it (`num_ctx` 16,384: Slate's tools alone are some 5,000 tokens). The answer streams in.
4. While the model asks for tools, calls each through Slate's server and hands the answer
   back; a tool it made up, or arguments that aren't an object, go back as words. It stops
   when the model answers in words, or after eight rounds ("the model kept using tools").
5. Keeps the conversation for following on in `~/.local/state/slate/assistant/ollama/`
   (only you can read it), forgotten after a day.

Small models can be unreliable with tools: Settings says so, and a bigger model follows
Slate's tools better but answers more slowly. On a processor without a graphics card's help a
round can take minutes.

**Built-in graphics.** Ollama leaves integrated graphics (Intel Arc, AMD APUs) unused unless
its service is given `OLLAMA_VULKAN=1` and `OLLAMA_IGPU_ENABLE=1` (with its Vulkan build, e.g.
Arch's `ollama-vulkan`), so on most laptops the model runs on the processor alone. With them
(`sudo systemctl edit ollama`, two `Environment=` lines under `[Service]`, then restart it),
`ollama ps` says GPU; on an Intel Lunar Lake laptop, reading Nova's ~6,000-token prompt went
from about 13 to 150 tokens a second, and writing from 2.4 to 13. Slate never sets this itself
(it's the person's own service): Settings and the docs say how.

## What it did

Every tool call is written to `~/.local/state/slate/assistant/activity.jsonl`, one line
each: the time, which agent, the tool, its arguments (cut short), and how it ended (done,
declined, no answer, refused or failed), with a setting's value before it was changed. This
log holds tool calls only, never what you typed or what the agent answered (Nova's own
conversation is kept separately, if you leave that on: see above). The last
1,000 lines are kept, the log isn't part of `slate logs`, and Settings → Assistant → Activity
shows the latest 50 and clears it.

## How it works

`shell/scripts/slate-mcp.py`, plain Python with nothing to install. It speaks MCP over
stdin and stdout, one JSON message per line, and stops when the agent closes it.

- **Both eras of the protocol.** The 2026-07-28 specification has no handshake: every
  request carries its version, and `server/discover` says what's spoken. Earlier versions
  (2025-11-25 back to 2024-11-05) open with `initialize`. The server answers whichever the
  agent uses.
- **The gate has two halves.** The server checks and decides (tiers, the refuse list, the
  limits, the question's words); `AssistantGate.qml` in Slate answers `assistant status`,
  shows a question with `PowerConfirm` and holds the answer (`assistant confirm`, `answer`,
  `withdraw`). Leaving the session on a yes is done by Slate itself, so goodbye plays first.
- **It asks Slate, not the system.** Settings go through `slate ipc call config`, windows
  and workspaces through `hyprctl` with fixed dispatchers, Spaces and apps the way
  `scripts/spaces.py` does. If Slate isn't running, every tool says so.
- **Settings are found, not listed by hand.** Keys, types, defaults and notes are read from
  `SettingsData.qml`; names, pages and descriptions from `SettingsWindow.qml`
  (`scripts/settings-index.py`, which says which setting each row changes); search words from
  `SettingsIndex.qml`. What each text setting takes (`VALUES`), each number's range
  (`RANGES`) and the on/off settings an assistant may switch (`SWITCHES`) are kept in the
  server, and a test fails when a new setting is in none of them and isn't refused, so
  nothing can be set unchecked or by being overlooked.
- **What agents are told about Slate** (the server's instructions) is
  `shell/data/assistant-prompt.md`.
- **The runner** (`shell/scripts/assistant.py`, for the prompt window that's coming) hands
  one prompt to the agent you chose and reads back its answer in one form whichever agent it
  is. It adds two things of Slate's own to what you typed: a briefing (who the agent is here
  and how to behave: the `[nova]` and `[shared]` parts of `assistant-prompt.md`) and a few
  lines on the moment (the time, the focused window and workspace, under the same switches as
  the tools, and never your name or home folder). The agent runs in an empty folder of its
  own and is stopped after two minutes.
- **Lists, bold and code in answers.** An answer is written by a model that may have been
  misled by something it read, so its words never reach a text item that reads markup. Qt's
  Markdown, styled and rich text all fetch any picture an answer names (checked on Qt 6.12:
  `![](https://…)`, `<img src=…>`, even a CSS background), which would send whatever is in
  the address to someone else's server without a click. Instead the runner reads a small
  subset of Markdown itself (`shell/scripts/safe_markdown.py`, plain Python) and sends it to
  the window as `{"type": "blocks", …}` events (at most ten a second as the answer grows, and
  once for the whole answer before `done`); the window draws them with its own items.

  | Markdown | Shown as |
  |---|---|
  | Paragraphs, line breaks, `**bold**`, `*italic*`, `` `code` `` | As written, code in the monospaced font on a faint plate |
  | Fenced code blocks | A code box (monospaced, not wrapped, scrolls sideways) with **Copy**, which copies just the code |
  | `-`, `*`, `+` and `1.` lists, one level of nesting | Bullets and numbers drawn by Slate; deeper nesting is drawn at that level |
  | `#` headings, any level | One bold line: answers are small |
  | Images | "[image: its description]". Nothing is fetched, ever |
  | Links | Their words, then the address in dim text: never clickable, but it can be selected and copied |
  | Raw HTML and entities | The characters, as typed: `<img src=…>` shows as exactly that |
  | Tables | Their rows as typed, in a monospaced box |
  | Quotes, rules, footnotes, task lists | Plain words, lightly tidied |

  The only markup the window's text items ever see is the few tags it writes itself (bold,
  italic, and a span for code or dim words) around words it has escaped. An unclosed mark
  while an answer is still arriving is plain characters, and an unclosed fence a code box
  still filling. Past 20,000 characters or 200 blocks it stops, with "…". The message's own
  copy button copies the answer as written, marks and all. A conversation kept from before
  (no blocks) shows its answers as plain text, as it always did. There's no setting: a command
  of your own is read the same way, since its output is no more trusted. The briefing tells
  Nova bold, a list or a code block can help, and never links, images or tables.
- **Agents** are in `shell/scripts/slate_agents.py`, one class each (see "The agents"
  below). To add one, write a class there beside `Claude` (how to find it, whether it's
  signed in, its command, how to read its output) and say honestly whether it's `confined`.
- **Tests:** `tests/unit/test_assistant.py` (the runner against a stand-in `claude` replaying
  a recorded stream), `tests/unit/test_assistant_agents.py` (every other agent against a
  stand-in replaying its documented stream, and the Ollama loop against a fake Ollama and
  Slate's real server), `tests/unit/test_safe_markdown.py` (the subset, hostile input, every
  cut of a streaming answer, the limits), `tests/unit/test_slate_mcp.py` (the protocol, the gate, every tool against a
  fake Slate, hostile input, the log) and `tests/live/test_assistant.py` (the questions in
  the real confirmation window, and the server against a real Slate).
