# Changelog

User-visible changes, newest first. The current version lives in `project.yml`.

## 0.24.0 — Fuzzy critter avatars

- **Fuzzy critter avatars.** Bots wear one of sixteen cut-out critters in place of the coloured shapes with a visor. Choose one in a bot's settings, or upload your own picture as before. The six shapes are gone.

## 0.23.0 — Update downloads, Local MLX unload

- **Download updates from the app.** When a newer version exists, *Download* saves the disk image to your Downloads folder, checks it against GitHub's checksum and opens it; you drag the app to Applications yourself. The *up to date* message now has an *Open Release Page* button too. *Settings → General → Updates* has the same check and a link to the release page.
- **Unload a Local MLX model.** The Local MLX panel and the menu bar show the model held in memory, with an Unload button. If a reply is being generated, it unloads when the reply finishes.
- **Local vision models can see the screen.** LM Studio and Ollama are asked whether a model reads images, instead of guessing from its name.
- **Takeover no longer stays locked** when a request is never accepted.
- **Bots can open images with `read_file`** and find `inbox/` attachments.
- **Bots can switch tools and skills on or off** with `config_manage`, after you approve each change.
- **MCP server crashes keep their error message** instead of showing only the exit code.

## 0.22.0 — Whisper dictation

- **Dictate with Whisper.** An optional on-device engine for the chat microphone button. Turn it on and download a model under Settings → Voice → Dictation. Audio stays on this Mac. Voice calls, hands-free and meetings still use Apple recognition.
- **The microphone no longer crashes the app** when macOS answers a permission request or delivers audio.
- **Voice calls wait for ElevenLabs.** A call no longer starts listening while a reply is still downloading.

## 0.21.0 — Better computer use, reasoning effort

- **Computer use is more reliable.** Key presses and typing are fixed, drag and zoom are new, and a bot can no longer act on GrizzyBot's own window.
- **Reasoning effort per bot.** Choose Default, Low, Medium or High under Models in a bot's settings. It applies to Claude 4.6 and later on the Anthropic provider.
- **Current Claude models** are listed for the Anthropic provider: Sonnet 5.5, Opus 5.5, Haiku 5.5 and Fable 5.2.
- **Long command output keeps its end.** Errors and test summaries are no longer cut off; the middle is left out instead.

## 0.20.0 — Mac apps, listening to calls, typed workflows

- **Listen to a call: `/meeting join <link>`.** After a consent prompt, GrizzyBot opens the Meet, Teams, Zoom or Jitsi link on this Mac and transcribes your microphone and the call's audio (speech is recognised on the Mac where macOS allows). `/meeting status` shows progress, `/meeting stop` (or 3 hours) ends it and turns the transcript into meeting notes. It does not join as a participant, and the call's audio needs Screen & System Audio Recording access; without it only your microphone is heard.
- **Typed workflow inputs.** A workflow can declare inputs as text, number, integer, yes/no, choice or URL, with limits and hints. Input that does not fit is refused before any step runs. Existing workflows are unchanged.
- **Bots can use your Mac's own apps.** New opt-in tools for Reminders, Calendar, Contacts, Notes, Music and read-only Mail. Each starts switched off in Settings → Tools; changes (adding a reminder or event, creating a note, controlling Music) ask for approval, and note and mail text is fenced as outside content. macOS asks for each permission the first time a tool is used.
- **Monthly spend limit.** Settings → General → Spend limit stops runs on hosted models once the estimated month's cost reaches your limit. You enter the per-million-token prices, models on this Mac never count, and 0 turns it off.
- **Needs you, in the menu bar.** Every bot waiting on an approval is listed in the menu bar with Allow and Deny, so you can answer without opening the window.

## 0.19.7 — Steadier prompt caching

- **Only the unchanging part of the system prompt is cached.** The date, memory, goal and other per-turn details now sit after the cache boundary, so a changing memory or a new day no longer invalidates the cached prompt prefix on Anthropic models.

## 0.19.6 — Newer MLX engine

- **Local MLX models run on MLX 0.32/0.33** (mlx-swift 0.33.0, mlx-swift-lm 3.33.0). This picks up upstream fixes for crashes inside the GPU engine (a custom Metal kernel use-after-free, the compile cache, and macOS 27 shader support) that had been closing GrizzyBot during local model runs.

## 0.19.5 — MCP servers reconnect on their own

- **Dropped MCP servers recover.** If a server such as Obsidian goes away (Obsidian restarts, a plugin reloads), GrizzyBot re-checks failed servers every 30 seconds and reconnects without a visit to Settings.
- **Steadier agent runs.** A loop guard stops repeated or failing tool calls after a warning, replies cut off by the token limit are continued, an empty reply after tool use is re-asked, and long chats get a model-written summary before older turns are trimmed.
- **MCP servers can ask you questions and sign in.** Servers can prompt for input mid-call, sign in with OAuth (tokens kept in the Keychain), and oversized replies are capped.
- **Prompts and tool definitions** now live in `Prompts/` with an automatic version hash.

## 0.19.4 — Clearer disabled toggles

- **Disabled switches stand out.** Off toggles in Settings → Tools now show red instead of blending in, and a turned-off MCP server's status dot is grey rather than green or red.

## 0.19.3 — No more doubled questions

- **Questions and answers no longer appear twice.** When a bot asks a question with choices, the card shows once, and tapping an option sends a single reply instead of two.

## 0.19.2 — Keep awake

- **Keep computer awake.** A new toggle in *Settings → General → Background* stops your Mac from sleeping while GrizzyBot is open. Turn it off and your system Energy settings apply.

## 0.19.1 — Plugins and Skills in Settings

- **Plugins and Skills moved into Settings.** They are now pages under *Settings → Customize* instead of sidebar buttons that opened pop-out windows. Everything on them works as before.

## 0.19.0 — Update check

- **Check for updates.** *GrizzyBot → Check for Updates…* asks GitHub for the latest release and tells you whether you are up to date. If a newer version exists, *Open Release Page* takes you to it. GrizzyBot also checks quietly once at launch and only speaks up when there is something new. Nothing is downloaded or installed for you.

## 0.18.0 — Bots can run the app

- **Bots operate GrizzyBot itself.** Every bot's prompt now says it can use the app's own tools — routines, tickets, the Team map, settings and other bots — instead of writing a script that only imitates them. Only tools the bot actually has are listed.
- **Team map tool.** `team_map` lets a bot list teams and who is on each, read a team's instructions, and (after you approve each change) create, rename or delete a team, move a bot, or set a team's shared instructions.

## 0.17.0 — Sidebar categories and notarized builds

- **Sidebar categories.** Bots sit in collapsible categories under the Orchestrator (the Chief of Staff stays on its own). Sidebar **+** → *New category…* adds one; drag a bot onto a category header, or right-click it → *Move to category*, to file it. Right-click a header to rename or delete it (its bots become Uncategorized). New bots start Uncategorized; bots from before this version start in *Coding*. Open or closed state is remembered, and search expands categories that match.
- **Notarized builds.** `make-app.sh` signs the embedded routine agent with Developer ID, hardened runtime and a timestamp, and `notarize.sh` zips the app before submitting it. Builds without an iCloud profile can use `GrizzyBot.NoiCloud.entitlements`.

## 0.16.0 — Private desktop, tickets, demonstrations and a browser address bar

- **Routines calendar shows every run.** The week, 3-day and day views place a routine on each day its schedule says it will run (future runs only), not only on the day of its next run.
- **Drag tickets between columns.** On the Tickets board, drag a card onto another column (anywhere in it, even when empty) to change its status. The column highlights while you hold a card over it.
- **Address bar in the in-app browser.** When you hold a bot's browser, the full-window view has back, forward, reload and an address field. Type a web address or search words (searches go to DuckDuckGo); only http and https are opened, and `javascript:`, `file:` and similar are refused with a red outline. The field follows the page while you are not typing. Not shown for This Mac or the Private desktop.
- **Teach by demonstration.** In a bot's computer panel (in-app browser), *Teach by demonstration* hands you the browser and writes down what you click, type, choose and navigate to. *Stop and save* turns the steps into a skill proposal you review in Skills before any bot uses it. Typed text is folded into one step per field; query strings and fragments are dropped from addresses; password and code fields, and anything that looks like a secret, are never recorded (the step tells the bot to ask you instead). The recorder runs in its own page world, so a web page cannot see it or fake steps, and it ignores everything while the bot, not you, holds the browser. It does not work on This Mac or in a Private desktop, where GrizzyBot cannot see what you do.
- **No network for the Private desktop.** A per-bot switch (bot settings → Show in the Private desktop → No network) starts the desktop with no network at all: no internet, no LAN, no route to this Mac, no published port. GrizzyBot drives the desktop with `podman exec`, so screenshots and actions keep working; the desktop's browser cannot load pages. Changing it restarts the desktop, and an existing desktop that does not match the setting is replaced or refused. Recommended whenever a desktop can see private folders.
- **Writable Mac folders in the Private desktop.** Each shown folder now has a mode (bot settings → Show in the Private desktop): Read-only (the default), Writable (the bot can create, change and delete files in the real folder; audited as such), or Work on a copy (an in-workspace copy, up to 20,000 files / 1 GB, that the bot edits while the original is never touched). Changing a mode restarts the desktop. The container's mounts are re-checked against the chosen modes before it is used.
- **Routines that stay honest.** A catch-up run is told how late it is ("Started 40m late") and that missed ticks were folded into it; an approval left unanswered on a routine run for 30 minutes is skipped so the bot is not stuck overnight; each bot's prompt lists its own standing routines (bounded, marked information only).
- **Failures grouped, prompts fingerprinted.** Repeated tool and run failures are clustered by a normalized signature (paths, numbers, ids, URLs and quoted values stripped) in `failure-clusters.json`; raw output is never stored. Each run records a short fingerprint of its system prompt and tool list so outcomes can be compared across edits.
- **MCP guard rails.** A server reply over 16 MB is dropped instead of filling memory; each server's recent health (consecutive failures, last reason) is kept on disk and shown in Settings when it has failed three times in a row.
- **Managing other bots safely.** `get_bot_instructions` and `update_bot` (with `spawn_bot`): an edit must quote the version it read (a stale edit is refused), only works in a run you started that read no outside content, is limited to 20,000 characters, and always shows you the exact new text to approve — "Always allow" never covers it.
- **Takeover hand-back.** After a takeover request the bot's next turn is told what happened: the screen came back (take a fresh screenshot, don't ask again for that step) or the request was skipped.
- **Ticket board.** One shared board for you and the bots (`tickets.json`): To do / In progress / In review / Blocked / Done / Won't do, priority, owner, comments. Bots get `board_tickets`, `ticket_get`, `ticket_create`, `ticket_update` and `ticket_comment`; assigning a ticket to a bot wakes it. The sidebar's Tickets page shows the board as a column per status; add, assign, re-prioritise, move, comment and delete from there.
- **Review actions before asking.** A per-bot switch (bot settings) has a small model check each action that would stop for your approval against what you last wrote. It sees only your words and the action, never what the bot read, and holds each kind of action to its own question (commands, file changes, anything sent outside). A clear fit runs once; anything unsure, an error or a slow answer still shows the card. Approvals only you can give are never reviewed, and every review is in the audit log.
- **Hand-offs to a busy bot are queued.** `message_bot` no longer refuses when the other bot is working or waiting on you, and no longer pushes the job into its current run. The job waits in line (up to five per bot), starts when the bot is free, and its answer is posted back in the sender's thread. A bot that stays busy for 30 minutes fails the job and tells the sender. Lending tools needs the bot free.
- **A `/goal` that checks itself.** After each finished turn a judge says `done`, `continue` or `wait`. Unfinished goals send the bot back to work on their own (6 turns by default, then it pauses and says so); `wait` parks without spending turns; a message from you cancels what was lined up and starts the count again; a judge that fails three times pauses the goal. `/goal pause`, `/goal resume` and `/goal status` control it.
- **Questions with buttons.** `clarify` takes `options` (2–6 choices) and shows a card of buttons; the pick comes back as the next message. Without options it is the open question it was.
- **Private desktop.** A new computer mode runs a bot's browser and desktop in its own hardened Podman container (XFCE + Firefox, rootless, minimal capabilities, loopback-only viewer, per-bot workspace). Settings → Computer builds the image and shows Podman status; the bot's panel has a live preview with Start / Stop / Reset, and leaving the mode stops the container. Granted Mac folders can be shown inside it read-only (bot settings → Show in the Private desktop). A person cannot take over this desktop, so `request_takeover` is refused and audited, and Firefox blocks the Mac's loopback addresses. Terminal and LAN access from inside the container are not blocked. Auto never picks it.

## 0.15.0 — team map and external coding agents

- **Team map.** A Team screen groups bots into departments on a canvas: drag bots between panels, drag panels to place them, pick a lead per department, and message a department or the whole team from the box under the map. Departments carry shared instructions that go into every member's prompt, shared memory notes you accept, reject, edit, pin or undo (a proposed note shows as a card in the chat), a Chief of Staff whose authority follows departments, and usage by department. Team notes are included in past-chat search.
- **External coding agents.** A new opt-in `delegate_external` tool hands a coding job to an agent that speaks the Agent Client Protocol, such as `opencode acp`. Read access is the default; edit access needs you to approve it, and an agent's own permission requests are answered by a fixed policy (never run commands, never "always allow"). Settings → Tools → External coding agents adds, tests and removes agents.
- **OpenCode model pinning.** The external coding agent tool takes an optional `model` (`lmstudio/<id>` for a model loaded in LM Studio, or any `provider/model` OpenCode knows); GrizzyBot sets it over ACP for that job and refuses clearly if OpenCode will not switch. Settings → Tools → External coding agents shows an install note when `opencode` is missing and lists the models LM Studio has loaded. `~/.opencode/bin` is on the agent's PATH.

## 0.14.0 — incident reports, day watch, CLI, voice calls

- **Tool selection.** A bot's settings gain a Tool selection section for small-context local models: an allow list and an exclude list (`read_file`, `builtin:*`, `mcp:*`, `mcp:gmail:*`, `mcp:gmail:send`; exclude wins) and *lean turns*, which send only the tools a turn looks like it needs while the rest stay one `capabilities_load` away. The loop's own tools are never removed, and unknown selectors are flagged.
- **Meeting notes.** The new `meeting_notes` tool and `/meeting` command turn a transcript (pasted, or a .vtt / .srt / .txt file) into a summary, decisions, action items with owners, open questions and attendees, saved as an artifact with a card in chat. Long transcripts are done in parts. It works from a transcript only; GrizzyBot cannot join a call, and a meeting link is explained rather than fetched.
- **Router memory and timeout.** A repeat of a recent message to the same bots is routed from memory instead of calling the router model again, each router call is timed, and Settings → General → Delegation has a "Give up after" deadline (1–30 s, default 6).
- **Incident reports to the Chief of Staff.** When a bot's run fails (in a chat or a scheduled/webhook routine), the Chief of Staff gets a clearly labelled report that is not from the person: which bot, why, and the last request and reply, quoted and bounded. It can retry with a corrected brief through `message_bot` or tell you. At most five reports an hour, the third on the same bot says to stop retrying, and nothing is sent when the Chief itself failed, there is no Chief, or the run was stopped or was a delegated job.
- **Keep an eye on my day.** A toggle beside Daily check-ins runs a weekday watch (9–17, every two hours) for the lead bot: it uses the calendar and mail tools you've connected plus a team snapshot (now including failing routines) and stays silent with `HEARTBEAT_OK` unless something needs you. Skipped while you're chatting.
- **Command-line client.** `swift build -c release --product grizzybot-cli` builds a tool that drives a running app through its control plane: `list`, `status`, `chat`, `search`, `run <bot> "<task>"` (waits for the reply), `stop`, `model`, `tools`, with `--json`, `GRIZZYBOT_TOKEN` / `GRIZZYBOT_PORT`, and exit codes (0 ok, 1 app error, 2 usage, 3 app unreachable, 4 token rejected). Approvals stay in the app.
- **Live voice calls.** The phone button in a chat starts a hands-free call: it listens, sends when you pause, reads the reply aloud (code and links are summarised, long replies are cut with "the rest is in the chat"), and asks for approvals out loud. Only a short, clear "allow", "always allow" or "deny" counts; anything else asks again. Say "hang up" to end it. The mic is off while the bot speaks.

## 0.13.0 — teams as files

- **Review before you import.** Every way of opening a team (file, link, library, Open With, drop) shows one review sheet first: what it adds, which departments to install, and an accounts checklist. After import it shows what was created and what is still to connect.
- **Teams carry a connector checklist.** A team file can list the accounts it works best with (Gmail, Slack, …). Nothing is connected for you and no credentials are included.
- **Departments.** A team file can group bots and rooms into named departments, and you can install just some of them.
- **A proper export step.** Settings → Teams → Export team… lets you choose the bots, label each with a department, and pick which connected accounts to suggest (service name only).
- **Team library.** Settings → Teams → Browse teams… lists three built-in teams (Newsroom, Support Desk, Research Lab) and any online library you point it at: a JSON index of team files that anyone can host.
- **Import from a link, and from Finder.** Fetch an https team file (512 KB cap), drop one on the Teams settings, or use Open With → GrizzyBot on a `.team.md` file or drag it onto the Dock icon. Older team files still import unchanged.
- **Local servers check Host and Origin.** The control-plane and companion servers refuse requests from other websites.

## 0.12.2 — leaner Local MLX and a provider switch that sticks

- **Local MLX uses far less memory.** Its buffer cache was allowed to grow to half of RAM on top of the model weights; it is now capped at 1 GB and cleared after each turn.
- **Follow-up turns start faster.** Local MLX keeps the previous turn's prompt cache and only processes the new part of the prompt. Models whose layers cannot be trimmed still process the full prompt.
- **Turning a provider off sticks.** A disabled provider (for example Local MLX after you move to LM Studio) no longer keeps serving chats; GrizzyBot falls back to an enabled provider that has a model chosen.

## 0.12.1 — readable, collapsible always-allow rules

- **Always-allow rules are legible.** In a bot's settings the rule text was nearly the same colour as the background; it is now white.
- **The list folds.** The "Always-allow rules" heading has a chevron that turns to open and close the list.

## 0.12.0 — a smarter knowledge index, leaner context, and team check-ins

- **Knowledge search is an index now.** Folder sources are split into heading-scoped sections, so a hit is the part of a note that matched, titled with its heading trail. Ranking is hybrid: keyword (BM25) plus on-device semantic similarity (NaturalLanguage embeddings; keyword-only if unavailable). Only files whose size or modification time changed are re-read, so an unchanged vault costs a directory pass. `[[wikilinks]]` are followed and shown as linked notes. Settings → Knowledge shows "N indexed, M skipped" with reasons, a **Rebuild** button, and a **test search** that shows what a given bot (or you) would get back.
- **Scope a source.** Index only chosen subfolders and grant it to specific bots; a source can also be switched off without being deleted. Subfolders that are absolute, `~`, or climb out through `..` or a symlink are refused.
- **Tool output costs less context.** Large tool results are kept in full per run and shown to the model compressed by type (JSON, logs, code, text). The new `recall_result` tool searches or reads the original. Compaction now leaves a digest of the dropped messages instead of a stub, and the new `pin_fact` tool keeps a note across compaction and turns. Savings are counted in the run log and usage records.
- **Team check-ins.** The Chief of Staff can run heartbeat check-ins at fixed local times (up to six), skipped while you're chatting. Each is handed a snapshot of waiting approvals, recently run routines and the roster, and answers `HEARTBEAT_OK` when there is nothing to say. Configure them in the Chief of Staff's settings.
- **Hosted model lists.** Connecting a hosted provider (OpenRouter, OpenAI, Anthropic, …) can fetch its model list, and the composer model picker is searchable.
- **Settings tidy-up.** The Settings pages share one layout kit, and Governance gained more detail.
- **Fixes.** A stopped run no longer leaves live Allow / Always allow / Deny buttons on its approval card, and cards orphaned by older builds are cancelled when a workspace loads. A room member who passes keeps clean sidebar previews.

## 0.11.6 — quieter rooms, and a lead can stop a delegate

- **A room member can pass.** A member with nothing to add, or a message meant for someone else, replies `[PASS]`: nothing is posted and nobody it @mentions is pulled in. If every bot asked passes, the room says so ("Ada had nothing to add") instead of going silent.
- **A lead can stop a delegate.** `stop_bot` ends the run of a bot you handed work to with `message_bot`, marks the handoff failed, clears any approval it was waiting on, and tells the bot why (one extra turn for it). It only reaches bots you have an open job with, and like `check_bot` it has no switch of its own.

## 0.11.5 — delegates get the right tools

- **A job that needs a tool the bot lacks is caught before it starts.** Handing a job to a bot with no shell that says "run npm install" now comes straight back to the lead: which tool is missing, which bots have it, and what else to do — instead of the delegate flailing for twenty minutes. The check uses a short list of unmistakable phrases, so ordinary wording never blocks a handoff; `anyway=true` sends it regardless.
- **Lend a tool for one job.** `message_bot` takes `grant_tools` (`shell`, `read_file`, `write_file`, `edit_file`, `list_files`, `web_search`). The lead can only lend what it has itself, you are asked first — auto-approve doesn't skip that — and the loan ends when the job does. While a bot is running on a loan it asks you before *every* approval-gated action, whatever its own auto-approve or allow rules say. Memory, secrets, routines, delegation, plugins and the computer can't be lent.

## 0.11.4 — every tool switch works, and agents import from folders

- **Switches that wouldn't switch off now do.** Some tools came on silently with another: Shell turned on *List shortcuts*, *Run shortcut* and *Routines*; Remember turned on *Search memory*, *Forget* and the search tools; Spawn bot turned on *Message bot*; Request takeover turned on the Screenshot/Click/Type tools. They showed as on and ignored you. Each tool is now its own switch. Bots you already have keep exactly the tools they had (written out as real switches the first time 0.11.4 opens); after that, turn any of them off individually. Tools the agent can't work without (todo, complete, clarify, capability discovery, canvases and artifacts) no longer show a switch that did nothing.
- **Import an agent folder.** The **+** menu has a third item, *Import agent folder…*. Pick a folder with a `SKILL.md` (at the top, or under `skills/<name>/`) and, usually, an `agents/*.yaml`: you get a normal bot named from the agent file's `display_name`, described by its `short_description`, coloured with its `brand_color` and wearing its icon. The skill is saved to your skill library and switched on for that bot, and the whole folder (references, assets) is copied into the bot's home so the skill's `references/…` paths can be read. The skill and every Markdown file in the folder are scanned first; if anything looks risky you're asked before it's imported.

## 0.11.3 — a delegate can't run forever

- **Handed-off jobs time out after 20 minutes.** A bot working on a job another bot gave it is stopped if it is still running 20 minutes after the handoff, and the lead gets the usual *did not finish* notice saying so. Time spent waiting for your approval doesn't count; the clock restarts once you answer.

## 0.11.2 — when a handoff goes quiet

- **A delegate that didn't deliver says so.** If a bot you handed work to finishes with nothing, or with only its own working-out ("Wait, that doesn't work… let me try…"), the lead now gets a short *did not finish* notice with where it got stuck and what to do next, not that text dressed up as an answer. The hand-off is recorded as failed.
- **Waiting is visible.** While a lead is idle until a bot it handed work to reports back, its chat shows *Waiting on Researcher · working · 12 min* (or *needs you* when that bot is held for an approval).
- **`web_fetch` keeps the start of a JSON response.** The middle used to be cut out of anything over 3.5k characters, which dropped star counts and licences from API responses. JSON is now pruned of bookkeeping (`*_url`, `node_id`, avatars, `has_*` flags, nulls), minified, and cut from the end with a note when it still doesn't fit, so thirty GitHub repos fit in one fetch.

## 0.11.1 — fixes from a real run

- **Bots can make routines.** The new `routine_manage` tool lets a bot create, list, pause, resume, and delete its own routines — "make that a routine, three times a week" now makes a real one instead of a cron job in the sandbox. The schedule is `cron` or `days` + `time` (`mon,wed,fri` at `9:00`), validated before anything is created, and never more often than every 15 minutes. You approve each new routine; a run that has read outside content needs you every time, whatever the bot's auto-approve setting. Bots only touch their own routines.
- **Auto-approve no longer covers the memory gate.** A run that read the web used to be able to write shared memory on an auto-approve bot. Now an unattended or auto-approve bot keeps such a fact as its own *unverified* memory, never shared or pinned, and cannot forget memory at all; an attended bot asks you. *Always allow* is no longer offered on these cards, a stored one is ignored, and the routine gate works the same way.
- **`message_bot` finds a bot by name or id in either field.** It used to say "No bot named Researcher. Bots: …, Researcher" when a model put the name in the id field. Partial names work when they're unambiguous.
- **Model reasoning stays out of the chat.** Providers that put the opening `<think>` in the prompt send reasoning followed by a bare `</think>`; that reasoning no longer appears in the progress bubble.

## 0.11 — the right bot answers

- **Chief of Staff auto-dispatch.** Turn on *Hand work to the best bot automatically* in the Chief of Staff's settings. A message that clearly belongs to another bot (or that @mentions one) goes straight to them; their answer appears in the Chief of Staff's chat under their name, with a note saying who got it and why. Anything unclear, mixed ("research this and email it"), or small talk stays with the Chief of Staff. Start a message with `!` to keep it there. If the other bot fails, the Chief of Staff does the job itself; if it needs an approval, you're told where to answer it. Stop ends the hand-off and stops that bot too.
- **Room routing.** New rooms send an un-addressed message to the member that fits it best (menu in the room header: *routing: best fit / first member*); the room says who was picked and why. An @mention always wins; existing rooms keep their old behaviour.
- **How it decides.** Rules first — free, instant, the same answer every time: the message against each bot's name, role, description, skills and the tools actually switched on for it. An optional **router model** (Settings → General → Delegation) is asked only when the rules can't call it, sees nothing but the message and each bot's role and abilities, and its answer is accepted only if it names a real candidate.
- **Limits stay with each bot.** A bot uses its own tools and permissions; handing work over never widens them on its own. The one exception is a tool the lead *lends* for a single job (`grant_tools`), which you approve first and which asks you at every use. The roster now shows what each bot can do (`can: web, files`), and a bot that hits a disabled tool is told which bots have it. Bots can opt out of automatic hand-offs.
- **Outside content can't be laundered through another bot.** If a bot had read a web page or email before it messages a peer, the peer is told and its run starts out untrusted, so memory writes still need your approval.

## 0.10 — trust, control, and the rest of the Mac

**Trust**
- **Outside content is fenced.** Web pages, plugin and MCP results, and emails reach the model between `EXTERNAL_CONTENT` markers, flagged when they try to give orders (override-instructions, secrecy, "save this to memory", hidden Unicode). A forged closing marker is defused.
- **Memory can't be poisoned quietly.** A run that read outside content cannot write shared or pinned memory (or forget anything) without your approval; its other facts are tagged `⟦untrusted⟧`, never overwrite a fact you wrote, and show as *unverified* in **What I remember** (Trust / Pin / Delete per fact).
- **Pre-compaction save.** Before a long chat is squeezed, the bot gets one quiet turn to `remember` what matters.
- **Secrets stay secret, both ways.** Outgoing tool calls are blocked if they carry one of your stored secrets or a known key shape; stored secrets are scrubbed from results. `request_secret` opens a private field; the value goes to the Keychain and the bot writes `{{secret:NAME}}` (web_fetch, plugin and MCP calls only).
- **Stuck tools can't freeze a run.** Every tool call has a hard limit, and Stop returns within seconds even if a tool ignores cancellation.

**Control**
- **Scoped Always-allow.** "Always allow" on a shell or file approval now adds a rule for that command or folder (`git status*`), never one that matches a chained command. List and remove rules in the bot's settings.
- **Model fallback chain, a light model, and non-streaming retry.** If the main model fails, the next one answers and the reply says so. Short conversational turns can go to a small or local model; the reply names the model used.
- **Actionable notifications.** An approval raises a macOS notification with Allow / Always allow / Deny.
- **Drafts.** Outgoing email and chat posts appear as an editable draft before sending; "Always send" turns drafts off for that bot. **Reconnect cards** replace retry loops when a sign-in expires.

**Learning**
- **Skill usage, `/learn`, and a curator.** `/learn` has the bot propose a skill (saved switched off); the Skills panel shows proposals to approve, tidy-up suggestions, and an archive (nothing is ever deleted; pinned and bundled skills are untouchable).
- **Routine pre-checks.** A routine can run a cheap shell command first; if it prints nothing, the model isn't called.
- **Recipes.** Parameterised tasks in Markdown, run with `/recipe name key=value`.
- **Library.** Everything a bot shared (artifacts, files, links), grouped by day.

**Reach**
- **Phone companion.** A mobile web page served from your Mac (scan a QR code, Add to Home Screen): see your bots, read and send messages, stop a run, Allow or Deny an approval. Loopback by default; reaching it from your phone is an explicit setting, with a token, a lockout after repeated wrong tokens, and a warning to use Tailscale. Secrets, "always allow", and settings stay on the Mac.
- **`grizzybot://` links** (`open`, `ask`, `run-routine`) for Shortcuts, scripts, and launchers. Anything that makes a bot do work is read back to you for a yes first, since a web page can open these too.
- **1Password.** A saved secret can be an `op://` reference; GrizzyBot reads it through the `op` CLI only at the moment of use.
- **Secrets in shell commands** work too: `{{secret:NAME}}` becomes `"$GRIZZY_SECRET_NAME"` in the command you approve, and the value reaches the process only through its environment.
- **Bot-coloured messages, ⌘L to quote a selection into your reply, and read-aloud with a live transcript** (the spoken word highlights; tap a word to start there — system voices only).
- **MCP server.** Claude Desktop, Cursor, or Claude Code can list your bots, read and search chats, message a bot and wait for the answer, stop a run, or switch a model — over loopback with a token. Approvals, deletion, keys, settings, and the computer are not exposed.
- **Siri, Shortcuts, Spotlight.** *Ask a Bot* and *Run a Routine* App Intents; bots are indexed in Spotlight.
- **OpenTelemetry tracing.** Optional OTLP export of run and tool-call spans (timings and counts only).

## 0.9 — always on

- **Messages while a bot is working.** Sending mid-run no longer starts a second, overlapping run. Settings → General → *Messages while a bot is working*: **Steer** (default) slips the message into the run at its next step, **Collect** answers everything you sent once the run ends, **Follow up** answers one at a time. Stop discards what was waiting.
- **Telegram.** Message your bots from your phone. The Mac long-polls Telegram, so nothing is exposed to the internet; only chats you pair are answered. See [Telegram](#-telegram).
- **Webhooks, heartbeats, and routine memory.** Routines can be fired by an outside program (loopback receiver, per-routine secret), run as a quiet **heartbeat** checklist that says nothing when all is well, and remember their previous report. See [Triggers](#-triggers).
- **Built-in commands:** `/context` (what is filling the window), `/goal` (a standing objective), `/plan` (plan without doing), `/compact`, `/usage`, `/rollback`.
- **Checkpoints.** Before `write_file` / `edit_file` / `move_file` / `delete_file` change anything, the previous state is saved; `/rollback` undoes the last run's file changes.
- **`search_sessions`.** A bot can search its own earlier chats and tasks (never a sibling's).
- **Skill scanner.** Imported skills are screened for pipe-to-shell, credential access, prompt-injection phrasing, hidden Unicode, and over-broad tool requests; risky ones are badged in the Skills panel and reported in the import result. They already start switched off.
- **Teams as files.** Settings → General → Teams exports bots, rooms, and routines as one Markdown file (no credentials, chats, or memory; secrets scrubbed; routines import paused, bots import asking-first). **Import agent folder…** brings in an OpenClaw/Hermes-style workspace (`SOUL.md`, `AGENTS.md`, `MEMORY.md`, `HEARTBEAT.md`, `skills/`).
- **Tamper-evident audit.** Audit events are hash-chained; Settings → Governance → *Verify audit trail* reports the first event whose link no longer holds.

## Fixed in 0.9

- **The secret scrubber missed real Anthropic keys** (`sk-ant-api03-…`) because it stopped at the first hyphen. It now also covers GitHub, Slack, Google, and AWS key shapes. This feeds diagnostics, Sentry, exports, and team files.

## 0.8 — Added

- **Artifacts.** Bots create documents, code, diagrams, SVG, HTML, and React apps that you keep, version, edit, and re-open — shared across every bot and mirrored to disk. Routines can create them unattended. See [Artifacts](#-artifacts).
- **Artifact panel** at ⇧⌘A or the chat-header icon: browse, step through versions, preview or read source, copy, export, delete, and create one by hand.
- **Syntax-highlighted editor** with line numbers for artifacts, covering Swift, JS/JSX/TS, Python, shell, CSS, JSON, HTML/SVG/XML, Markdown, and Mermaid. Saving appends a version, so restoring an old one is just editing it.
- **Local MLX.** On Apple Silicon, run MLX models **in-process** inside GrizzyBot (no API base URL): Rescan disk (Hugging Face cache / LM Studio / custom folders), optional Hugging Face search & download, pick **Runs in app** in Model Connect. See [Models](#-models).
- **Direct Google OAuth** with fixed loopback `http://127.0.0.1:8765` and a step-by-step Cloud Console guide in Settings → Connections.
- **The Google plugins now do what their descriptions promise.** Gmail **sends mail** (it never could, despite the tool advertising it), Calendar **creates and removes** events, Sheets **reads real cells and appends rows** (it was a stub), Docs **creates documents**, and Drive **uploads files**. See [Google / Gmail](#-google--gmail).

## 0.8 — Fixed

- **Google Calendar writes never reached Google.** `plugin_call` had no write path for `google-calendar`, so every event fell through to a fallback that returned a fabricated `wrote local` success without making a single API call. Reads worked the whole time, which made it look like a sync or scope problem. Events are now genuinely created and return a Google event link.
- **Google Calendar could not be read at all.** Every query went to Google's full-text `q=` parameter, so `primary` searched for the *word* primary and `2026-09-12` searched for that string in event titles — a healthy calendar always reported "No Calendar events", which is what sent a bot round in circles insisting the calendar was empty. Reads are now time windows, with dates, ranges, and `today` / `this week` understood, and a calendar named rather than identified is resolved against your calendar list.
- **Silent fake success for every other write-less plugin.** That same fallback reported success for Gmail, Drive, Docs, Jira, Asana and the rest. It now fails loudly and says nothing was sent.
- **`canvas_place_image` ignored the working folder**, unlike every other file tool, so an image a bot had just written came back as "No image to place."
- **The CI build had been broken since August** — every run failed at the first step on a compiler type-check timeout in `ContextCompactor.encodedSize`, so no test in the repo had actually run in CI. Rewritten as plain statements.
- **Overlay snapshot tests** compared an exact PNG hash, which cannot pass on any machine but the one that recorded it. Now a pixel comparison with a tolerance, plus the failing render saved for inspection.
- **Three flaky tests, each a real bug:** a data race in the parallel-tool test recorder (`@unchecked Sendable` with unsynchronised `append`), wall-clock `Task.sleep` waits left in `ProductSurfaceTests`, and parallel tests sharing the process-wide `FolderWatcherService` while it watched real directories. The suite now runs clean across repeated full runs.
