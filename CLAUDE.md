# Clamacs

Emacs-flavoured Common Lisp IDE for AmigaOS 3 (68020+) and MorphOS. Native C
MUI application; drives a running `amilisp` (the AmiLisp runtime) over ARexx.
This repository is a **git submodule of AmiLisp**
(`https://github.com/mdbergmann/amilisp.git`, checked out at
`amilisp/clamacs`) and ships in AmiLisp's binary release beside the
`amilisp` binaries (`scripts/make-binary-release.sh` over there builds it).
The runtime the editor drives is the superproject -- one level up.  An
amilisp change needed for clamacs (an `EXT.DEV` command, a compiler or JIT
fix) is a commit *in AmiLisp* under its gates, then the superproject's
pin of this submodule is bumped when the editor side lands.  Work here
never gates on AmiLisp's suites, and AmiLisp's `make test` never runs
ours -- its `make test-gc-stress` does, as the last leg, with the
editor's `lisp/` as the collector's corpus (since 2026-10-15; that gate
is AmiLisp's, a clamacs commit never waits for it).  (The FS-UAE
emulator assets -- the aos3 Workbench image and
FS-UAE.app -- are not tracked in git; they live in the superproject's
`verify/realamiga`, see Testing.)

The full design and phase plan is `specs/clamacs-ide.md`; this file is the
short version.  The **host frontend** (macOS/Linux/Windows: webview +
CodeMirror 6 over the same frontend protocol, the editor's own image as
the first Lisp, TCP to a separate amilisp second) is `specs/clamacs-host.md`
-- decisions, the page/Lisp interface, phases H0-H6, one session each;
`spike/host-webview/` is its proof of concept.  Phase H0 landed
2026-09-25: `lisp/json.lisp`, `lisp/textmirror.lisp` (the fake frontend's
text model, which `tests/fake-frontend.lisp` now runs on) and
`lisp/mailbox.lisp` (the MUI frontend's mailbox, shared) are pure modules
with tests; `host/` holds the native shim, the page and `build.sh`
(webview at a pinned commit, the CodeMirror bundle from a lockfile with
its sha256 checked, the page kept pure ASCII); `verify/host/run-smoke.sh`
is its gate.  Phase H1 (same day) is `lisp/frontend-host.lisp`, the
document window: a `host-document` over the mirror, the key decoder (a
key under Alt is read by the layout the decoder LEARNED from the keys
typed without Alt, `*host-layout*`, the US table only for a key never
typed -- since 2026-10-20, when `M-;` on a German keyboard was M-<; on
macOS the shim takes every Option key before WebKit sees it and types it
through `simulateKey` with the layout's character, `take_option_key` in
`host/clamacs-host.m`, because a dead key under Option started a WebKit
composition that `M-n` could not stop: a `~` in the text, the mirror
wrong; the LEFT Option is Meta and the RIGHT one composes the layout's
Option-level character, Emacs's `ns-right-alternate-modifier`, so
left-Option + right-Option-8 is `M-{` on a German keyboard --
`verify/host/option-keys.sh` is that table; the Amiga's two Alt keys
are split the same way in `rawkey-decode` since 2026-10-20, when `M-{`
was not typeable on the MorphOS box: the right Alt alone is left to
the class, which types the keymap's Alt level, `{` on Alt-Shift-Ü of a
German MorphOS keymap, both Alts are Meta over that character, and
with Control either Alt is Meta -- `tests/test-rawkey.lisp`), the
batch (one `webview_eval` per entry into Lisp, colour runs coalesced per
line), the stepped loop, the requesters through the shim; `lisp/clamacs.lisp`
picks it on a non-Amiga host and `host/run.sh` starts it.
`tests/test-host.lisp` drives it with the page stubbed (the batch read
back), and `verify/host/host-keys.sh` types `lisp-editor-keys.lisp`
through the page's `simulateKey` and compares the saved file with the
fake frontend's -- the host twin of `run-lisp-editor.sh`.  Run both
scripts after touching `host/` or `frontend-host.lisp`.  Two rules the
host frontend keeps that the fake does not show: an edit is noticed by
the mirror's text IDENTITY (`note-text-if-changed`, what MUI's
ContentsChanged hook does), since a command's edit calls no hook; and a
page-initiated change (`clamacsUpdate`) is applied to the mirror as one
`mirror-replace` and never pushed back.  Phase H2 (same day) is
`lisp/transport-host.lisp`: the wire's home transport on the host is the
SELF transport (the editor's own image answers the REPL, the debugger,
the inspector, introspection and LOAD; `Talk to the Editor Itself` and
`Talk to amilisp` are the same transport until the TCP one of phase H5),
and the editor's own port is a TCP listener on 127.0.0.1 -- a
length-framed line protocol, `AUTH <token>` before anything else, the
token from `/dev/urandom` and the port number in 0600 files under
`$TMPDIR` (or `$XDG_RUNTIME_DIR`), every verb run on the editor's task
through the mailbox.  `tests/test-transport-host.lisp` drives it over a
real loopback socket (the refused connections included), and
`verify/host/run-drive.sh` is the acceptance run: `verify/host/drive.lisp`,
a client of its own, walks the legs of `drive.rexx` over the port (124
`OK` lines) and a second editor is started against the layout file it
wrote.  Run it after touching `transport-host.lisp`, `transport-self.lisp`,
`port.lisp`, `wire.lisp`, the REPL/debugger/inspector files or the event
loop.  Every panel generic of debugger.lisp and inspector.lisp has a
method on `host-editor`: a missing one aborted the REPL window's close at
quit and the editor could not exit.  Phase H3 (same day) is the dock:
the tool buffers (`tool-document-p`) are tabs below the splitter, the
Diagnostics, Debugger and Inspector panels are tabs beside them, and the
panel generics tell the page what to show (`CK.dbgOpen` and friends,
`host/page-app.js`) while the page hands rows and lines back
(`clamacsDbgFrame`, `clamacsDiagPick`, ...).  Two rules there: the
debugger's and inspector's rows and selection are read off their structs
(`debugger-frame`), never mirrored twice -- the host editor mirrors only
the open flags and the diagnostics selection, which `host-panel-state`
answers; and the page reports what its panels show after every change
(`clamacsPanels` -> `host-page-panels`), so `drive.lisp` checks both
sides of the page boundary through `EVAL`.  A tool buffer or a panel
shown opens the dock, hiding the displayed one shows the next or
collapses it, and `editor-aux-windows` answers the dock and each open
panel to the snapshot (`dock`, `errors`, `debugger`, `inspector` lines).
A tab the user picks is told to Lisp (`clamacsActivate` for a tool
buffer, `clamacsDockShown` for a panel), and whether a document is a dock
tab is `hdoc-dock-p`, fixed when its tab is made: `tool-document-p` asked
later says no once `C-x C-w` gave the buffer a file.  Phase H4
(2026-09-26) brought the host editor to par on the menu side: the page
draws the menu strip from `menu-entries` (`CK.setMenus` once at start,
`CK.menuEnable` for what changed after every entry, `CK.setBuffers` when
the Buffers menu's entries or its tick changed -- `menu-update` in
`frontend-host.lisp`, the twin of the MUI one), a pick comes back as the
table index (`clamacsMenu` -> `menu-pick`, refused when the item is
dimmed now) or the Buffers position (`clamacsBuffers`), About's toolkit
lines are the shim's platform line plus `webview_version()` and the
WebKit token of the user agent, and the page's report (`clamacsPanels`)
carries `menu` (the dimmed indices, the Buffers lines) so `drive.lisp`
checks the page's menu bar beside the editor's account
(`host-panel-state :menu`).  An editor the table was never sent to (the
tests' plain one) syncs nothing and answers `BUFFERS` from the model.
`MEMTRACK=1 verify/host/run-drive.sh` runs both editors under the
superproject's `DEBUG_MEM_TRACK` build and fails on any off-heap block
still allocated at exit -- the shutdown criterion; run it after touching
`host-open`/`host-close`, the port or the callbacks.  Phase H5
(2026-09-26) is `lisp/transport-tcp.lisp`, the wire's home on the host:
a separate amilisp over AmiLisp's `lib/dev-tcp.lisp` port (`AUTH
<token>` first, the same frames as the editor's own port), found through
`CLAMACS_AMILISP` / `CLAMACS_AMILISP_TOKEN` or started by `Start amilisp`
on the binary the editor runs on (`ext:executable-path`; the token in the
child's environment, its port number through a file in the private
directory, its output in `clamacs-amilisp.log` there, `(ext.dev.tcp:wait)`
keeping it up until the editor's exit sends `EVAL (ext.dev.tcp:stop)`),
with the self transport made on the first `Talk to the Editor Itself`.
The REPL attaches with `REPL-ATTACH tcp:HOST:PORT/TOKEN` -- the editor's
port and token, handed over on the authenticated connection -- and
amilisp's REPL thread connects back to the port.  Two rules: a failed
connect is not retried for two seconds (the idle timer asks often), and
the editor stops only an amilisp it started.  `tests/test-transport-tcp.lisp`
runs against a dev-tcp server in the test image and launches a real
second amilisp once; `run-drive.sh` drives every Lisp leg against an
amilisp the editor started and checks that it stopped with the editor.
`--bind ADDR` is honoured now (the runtime binds a named address).  An
amilisp change this needs (`ext.dev.tcp`, `ext:socket-listen` with an
address, `ext:executable-path`) is on AmiLisp's `feat/dev-tcp`.  Phase
H6 (2026-09-26) is the other hosts and the image.  The shim has a GTK 3
body (`CLAMACS_HOST_GTK`, `build.sh` defines it on Linux and compiles the
`.m` as C) and a Win32 body (`_WIN32`; compiled with mingw-w64, never run
on a Windows machine), `build.sh` builds webview and the shim per host
(`.dylib` / `.so` / `.dll`; `host-library-name` picks the suffix from
`*features*`, and Windows has no feature of its own there), and
`verify/host/run-linux.sh` (`make host-linux`) runs the smoke and the
drive on Ubuntu under Xvfb in a container -- the Linux gate, green.  Two
things Linux taught: a GTK resize is asynchronous (the smoke steps until
the frame took, where Cocoa's `setFrame` was synchronous), and About's
first line is the shim's per host, so the drive accepts any of the three.
The host image is `host/make-image.sh` (`make host-image`,
`build/host-frontend/clamacs.img` beside the page and the libraries,
verified by `scripts/verify-editor-image.lisp`, which now branches on the
frontend the image holds) and `IMAGE=1 host/run.sh` starts from it; the
macOS bundle is `host/make-app.sh` (`make host-app`, `Clamacs.app` with
amilisp, image, page, libraries, the runtime's `lib/` and its boot image
under `Contents/lib/amilisp/`, an icon from `host/Clamacs.svg`).  Two
rules that came with the image: `host-frontend-dir` is decided at RUN
time (the environment, then beside the binary when `page.html` is there,
then the checkout's build directory the image remembers), and `run`
calls `refresh-user-paths` first, because `*init-file*` and
`*snapshot-files*` are settled at load and an image holds the saving
machine's HOME -- `make-image.sh` verifies under another HOME for exactly
that.  `IMAGE=1` / `APP=1 verify/host/run-drive.sh` drive an editor
started from the image / through the bundle's launcher (both green, 170
OK).  Since 2026-09-26 the menu bar is **native on macOS**: `send-menus`
hands the table to the shim (`clamacs_host_menu_set`, the screen's menu
with an application menu in front, Cmd-Q = the close button's path) and
the page an empty table (its bar hidden); `menu-enable-sync` and
`buffers-menu-sync` branch on `host-editor-native-menu`, a pick comes
back through the shim's callback as the same table index, and
`host-menu-report` reads the bar back from whichever draws it, which is
what `drive.lisp` checks.  GTK and Win32 answer 0 and keep the page's
bar; `CLAMACS_HOST_MENU=page` asks for the page's on a Mac.  Never make
a Cocoa key equivalent of an item: it takes the key from the page.
**Colour themes** are `specs/clamacs-themes.md`; phase T1 (2026-09-26) is
the pure part: `lisp/theme.lisp` (the struct, `define-theme`, six
built-ins -- `:light` and `:dark` are the page's two palettes byte for
byte, checked against `host/page-head.html` by `tests/test-theme.lisp`
-- `load-theme`, `theme-css-vars` / `theme-pens` for the two frontends,
the init file's rewrite over the sexp scanner, `M-x clamacs-theme` with
`C-u` for a session-only pick) and the menu's dynamic groups: the
`:buffers` entry kind became `:dynamic` with a name, a View title with
the `:themes` group sits before Buffers (in a `Themes` submenu since
2026-09-28: a `:dynamic` entry's title names the submenu its items go
in, none fills the menu -- the shim, the page and the MUI strip each
make it), and `dynamic-menu` /
`dynamic-menu-pick` / `editor-dynamic-menu-lines` / the `THEMES` verb are
one path over the name.  Three rules: `load-theme` never errors on an
unknown name (the editor must come up on any init file); the init file's
own `(load-theme ...)` form does not write itself back (`*theme-persist*`
is bound NIL under `load-init-file`); and a frontend names the groups it
draws (`editor-dynamic-groups`), so a title whose group it does not draw
yet is `hidden` on the wire and left out of the MUI strip.  Phase T2
(same day) is the host frontend: `editor-apply-theme` on `host-editor`
is one `CK.theme(vars, dark)` call (the CSS variables set inline on the
document element, `data-theme` for `color-scheme`; `--font-family` /
`--font-size` are variables now), sent by `send-theme` in `start` after
the menus and by every `load-theme`; `clamacsReady` carries the
system's scheme, which `host-ready` makes the default theme; the page's
report has a `theme` field and `host-panel-state :theme` the editor's
account.  The Buffers plumbing became the dynamic groups' -- one
`dynamic-menu-sync` / `host-dynamic-pick` over the group's name,
`CK.setDynamic(which, lines)` and `clamacsDynamic(which, n)` on the page,
`clamacs_host_menu_dynamic(which, lines)` on the shim with the pick
callback naming the group by its entry's table index -- so the page and
the shim keep named lists of lines and know nothing of buffers or
themes.  `drive.lisp` has a THEMES leg (verb pick, native pick,
session-only pick, the init file written and read back, an init file
with a `define-theme` of its own loaded into the running editor and
started from by the second editor); a test that picks a theme binds
`*editor*` to its editor, since `load-theme` reaches the frontend
through the running one.  Phase T3 (same day) is the MUI frontend: a
text object's eight pens are the theme's (`theme-pens`, obtained at
Setup; the paren-match pen is a foreground pen, so it takes `:number`'s
colour), its background is the theme's `:bg` as a `2:` RGB spec given
at CREATION (`theme-background-spec`, `text-creation-tags`; the class
keeps it, `FLG_OwnBackground`), and the line clear paints plain text
with the text pen (`colour-value` answers 1 for NIL), the only way to a
text colour the class has.  Four rules: what the theme and the screen
decide is settled before the first window from the default public
screen's depth and checked at every Setup (`theme-plan`,
`GetBitMapAttr`); a dark theme on a screen of 16 colours or fewer keeps
its token colours only (`theme-text-pens-p`, pure, host-tested) and says
so once in the echo area; the background goes on EVERY document since
2026-12-27 (Lisp-mode ones only before, which left `S:.clamacsrc` in MUI's
colours; `doc-lisp-mode-changed` repaints the token colours of the one
document, no reopen), and with it the cursor, the text colour and the
selection (the
class asks its object `MUIM_GetConfigItem` for its prefs at Setup;
`text-get-config-item` answers the theme's `:cursor` / `:selection` pen
specs on an object holding the theme's background -- the class's default
cursor is MUI's shine pen, white on Light's white), the chrome
staying the user's MUI prefs; and **a switch closes and
reopens the document windows** (`theme-repaint`, from the loop's
housekeeping, never from a hook), because on MUI 3.8 a
`MUIA_Background` set on a set-up object does not repaint it and a
changed colour map repaints nothing -- measured in FS-UAE, the screenshot
of `SWITCH=... run-lisp-editor.sh` is the proof.  The reopen carries the
window's geometry across (read open, set on the closed window): MUI 4
brings a reopened window up at its creation size otherwise.  A REPL
transcript insert colours its own lines (`repl-insert`): the widget's
change notification colours the cursor's line only, and a note above
the prompt stayed in the class's black text pen on a dark theme.  The Buffers plumbing became `dyn-group`s (one per dynamic group,
item ids `+dynamic-item-id-base+` times the group's number), so the
View menu is in the strip and `THEMES` works over the port;
`drive.rexx` has the THEMES leg (the pick writes `*init-file*`, which
the leg points at `T:` first), `THEME=one-dark
verify/realamiga/run-lisp-editor.sh 040` starts the smoke run in a
theme and photographs it (`build/amiga/shots-040/`).
**Detached windows** (phase H7, 2026-09-27, spec section of the same
name) let a host tab -- a source buffer, a tool buffer, a panel -- be
shown in a window of its own (the tab's context menu, `M-x
clamacs-detach-window`; `Move to main window` / `clamacs-attach-window`
bring it back, and so does the window's close button for a buffer --
for a panel the close button CLOSES it, as its tab's close would, since
2026-09-28: a panel that came back as a tab to be closed again was the
complaint).  A `host-window` is one
webview instance with the same page in it (the pinned library serves any
number, and a `webview_destroy` never terminates), and every `ck` call
is routed by its target: a document to the window that holds its tab, a
panel to the window its dock is in, the editor to the main window, the
menu states and the theme to every page.  Four rules: the move is made
from the mirror (`removeDoc` in one page, `makeDoc` + one `applyEdit` +
`colour-all` in the other; a panel is replayed off its struct), never
copied across pages; nothing goes to a page that is not up -- a move
waits on the window's `pending` list until `housekeeping` settles the
window after `clamacsReady`, the one binding not dropped under a
requester; a window empty of tabs is closed by the next turn, and the
shim keeps a window's close hook ON the window (never a static), taken
off again BEFORE `webview_destroy` -- GTK's close asks `delete-event`,
and a hook answering TRUE there leaves the window alive over a freed
engine (the Linux gate's crash, found by bisecting in the container); the
snapshot places a detached window at its first tab's role (`docN`, or a
panel's MUI role), cascaded when the layout has none.
`host-panel-state :windows` and `host-page-panels` with a window number
are what `drive.lisp`'s DETACH leg checks.  **The completion list**
(phase H8, 2026-09-28): what TAB offers at a prompt is also a list
above the status line on the host (`CK.showCompletions`, the page's
`completions` report), with a cursor `<down>` / `<up>` and TAB move --
the candidate under it whole in the line -- and a click / double click
(`clamacsPickCompletion` -> `minibuffer-pick`); the pure layer's one
generic is `doc-show-completions` (the MUI frontend has a Listview
above the status line since 2026-10-04, shown with `MUIA_ShowMe` while
candidates are on offer -- the names as the prompt's label widened the
window; the default method keeps the echo row), and the arrows are minibuffer keys at a prompt
now, the history's when nothing is on offer.  A bundle or an `IMAGE=1`
start remakes the heap image when it is older than the binary OR than
any `lisp/*.lisp` (`host/image-stale.sh`): the binary alone was the
test once and an app built after a lisp/ change shipped the old editor.
**The minimap** (phase H9, 2026-09-28): a source view on the host has
the whole text in miniature at its right edge with the lines on screen
boxed, painted by the page (`makeMinimap`, `CK.setMinimap`); the setting
is `*minimap*` / `show-minimap` in `theme.lisp`, kept the theme's way
(View > Minimap as a third dynamic group the host editor alone lists,
`M-x clamacs-toggle-minimap`, the init file's `(show-minimap nil)`
through `init-form-persist`, the `MINIMAP` verb), and reached through
the generic `editor-apply-minimap`.  A titleless dynamic group no longer
fills its menu: the page and the Cocoa shim replace the group's own
items in place, so View keeps its Themes submenu beside the item.
**The text size** (2026-09-30): `*font-size*` / `font-size` in
`theme.lisp`, kept the minimap's way (View > Bigger / Smaller / Normal
Text Size before the groups, `C-x C-+` `C-x C--` `C-x C-0`, the init
file's `(font-size 20)`), reaching the frontends through
`editor-apply-font-size` / `editor-default-font-size`.  The host
overrides the theme's `--font-size`; the MUI frontend creates every text
object with `MUIA_Font MUIV_Font_Fixed` (the class takes a font as its
own only when the tag is among the CREATION tags), learns MUI's fixed
font's name and height at the first Setup, opens it at the wanted height
with diskfont and sets it on the closed objects inside `theme-repaint`
-- the one reopen path -- closing the previous font after.  **A
TextEditor.mcc before 15.55 ignores `MUIA_Font`** (upstream a4bfeda6b;
the Vampire has 15.50, the emulator 15.56, so the setting did nothing for
the user and passed every gate): the same font is answered as the class's
fixed-font prefs item too (`text-font-item`), and what the class draws
with is `drawn-font`, never `_font()`.  `WORKBENCH=<clone with an older
class>` on both FS-UAE scripts is the check; run it after touching the
fonts.  MUI's own
per-application settings window (`MUIM_Application_OpenConfigWindow`)
was tried the same day and taken out again: the TextEditor page's font
did not reach the text area for the user, and the window offers far more
than the editor honours.  `FONT_SIZE=24 verify/realamiga/run-lisp-editor.sh`
is the Amiga run (the marker's `shown` must be the size); `FONT_STEP=1`
is the live path (the command picked once the window is open, `shown`
the default plus a step) -- both PASS on FS-UAE's MUI 3.8 on 2026-10-22,
when the user reported the setting not working "on MUI": a report from
real hardware needs the font name and the echo area's message (`Cannot
open <font> at N pixels` names a diskfont that would not open).
**About** (2026-10-22) is `editor-show-about`: a requester with
`about-text` by default (the host), on MUI a window of its own
(`ensure-about-window`: the name in MUI's big font, version, tagline,
copyright and licence, a framed group with the editor's own Lisp
(`about-runtime-line`, `AmiLisp 0.13.0`, since 2026-12-19), the toolkit
lines and the connection, an OK button; made on first use, disposed of at exit with the
other auxiliary windows); the application object carries
`MUIA_Application_Author` / `_Copyright`.  `ABOUT=1
verify/realamiga/run-lisp-editor.sh` opens it before the typing and
photographs it.
**The cursor's shape** (2026-10-13): `*block-cursor*` / `block-cursor`
in `theme.lisp`, kept the minimap's way (View > Block Cursor as a fourth
dynamic group that EVERY frontend lists -- the default
`editor-dynamic-groups` has `:cursor` -- `M-x
clamacs-toggle-block-cursor`, the init file's `(block-cursor nil)`, the
`CURSOR` verb), T by default on both frontends since TextEditor.mcc's
own default is the block, reaching them through
`editor-apply-cursor-style`.  The host sets `data-cursor` on every page
(`CK.setBlockCursor`) and one rule in `page-head.html` makes
CodeMirror's bar a `1ch` block; the MUI frontend answers the class's
`MUICFG_TextEditor_CursorWidth` config item from `text-get-config-item`
on every text object (6 = the character's width; a bar keeps the user's
narrower prefs width, else 1) and a change reopens the windows through
`theme-repaint`, since the class reads the item at Setup.
`text-cursor-width` reads the drawn width off
`MUIA_TextEditor_CursorPosition` for `drive.rexx`.  Two titleless
dynamic groups in one menu (View's minimap and cursor items) made the
Cocoa shim anchor a titleless group on the one before it, by name: both
anchored on the menu's last item at build time and their order depended
on which was filled last.
**The screen and the fonts** (2026-12-25, `lisp/screen.lisp`, pure):
`editor-screen` (NIL, `:own`, a public screen's name), `screen-mode` and
`screen-font` (the own screen's) and `editor-font`, each kept the theme's
way.  View > Screen is a dynamic group whose objects are COMMANDS, listed
by the MUI editor alone (`editor-dynamic-groups`, which the commands ask
too, `screens-here-p`); Editor Font... is a table item on every frontend,
its pick the requester (`doc-ask-font`, `:none` = prompt instead).  MUI
side: every window is opened through `open-window`, which gives it
`MUIA_Window_Screen` (NULL = MUI's choice) -- never set
`MUIA_Window_Open` T directly -- and a change is `screen-sync`, from the
loop's housekeeping before `theme-repaint`: all windows closed, the
screen swapped with none open, all opened again.  Three rules: Intuition
takes a screen's font from memory only, so it is opened with diskfont and
held with its TextAttr until the screen is closed; a public screen cannot
be closed under another program's window, so a refused one goes to
`stale-screens` and is tried again, with a question at exit; and
`text-font-setting` is the one answer to which font the text areas want
(editor font and size together, NIL = MUI's own).  MUI 3.8 shrinks the
fonts of a window that does not fit its screen (320x200 still opens) and
never grows them again for that window object, closed and reopened or not
(measured): only a new window has the normal font.  `SCREEN=1`,
`SCREEN=small` and `EDITOR_FONT=<name>` are `run-lisp-editor.sh`'s legs.
**Files from the Finder** (2026-11-03, macOS, spec section H11): a file
dragged onto a window and a file opened through the Finder (the Dock
icon, Open With, `open -a`) both come through the shim --
`clamacs_host_on_drop` swaps the web view's class for a subclass that
takes a drag of file URLs and leaves every other drag to WKWebView
(WebKit's own answer to a file drop is to navigate the page to the
file), `clamacs_host_on_open` wraps webview's application delegate for
`application:openFiles:`, `make-app.sh` declares the document types --
and land in `host-files-opened` (`frontend-host.lisp`): visited as
`find-file` visits them, a tab in the window dropped on, the last one
active.  A FOLDER among them (since 2026-11-05; refused before) is a NEW
window with a tab for each text file directly in it
(`folder-text-files` in `files.lisp`: no subfolder, no dot file, nothing
with a NUL in its first 1024 characters, `*folder-file-limit*` = 100),
the first with the keyboard -- not a project, the files join the
perspective in front.  The files are opened only once that window's page
is up: the folder waits on the window's `pending` list as one item and
`open-folder-into` makes the documents with `*tab-window*` bound, which
`editor-make-document` reads before the active document's window; files
open already stay where they are, and a folder handed to an editor with
no document yet (a Finder start) fills the main window.  Two rules: the files a Finder START was given
are delivered DURING the launch -- inside the first `webview_create` --
so the hook goes on before it, wraps webview's delegate at
`willFinishLaunching`, and the editor keeps the paths until
`open-first-documents` makes START's documents (at a shell launch AppKit
hands over the command line's first file -- the heap image -- which the
shim leaves out); and the
page's window-focus report is its own binding, `clamacsWindowFocus`,
which never switches tabs within the active document's window -- the
Finder activates the application before it hands the file over, and the
old tab's report arrived after the new tab was active.  `host-drop-test`
is the script's drop; the drive's FINDER leg runs it and, under `APP=1`,
`open -a` against the running bundle.  GTK and Win32 take no drops yet.
Two fixes of 2026-11-06, both found with a folder's window beside the
first one: **the main window's close button** is the quit only while no
other window holds anything -- otherwise `window-close-requested` (the
one close hook every window has) marks it `:attach` and
`windows-housekeeping` hands the role to the oldest other window
(`successor-window`, `promote-window`: the panel records rewritten, the
page told `setDetached(false)`) before closing the old main as a
detached window; what depends on the main window asks at call time (the
tick binding, `host-drop-test`'s default), the application's callbacks
(the open hook, the native menu's pick) live on
`host-editor-app-callbacks` rather than the main window's list, and
Cmd-Q is `fn(-1, 0)` to the pick callback, no longer `performClose:`
on a window.  And **files are UTF-8 on the host**
(`*text-external-format*` in `files.lisp`, Latin-1 on an Amiga, decided
when the file loads): a file that is not valid UTF-8 is read as Latin-1
and the document remembers it (`doc-coding`) for the save, the string
is made with `:element-type 'character` (the runtime's plain
`make-string` is 8-bit and a store above 255 keeps the low byte), and
`json-code-char` keeps every BMP character, since the host's text holds
them now.  The drive's DETACH leg ends with the main window's close.

**An amilisp of the editor's own, unasked** (2026-11-14): on the host
and on MorphOS the editor comes up with one -- found if one is running,
started otherwise -- and on AmigaOS 3 it does not (an editor there is as
often for editing a file as for running it, and the memory is the
machine's).  `*auto-start-amilisp*` in `wire.lisp` (`:default`, `t`,
`nil`; `auto-start-amilisp-p` asks at RUN time, MorphOS having both
`:amigaos` and `:morphos`) with `CLAMACS_AMILISP_AUTOSTART=0|1` in the
environment before it.  Both frontends' `start` call `wire-auto-start`
once the wire is up, and **the editor never waits for that amilisp**: a
transport's launch is two halves, `transport-launch-begin` (run the
command, return) and `transport-launch-poll` (`:up` / `:failed` /
`:pending`, never waiting), the old blocking `transport-launch` being
the two with `transport-launch-wait` between; the transport's own client
thread watches a launch under way (the port file on the host, the port
on the Amiga) and posts one `wire-launch-poll` to the editor's task when
it is settled -- so neither event loop polls, and the MUI idle timer is
not kept up for it.  Three rules: a command given while it comes up
waits for it and never asks (`wire-connect`, `wire-launch` ->
`wire-launch-finish`; the quiet callers -- the arglist -- neither wait
nor ask); an editor quit meanwhile waits for it too, in the stopper,
since the farewell needs its port and one left behind would serve for
good; and nothing is started beside an amilisp the environment names on
another machine (`transport-auto-start-p`).  The Amiga console of a
started amilisp is `CON:.../AUTO/CLOSE/INACTIVE` (`*launch-console*`)
and its preamble loads the port's library under `*load-verbose*` NIL:
the first FS-UAE run had the console open for two `; Loading` lines, in
front of the editor and WITH the keyboard, and the typing went into it.
Now one that prints nothing puts no window up, and one that prints
never takes the keys.  `run-drive.sh` starts its first
editor with the variable at 0 (the legs before `Start amilisp` are about
an editor without one) and its second at 1 (`leg-auto-start`, and the
script checks that amilisp stopped with it); `host-keys.sh` and
`shots.sh` say 0; `AUTOSTART=1 verify/realamiga/run-lisp-editor.sh` is
the MUI leg.  A script or test that calls `start` on a host gets an
amilisp unless it says otherwise.

**Projects** (`specs/clamacs-perspectives.md`; 2026-10-14 as
perspectives, the project UI 2026-10-20): `lisp/perspective.lisp` -- a
project is a folder, and underneath a PERSPECTIVE (perspective.el's
named set of source documents with their windows, of which one is in
front, `editor-perspective`); the code keeps that word for the
mechanism, the user sees `project` (the Project menu, the
`clamacs-project-*` commands on `C-x p`, the `PROJECTS` / `RECENT`
verbs, `projects.cfg`).  Buffers outside any project live in the
`scratch` perspective (no root, never recorded, made when the first
source document needs one; `(no project)` in the menu while it has
buffers, nothing in the status line), so an editor that never opens a
project looks as it did before.  A project is `open` or recent
(`perspective-open`): Open Project (`perspective-open-project`, a folder
or its `.asd`, found by root case-insensitively, named after the one
`.asd` in the folder else the folder, `unique-project-name` on a
clash) makes or enters it -- the menu item and `C-x p o` both PROMPT
(the item has no pick, unlike the File menu's pairs; decided
2026-10-21), the line seeded with the user's home directory
(`project-home-directory`, asked when the prompt opens: on an Amiga the
`HOME` variable else `SYS:`, since amilisp's `user-homedir-pathname`
answers `PROGDIR:` there), TAB on a bare directory opening the FOLDER
requester there (`doc-ask-file`'s mode `:directory` is ASL's
`DrawersOnly`, the host shim's mode 2; `M-x
clamacs-project-open-requester` opens it straight away);
Close Project (`perspective-close`) switches
away -- the previous in `project-cycle`, else the scratch set with an
unnamed buffer -- closes its buffers, remembers their paths on it
(`pending-files`) and makes it recent; the first switch into a recent
project opens them (`perspective-open-pending`).  The first menu is
**File** now (it was `Project`).  A source document joins the
perspective in front when it is made (`perspective-adopt`, from the
document's `initialize-instance`, like its role) and leaves it when its
window closes (`perspective-forget`, from `close-document`); a tool
buffer belongs to none and is shown everywhere -- there is ONE amilisp
and one REPL (an amilisp per project was designed on 2026-10-15 and
set aside as SLIME's multiple connections; the spec's "Not done"
section), and a switch to a project tells that amilisp the folder
(`perspective-tell-root`: one `EVAL` of kind `:tell-root`, the reply
dropped, an open REPL noted).  `doc-shown-p` / `shown-documents` is
what the Buffers menu, `other-window` and the frontends' active-document
fallbacks read; `live-documents` stays everything.  The one frontend
generic is `doc-set-shown` (default nothing; the fake records it).
Three rules: a switch shows the new perspective's windows and activates
its remembered document BEFORE hiding the old one's; a perspective
entered empty gets an unnamed buffer, and closing the last buffer in
front switches to a perspective that has buffers (only when none has
does the last window's close end the editor); a question about an
unsaved HIDDEN buffer is asked in front of it (`close-document` switches
first).  The Project menu sits between View and Buffers: Open Project,
the `:recent` dynamic group as a `Recent Projects` submenu, Close
Project (`:in-project`), the switching (`:projects` enables Next /
Previous with two to cycle), and the titleless `:projects` group at the
tail (every frontend lists both).  The file (`*perspective-files*`, the
layout file's sibling, settled by `refresh-user-paths`; `project NAME`
lines, `perspective NAME` still read) is written by
`perspective-autosave` after Open, Close and a rename and at every quit
-- whenever there is a project to record or the file exists -- and that
quit writes the layout file too (`snapshot-autosave` after it in
`quit-requested`); a start LISTS it (`perspective-list-at-start`, in
both frontends' `start`, before the first window: every project recent
with its files waiting, the scratch set in front, nothing ticked) and
`clamacs-project-restore` (M-x only, with `-save` and `-rename`) reads it
eagerly.  The REPL window's TITLE names the project in front
(`repl-title`, the status line's rule `status-perspective`;
`repl-sync-title` from every change), its name staying
`*clamacs-repl*`.  Host side (phase P2, 2026-10-15): `doc-set-shown` on
a `host-document` is one `CK.showDoc(id, flag)` -- sent on a change only
-- and the page keeps a hidden document's view off the tab bar
(`refreshTabs`), never activates it on its own, and reports it under
`tabs.hidden`; `active-document`'s fallback and `doc-close-window`'s
choice of the next tab read `shown-documents`, `move-document` never
activates a hidden document (so a detached window whose tabs are all
hidden stays up, empty, and its close button attaches them hidden),
`host-panel-state :projects` is the editor's account (`current NAME of
(a|b) hidden (doc2)`), and the port's `OPEN` brings a file hidden in
another project over, as `find-file` does.  `drive.lisp` has the
PROJECTS leg and its second editor lists the file the first one's quit
wrote.  MUI side (phase P3, 2026-10-15): a hidden window is a CLOSED
window (its object, text, undo and colours kept, as the theme switch
relies on), `doc-set-shown` on an `mui-document` only marks the
document, and `shown-sync` -- from the loop's housekeeping before
`theme-repaint`, and once in `start` after the listing, never from a
hook, since `close-document` may switch perspectives from inside a
window's own event handling -- closes and opens the windows, giving a
reopened window the geometry it had (kept on the document;
`doc-geometry` answers it, so the snapshot records a hidden window where
it was), recolouring one a theme change found closed (`repaint-owed`)
and activating the active document again -- `doc-activate` on a closed
window records the request only, MUI ignores the attributes there.  The
status lines follow in `redisplay-documents` when the number of
perspectives or the name of the one in front changed.
`active-document`'s fallbacks read `shown-documents`; `shown-report`
reads the windows' open state off MUI for a drive.  `drive.rexx` has
the PROJECTS leg at its end and its second editor lists a hand-written
file; `PERSPECTIVE=1 verify/realamiga/run-lisp-editor.sh` is the
hide/show cycle on a real MUI.
**iedit** (2026-10-17, `lisp/iedit.lisp`, pure): `C-;` marks every
occurrence of the symbol at point -- whole SYMBOLS (runs of symbol
characters, as `M-.` delimits them; in code, strings and comments alike
since 2026-10-20, when the MorphOS run asked for a docstring's mention
to follow a rename -- the code's symbol tokens alone before) of the
cursor's defun, case-insensitively, or of the whole buffer when the
defun holds it once (a function's name on its defun line, a fixture
used in the tests below it; since 2026-10-20, `iedit-find` recurses
with `:buffer`); the buffer with `C-u`; whole words outside Lisp mode
-- and an edit made inside the one under the cursor is
repeated in the others.  The model is iedit's, not multiple-cursors':
one cursor, the set of occurrences, and the edit found by DIFFING the
cursor's line before and after the key (`iedit-around`, which
`run-command` and `handle-key` run inside; the host's selection path
too), so no command knows about it; an edit that changes the line
count, or lands off the cursor's line, ends the session with a message.
Four rules: while a session is on, the keys the widget would edit with
on its own (typing, BS, DEL, RET, TAB) are taken by `handle-key` and
done through the protocol, since the widget's own edit would be
invisible to the diff; the marks are one new generic, `doc-style`
(`:occurrence`, `:occurrence-current`, NIL), which both frontends turn
into colour runs of their own kind in the theme's two mark colours
(`:occurrence` / `:occurrence-current` in theme.lisp: the page's
`.ck-occurrence` underline, MUI's pens 9 and 10) -- a recolour wipes
them and `iedit-after-recolour` (from `colour-lines`) puts them back,
and the pure layer recolours a line after every mark it takes down for
good, since the NIL style is plain text.  MUI's marks were SetBlock's
underline and bold STYLES until 2026-10-20 and no use: the class's
`AddStyle` skips a block when the style AT THE CURSOR already has, or
lacks, the bit, so only the first occurrence painted got its underline
and only the first unpainted lost it (the MorphOS finding;
`vendor/texteditor/mcc/StyleOperators.c`); `undo` and `redo` inside the session
are the session's own (a log of the widget's steps per mirrored edit,
so one `C-/` takes the edit back everywhere), and past the log's start
the session ends; and an edit the session did not make (the page's own
change, `host-update`) is accounted for as an edit outside the set, an
occurrence it touches leaving the set, while each mirror checks that
its occurrence still reads as the set's text and drops it otherwise.
`M-n` / `M-p` / `M-;` are the session's keys over every keymap
(`iedit-handle-key`, for an UNBOUND key only: inside a prefix or a
`C-u` argument the state machine's reading stands), and so are `M-{` /
`M-}` / `M-H` since 2026-10-18 (widen the scope by a line at the top or
the bottom, narrow it to the cursor's defun; the scope is kept as LINES,
`iedit-region`, which hold because an edit that changes the line count
ends the session; a widened scope takes in only the new line's
occurrences, so one dropped with `M-;` stays dropped).  The keys are
the table `*iedit-bindings*` in `bindings.lisp`, which the command
listing shows marked `[iedit]` and `iedit-key-command` reads.  `C-g`
ends it with the mark, the `IEDIT` verb answers the set for a drive,
and `drive.lisp` / `drive.rexx` have an iedit leg after the keys.
Two display rules since 2026-10-23 (the MorphOS run saw the window
flash on every key and `M-n` land the occurrence on the top row):
TextEditor.mcc scrolls to every occurrence a mirror edits even under
Quiet, so the MUI `doc-call-quietly` settles the view back to the
lines it showed before the hold ends (`settle-view`, cursor sets
only, since a `Prop_First` set paints), which needs the mirror's
cursor restore INSIDE the quiet call (`iedit-mirror`); and `M-n` /
`M-p` call the generic `doc-reveal-point` after the move -- the MUI
method gives the line `+reveal-margin+` lines of context through
`reveal-top` (pure, `frontend.lisp`), the host page does that itself.
`view-top-row` is the drive's read of the view.

## The Lisp port (decided 2026-09-16, in progress)

`specs/clamacs-lisp.md`: the editor is being rewritten in Common Lisp as
its own amilisp instance, ARexx wire unchanged.  **The C editor below is
frozen (bug fixes only) and keeps shipping until the port declares
parity**; everything else in this file describes it and stays the
behaviour spec.  New editor work goes into `lisp/`:

- `lisp/` holds the editor; `lisp/load.lisp` loads it in order.  The PURE
  modules (keymap, rawkey, command, bindings, killring, minihist,
  locstack, token, sexp, indent) take no MUI and no OS types -- the same
  rule as `src/emacs`, `src/lisp`, `src/rexx` -- and are ports of those C
  modules with the C code as their specification.  `frontend.lisp` is
  the frontend protocol (generic functions on a `document`); commands
  (`commands.lisp`) are functions of `(doc arg)` written against it and
  nothing else, and `tests/fake-frontend.lisp` implements it over a
  string so they are host-tested too; `minibuffer.lisp` (a prompt is a
  continuation) and `files.lisp` extend the protocol the same way.
  `wire.lisp` (the queue to amilisp, over a transport object),
  `diag.lisp`, `port.lisp` (the editor's own verbs) and
  `introspect.lisp` (arglist, completion, `M-.`, describe / apropos /
  macroexpand; `symcache.lisp` is its cache) are pure too, tested on
  `tests/fake-transport.lisp`; a reply is a continuation in
  `wire-dispatch`, never waited for.  So are `repl.lisp` (the REPL
  window, `src/repl.c`: the transcript's two indices, the four inbound
  verbs `OUTPUT`/`READLINE`/`RESULT`/`DEBUGGER` as port verbs, buffer
  evals on the REPL thread), `debugger.lisp` and `inspector.lisp` (the
  state of the two windows and their `M-x` commands; the frontend only
  shows the state through `editor-debugger-*` / `editor-inspector-open`
  and hands row numbers back) and `replmsg.lisp` (the parsers of
  `src/rexx/replmsg.c` + `dbgmsg.c`); `tests/fake-transport.lisp`'s
  `fake-inbound` delivers what amilisp's REPL thread sends.  `menu.lisp`
  is the menu strip as data (`src/emacs/menudef.c`'s table with its
  enable rules, `menu-state` read off the editor, the port's `MENU`
  verb, `clamacs-about` -- a real command here, where C had a menu-only
  item -- and `clamacs-hyperspec` over the `doc-open-url` generic);
  `winstore.lisp` + `snapshot.lisp` are the window positions
  (`src/emacs/winstore.c` + `src/snapshot.c`: a document gets its ROLE
  when it is made, `snapshot-load` reads the layout file before the
  first window, a frontend asks `layout-place` when it creates one,
  `clamacs-snapshot-windows` reads `doc-geometry` /
  `editor-aux-windows`, `GETWINDOW` for the port).
  `transport-self.lisp` is the wire's third transport, to the editor's
  OWN image (`clamacs-connect-self` / `clamacs-connect-amilisp`,
  `wire-switch` in `wire.lisp`): EXT.DEV run in the editor on a worker
  thread, the REPL thread's inbound verbs delivered in-process through a
  wrapped `EXT.DEV:*REPL-SEND*`, `clamacs:in-editor` for code that must
  run on the MUI task; `tests/test-self.lisp` runs the real REPL thread
  with the test thread standing in for the MUI task.  Only
  `frontend-mui.lisp` may name `AMIGA.MUI`: it is the two custom classes
  and the document window, a port of `src/textclass.c` and the MUI half
  of `src/document.c` (the "Phase 1 facts" below apply to it line by
  line), plus the diagnostics, debugger and inspector windows (plain MUI
  Lists and buttons), the menu strip (`build-menustrip` before the
  application object, `menu-update` from `after-command` and after every
  mailbox drain, only changed items set) and `openurl.library` called by
  offset.  `load.lisp` loads it on an Amiga only, and takes a file's
  FASL beside it when there is one that is not older than the source (the
  release ships `lib/clamacs/` that way -- and compiles those FASLs with
  the HOST binary, so a platform choice in the editor's sources is made
  when the file loads, never with `#+amigaos`: `*init-file*` and
  `*snapshot-files*` did that wrong once, and `verify-editor-image.lisp`
  now checks both); `lisp/clamacs.lisp` runs the editor from source (`amilisp --heap
  8M --non-interactive --load Clamacs:lisp/clamacs.lisp -- file ...`)
  through `clamacs::run`, which loads the user's `S:.clamacsrc` first
  (`define-command` and `bind-key` forms; LOAD reports a broken form and
  goes on) and then `start`s on the files.  The files come after `--`:
  amilisp loads a bare argument, and what follows the separator is the
  runtime's `ext:*command-line-args*` -- also what a Workbench project
  icon becomes (AmiLisp's README, "Starting from Workbench"), so the
  editor has one path in for both.  `scripts/save-editor-image.lisp` /
  `verify-editor-image.lisp` are the heap image the release starts from
  (`amilisp --image clamacs.img --non-interactive --eval "(clamacs::run)"
  -- file ...`).
- `verify/realamiga/run-lisp-editor.sh [040|020]` is the Lisp editor's
  FS-UAE smoke run: it types a defun with `sendkey`, saves and closes
  the buffer with `C-x k` (the last window's close is the exit), and
  the saved file must equal what the same keys produce on the host
  under the fake frontend (`verify/realamiga/lisp-editor-keys.lisp` is
  the one list of keys).  It runs the editor with `*exit-trace*` on and
  reads `T:clamacs-exit.log` back: a window dispose that signalled, or
  a teardown that did not reach "application disposed", fails the run
  (`quit.rexx` makes the same check at the end of the drive run).  Run
  it after touching `frontend-mui.lisp`.
- `verify/realamiga/run-lisp-drive.sh [040|020] [PHASE]` (`make -f
  Makefile.cross test-lisp-amiga`) is the Lisp editor's acceptance run:
  a target amilisp with its port, the editor on `sample.lisp`, and the
  SAME `drive.rexx` as the C editor with `PHASE n` (5, the default: all
  of it, 124 `OK` lines on 2026-09-20) selecting the legs the port has
  reached, and `LISP <amilisp>` naming the binary the snapshot leg
  starts its second editor with (without it the leg starts the C
  binary); then the shipped macro and `quit.rexx`.  The script checks
  the log itself.  Run it after touching `wire.lisp`, `port.lisp`,
  `introspect.lisp`, `repl.lisp`, `debugger.lisp`, `inspector.lisp`,
  `menu.lisp`, `snapshot.lisp`, `transport-arexx.lisp`,
  `transport-self.lisp` or the event loop.
  It needs the superproject's `build/cross/amilisp`, rebuilt after a
  runtime change -- a stale one is the first suspect for a red leg.
- `tests/test-*.lisp` are their tests (the C cases plus what C missed),
  `tests/framework.lisp` the `deftest`/`is`/`is-equal` framework.
  `make test-lisp` runs them under the superproject's
  `../build/host/amilisp` (skipped with a NOTE when it is not built) and
  `make test` includes it; `CLAMACS_TEST=keymap` runs one file.  It
  must pass before a commit that touches `lisp/`.  `tests/framework.lisp`
  points `*perspective-files*` and `*snapshot-files*` at temp paths for
  the whole suite (since 2026-10-15: a test's quit wrote the developer's
  real `~/.clamacs-perspectives.cfg`); a test that lets `refresh-user-paths`
  run binds all three path variables first.  `make
  test-lisp-gc-stress` runs the same suite with a compaction at every
  allocation (`../build/host-gcstress/amilisp`), but **that is AmiLisp's
  gate, not ours** (decided 2026-10-15): pure Lisp cannot fail it on its
  own, what it finds are collector bugs with the editor as the corpus,
  and with the Immix build it takes near two hours.  AmiLisp runs it
  when the runtime changes; a clamacs commit never waits for it.
- The verdict is the LAST LINE (`CLAMACS-LISP-TESTS: PASS`), never the
  exit code: amilisp's `LOAD` recovers form by form and a script exits 0
  after a reader error, so `tests/run-lisp-tests.sh` also fails on any
  `ERROR` line.  All test files share the `CLAMACS` package; `deftest`
  refuses a name a second file already used.
- Conventions: a buffer is a `SIMPLE-STRING`, a position a character
  index, "not possible" is `NIL` (never -1); scans are declared `SCHAR`
  loops (the runtime's string-scan opcodes), never generic sequence
  functions on a per-key path, and stacks are lists (`PUSH`/`POP`), not
  per-call vectors.  A command is a symbol (`define-command`), a key a
  fixnum, a keymap an `EQL` hash table.
- The runner gives amilisp a private, empty FASL cache
  (`AMILISP_FASL_CACHE_DIR`): `LOAD`'s cache is keyed by a file's own
  mtime plus, since FASL v35, the layouts of the `DEFSTRUCT`s it inlined
  (a changed struct recompiles the dependents) -- but a changed macro or
  inline function in another file still leaves cached dependents stale.
  It also means the GC-stress leg COMPILES everything under stress,
  which is how it found the runtime's pre-scan GC bug on 2026-09-17.  A
  test that fails only in the suite, or only outside it,
  after a macro or inline function changed in another file: suspect a
  cache first (`--no-fasl-cache` to confirm).
- A wrong answer from conforming CL code is an amilisp bug: reduce it,
  fix it in the superproject under its gates, never work around it here.

## Architecture decisions (2026-09-08)

- **Two processes.** The editor is native C, the Lisp lives in `amilisp`.
  Reasons: editor redisplay and buffer edits must not run as bytecode on a
  14 MHz 68020, a GC pause must not freeze the editor, and a crash in either
  half must not take down the other. This is the SLIME model, not the Emacs
  or Lem model. Do not move editor logic into Lisp.
- **MUI, not plain Intuition or ReAction.** MUI is the one toolkit native on
  both targets, gives the application an ARexx port for free, and its custom
  classes are the right hook for the text area. ReAction is OS 3.2/OS4 only.
- **The text area is a private subclass of `TextEditor.mcc`.** Created at
  runtime with `MUI_CreateCustomClass(NULL, "TextEditor.mcc", ...)`, so it
  uses the class installed on the user's system (bundled in the AmigaOS 3
  release archive; MorphOS ships it). The Emacs layer — prefix keys
  (`C-x`, `M-x`, `C-c`), the command table, minibuffer, kill ring, Lisp
  indentation on Return, sexp navigation on exported lines — lives in the
  subclass's `MUIM_HandleEvent` override and falls through to the superclass
  for anything unbound. **Never fork or build the class** unless a gap needs
  its internals; then contribute upstream, or ship a *renamed* class so it
  cannot collide with the copy YAM depends on.
- **`vendor/texteditor` is headers, docs and demo only.** It is not built.
  `vendor/texteditor/include` provides `mui/TextEditor_mcc.h`,
  `libraries/mui.h`, the muimaster protos/inlines and the SDI headers
  (`SDI_compiler.h`, `SDI_hook.h`) — dispatchers written with the SDI macros
  compile unchanged for 68k and MorphOS. No MUI developer kit is needed.
- **Same-buffer split windows are out** (one TextEditor object is one text).
  Multiple windows and documents instead.

## The wire: amilisp's ARexx port

`(require "amiga/arexx") (amiga.arexx:start)` in the user's `S:.amilisprc`
opens port `AMILISP` (a second instance takes `AMILISP.1`, ...; before
0.12 the port was `CLAMIGA`, and the scans here still try those names
after the new ones -- `*amilisp-port-names*`, `ck_rexx_find_port`, the
shipped macro).  The Lisp-level names followed the runtime's on
2026-10-14: the implementation package is `AMILISP` (`CLAMIGA` stays a
nickname, new code says `amilisp::`), the runtime's environment variables
are `AMILISP_*` (`AMILISP_GC_STRESS`, `AMILISP_FASL_CACHE_DIR`, ...; the
runtime reads an unset one under `CLAMIGA_*` too), the editor's own are
`CLAMACS_AMILISP`, `CLAMACS_AMILISP_TOKEN`, `_BIN`, `_HEAP`
(`amilisp-getenv` reads the `CLAMACS_CLAMIGA...` spelling as the
fallback), and the init file's variables are `*amilisp-heap*`,
`*amilisp-options*`, `*amilisp-port-names*`, `*amilisp-default-address*`
-- each old `*clamiga-...*` name is a symbol macro for the new one, so a
`setq` of it in an old `S:.clamacsrc` still takes effect.  `#+clamiga`
and `#+cl-amiga` stay: the features are all four of `:amilisp`,
`:amicl`, `:clamiga`, `:cl-amiga`.  Served by
its own thread, so it answers while the REPL is busy. Commands today:
`PING`, `VERSION`, `LOAD <file>`, `COMPILE-FILE <file>`, `EVAL <form>`,
`IN-PACKAGE <pkg>`, `LASTRESULT`; a string starting with `(` is evaluated.
Diagnostics come back as `file:line: ERROR: message` lines plus a summary.
Phase 2 added `ARGLIST`, `COMPLETE`, `DESCRIBE`, `APROPOS`,
`SOURCE-LOCATION`, `MACROEXPAND[-1]`; phase 3 (2026-09-10, both halves)
added `REPL-ATTACH <port>`, `REPL-EVAL`, `REPL-INPUT`, `REPL-INTERRUPT`,
`REPL-DETACH`, with amilisp's REPL thread sending `OUTPUT`, `READLINE` and
`RESULT <rc> <pkg>` commands *to the editor's port* -- see the spec's
phase 3 section for why the editor never holds a reply.  `REPL-LOAD
<file>` (2026-10-22) is `C-c C-k` / `C-c C-l`: a LOAD on the REPL thread,
so what the file prints streams into the transcript while it loads (the
port's `LOAD` captured it and the editor saw it only when the file's last
form returned -- after a window the file opened was closed again) and the
port stays free for the arglist and `C-c C-b`; its errors stay rows,
LOAD going on with the next form, never the debugger, and `RESULT`
carries them as the `LOAD` reply did (`repl-load-from` in `repl.lisp`,
`%repl-run-load` in AmiLisp's `lib/dev-repl.lisp`).  Phase 4
(2026-09-11) added `REPL-ATTACH <port> DEBUG`, under which an unhandled
error parks the REPL thread on the erring stack and sends `DEBUGGER
<level> <pkg>` (condition and restarts in the body) to the editor, which
then asks `BACKTRACE`, `RESTARTS`, `FRAME <n>`, `FRAME-EVAL <n> <forms>`,
`RESTART <n>`, `ABORT`, `CONTINUE` (a `DEBUG` attach also switches the
m68k JIT's shadow frames on, else natively compiled functions are missing
from the backtrace); plus `INSPECT <form>`, `PART <n>`, `POP`,
synchronous on the handler thread over the new `ext:inspect-parts`
builtin.  On the editor side the inbound commands arrive through
`MUIA_Application_RexxHook` (the raw `RexxMsg`, no ReadArgs), parsed by
`src/rexx/replmsg.c` and acted on by `src/repl.c`, `src/debugwin.c` and
`src/inspectwin.c`; `src/rexx/dbgmsg.c` reads the reply lines.

Protocol facts the client must respect:

- Return codes are the ARexx severity ladder: 0 ok, 5 warnings, 10 errors,
  20 unusable. ARexx only carries `RESULT` with rc 0 — a failing command's
  text is fetched with `LASTRESULT`.
- Replies are capped at 8 KB, truncated on a line boundary.
- One message in flight per port. **Send RexxMsgs asynchronously** (PutMsg,
  keep the MUI event loop running, handle the reply at the editor's reply
  port). Never block the UI on a reply — a long compile, and later the
  REPL streaming design, depend on it.
- The command layer is portable Lisp in AmiLisp (`lib/dev-commands.lisp`,
  package `EXT.DEV`, `define-command`), host-tested by
  `tests/test_dev_commands.sh`. **New commands are commits in AmiLisp**
  under its gates, never editor-side workarounds.

## Phase 1 facts worth knowing before you touch the MUI layer

Each of these cost a debugging cycle; `specs/clamacs-ide.md` has the full
list under "Answered during phase 1".

- MUI 3.8 is `muimaster.library` **19**.  The vendored `libraries/mui.h`
  says `MUIMASTER_VMIN` is 20, which would refuse to run on the target.
- **A timer input handler's `ihn_Millis` is plain milliseconds on MUI
  3.8**; the header's `MUIIHNF_TIMER_SCALE10/100` flags are newer and
  ignored there, so "3 units of 100 ms" was a 3 ms timer: the arglist
  tick fired 38 times a second and took the CPU while nobody typed
  (95 % on a 68040, 2026-09-30, in both editors since phase 2).  Also:
  with any timer handler up MUI wakes the application loop about 60
  times a second whether the handler is due or not, so what the loop
  does per wake (`housekeeping`) must be a comparison, not work -- the
  dynamic menus are brought in step only after a wake that ran editor
  code (`mui-editor-activity`).  Since 2026-10-01 (20 % of a real
  68040 gone in a resting editor) **the timer is up only while there is
  work**: the loop puts it up after a wake that ran editor code
  (`arm-idle-timer`), a tick marks it idle once the display is in step
  and no arglist is pending (`arglist-idle-pending-p`), and the loop --
  never the tick -- takes it down.  And **what follows a key but is not
  the edit is held back until the keys rest** (`redisplay`, from the
  first tick that saw no activity, 150 ms): the notification hooks only
  note the changed lines and the moved cursor, `after-command` only
  counts; the colours, the paren highlight, the status line and the
  menus are brought in step once for however many keys came between.
  `verify/realamiga/run-cpu-idle.sh` measures it (a priority -5 meter
  task beside the editor, the loop's own account through
  `loopstats.rexx` -> `loop-stats-report`) and fails when a resting
  editor's idle tick still fires (or its loop wakes more than the 13
  times a second Intuition's ticks cause); run it after touching
  the event loop, the input handlers or anything that runs per tick.
  The pure layer's part: what a keystroke scans starts at the cursor's
  defun (`doc-context-from-defun`, the NEAREST `(` in column 0; the old
  200-line window is `doc-context-window`, kept for indentation and as
  the paren match's second look), `show-paren` reads one character
  before it reads any context, and `*syntax-colouring*` /
  `*paren-matching*` (`theme.lisp`'s `syntax-colouring` /
  `paren-matching`, kept the minimap's way) switch the two off.
- **The two Lisp class dispatchers see only the methods they list**
  (`text-dispatcher-methods`, `mini-dispatcher-methods`, handed to
  `mui:create-custom-class :methods`; 2026-10-04).  MUI sends a text
  object some thirty methods per typed character and all but the key
  event were Lisp callbacks that only passed them on; the runtime now
  hands an unlisted method to the superclass natively.  A method added
  to a dispatcher's `cond` must be added to its list, or it never
  arrives.  `loop-stats-report` shows what each class was sent and how
  much of it never entered Lisp.
- **A key release and a qualifier key's press are answered 0 at the top
  of `text-handle-event`** (`rawkey-press-p`, pure; 2026-10-04): of the
  768 key events of the typing run 295 were keys, and each of the others
  was decoded, cost an `OM_GET` on the window and counted as editor
  activity.  The mini's handler asks the window for its active object
  only for a press while a prompt is open.  `loop-stats-report`'s `keys
  handled` row beside the `MUIM_HandleEvent` one is the account.
- **The rest tick is staged, and the package is not scanned per edit**
  (2026-10-04).  The first tick after the keys rest repaints the
  documents (`redisplay-documents`), the second brings the menus in step
  (`redisplay-menus`, `mui-editor-menu-activity`) and looks the arglist
  up; the once-a-second repaint under continuous typing leaves the menus
  alone.  `redisplay` (a return id, no timer) still does both at once.
  `doc-package-cached` keeps the package with the line that names it and
  believes it while the cursor is between that line and the one it was
  scanned from, the name's line reads as it did, and no line an edit
  touched mentions `in-package` -- so **whoever counts an edit
  (`doc-edit-serial`) must report its lines to `package-note-edit`**
  (`note-text-changed` does; the MUI hook counts and
  `redisplay-document` reports); a lookup that finds the serial ahead
  of the last report scans.  A scan reads the buffer down to the
  cursor's line, no further.
- The C editor's ARexx port is `CLAMACS.1` on the first instance, not
  `CLAMACS` (MUI numbers the port it builds from `MUIA_Application_Base`);
  the Lisp editor's is `CLAMACS`.  Clients scan, as they do for `AMILISP`.
- Export with `MUIV_TextEditor_ExportHook_NoStyle`.  The `Plain` hook writes
  colour escapes into the text, which breaks saved files and desynchronises
  every offset from `MUIA_TextEditor_CursorIndex`.
- `SetBlock` marks the buffer changed; save and restore `HasChanged` around
  anything that only paints.
- MUI takes an ARexx command hook's **return value** as the command's return
  code, so every hook returns `LONG 0` explicitly.
- Never dispose a window from a notification hook: `ck_doc_close()` retires
  it and `ck_app_reap()` disposes of it from the input loop.
- MUI hands a `RAWKEY` to **every** object registered for it, not only the
  active one.  Both custom classes check `MUIA_Window_ActiveObject` first
  (TextEditor.mcc does the same), else the text object eats the
  minibuffer's TAB and C-g.
- A bare `MUIM_HandleEvent` override on a TextEditor.mcc (or `String`)
  subclass is **never called**: MUI coerces input to a handler node's
  `ehn_Class`, which the class sets to `cl` in its own Setup -- the
  superclass, once reached via `DoSuperMethodA`.  Each subclass registers
  its **own** node (`ck_add_handler`) naming its own class at priority 1, so
  the Emacs layer runs first and returns 0 (not the superclass) to let the
  class's node edit.
- `TAB`/`RET`/`ESC` are also MUI's `GADGET_NEXT`/`PRESS`/`GADGET_OFF`+
  `WINDOW_CLOSE`, acted on at the window level regardless of the handler.
  The text object disables them via `MUIA_Window_DisableKeys` in
  `MUIM_GoActive` (the class already disables `GADGET_NEXT`); the minibuffer
  keeps `TAB` for completion the same way.  Else `ESC` drops the focus and
  `RET` fires the default gadget.
- Synthetic key injection (`sendkey`) into the `String` minibuffer holds
  focus for one key then MUI deactivates it, so raw `M-x <name> RET` is not
  testable that way -- a harness limit, not an editor bug.  The port's
  `KEY` command types into an open minibuffer and `RET` accepts it (the
  gadget's job, done above it), so `KEY M-x`, a name, `KEY RET` works from
  a macro and the phase-2 prompts are driven that way in `drive.rexx`.  A
  modifier must be injected as a real qualifier-key press bracketing the
  key, not just an `IEQUALIFIER` bit.
- TextEditor.mcc floor is **15.29** (`SetBlock`).  `ck_classes_create()`
  reads a bare object's `MUIA_Version` (YAM's method) and refuses below it.
- The port's `KEY` command stops *above* the raw-key decoder.  Real key
  events come from `verify/realamiga/sendkey` (built by `make -f
  Makefile.cross amiga`), and `drive.rexx`'s raw-key leg is what verifies
  Alt-as-Meta.  On a DOS command line `<` and `>` must be quoted.
- The editor's own port name is not an attribute: `ck_rexx_own_port()`
  scans `CLAMACS`, `CLAMACS.1`, ... for the port whose `mp_SigTask` is
  this task.  `REPL-ATTACH` needs it.
- The port's `INSERT` bypasses the Emacs layer, so in the REPL window a
  macro must `EVAL end-of-buffer` before `INSERT`, or the text lands in
  the transcript wherever a `GOTOLINE` left the cursor.
- The echo area is a page group (message line / prompt + input), see the
  spec's Emacs-layer section.  `MUIM_Group_ExitChange` on the prompt row
  leaves the `String` inactive: `ck_doc_set_label()` re-activates it.  A
  page switch repaints only what the new page's objects cover, so the
  `Text` objects fill the row (`MUIA_Text_SetVMax` FALSE).
- An ACTIVE MUI `String` edits its keys through its string edit hook
  *before* the window's handler list is consulted, so the mini class's
  handler node never sees `TAB`, `C-g` or `Alt-x` on a real keyboard.
  The mini object therefore also sets `MUIA_String_EditHook`.  MUI
  ignores that hook's result and runs the class's own hook next on the
  same `SGWork`, so a taken key is rewritten into a key release, and the
  action is deferred with `MUIM_Application_PushMethod` (`CKM_MiniKey`)
  because the class's hook may write its work buffer back over a
  `MUIA_String_Contents` change.  `ck_doc_minibuffer_binds()` is the one
  list of minibuffer keys.  Only hardware shows any of this: `run-drive`
  passes `HARDWARE` to `drive.rexx` for that leg.  **And MUI 3.8 runs
  that hook on input.device's task** (an active `String` is an
  Intuition string gadget), which a C hook never notices and a Lisp one
  cannot survive: amilisp answers a callback from a non-Lisp task with 0
  without running it, silently unless `(ext:%ffi-foreign-task-calls)`
  is asked (the Vampire's finding B, 2026-09-18: 8 keys typed, counter
  8).  The Lisp port's hook is therefore the runtime's native
  `mui:make-string-key-hook`, fed a table of raw keys that
  `mini-hook-entries` decodes from the keymap once
  (`minibuffer-ever-binds-p` + Meta-character), pushing the key to the
  mini object as `CKM_MiniKey`; `mui:string-key-hook-stats` on a
  document's hook says whether MUI called it and whether it matched.

## Phases

1. **Editor MVP**: MUI app, TextEditor subclass with Emacs keys, minibuffer,
   isearch, kill ring, ASL open/save; Lisp mode locally (paren match,
   indentation table, colouring via `MUIM_TextEditor_SetBlock`); ARexx
   client for LOAD/COMPILE-FILE/EVAL/IN-PACKAGE with a clickable error list;
   the editor's own ARexx port (MUI application rexx commands). If no port
   is found, launch amilisp and wait for the port.
2. **Introspection** (AmiLisp side): `ARGLIST`, `COMPLETE`, `DESCRIBE`,
   `APROPOS`, `SOURCE-LOCATION`, `MACROEXPAND` as EXT.DEV commands, plus
   docstring storage in the compiler. Editor: arglist in the status line,
   completion, jump to definition, describe window.
3. **REPL window** (done 2026-09-10): output streamed to the editor's
   port during EVAL, read requests the other way, a dedicated REPL thread
   in amilisp so the port stays responsive.  `C-c C-z` opens
   `*clamacs-repl*`; `src/repl.c` is the editor half.
4. **Debugger and inspector windows** (done 2026-09-11): the REPL attaches
   with `DEBUG`; an unhandled error at the prompt opens the debugger
   window (restarts, backtrace, locals, eval-in-frame) fed by amilisp's
   parked REPL thread, `C-c I` opens the inspector.  The window's buttons
   are also `M-x clamacs-debugger-*` / `clamacs-inspector-*` commands, so
   the port drives them.  Buffer evals (`C-c C-c`, `C-x C-e`, `C-c C-r`,
   `C-c C-e`) run on the REPL thread too (2026-09-14, `ck_repl_eval_from`
   in `src/repl.c`): the REPL is attached on demand -- its window opens
   but the buffer keeps the focus -- output goes to the transcript, the
   values to the buffer's echo area, the prompt's package is left alone,
   and an error opens the debugger window exactly as at the prompt, its
   echo lines going to that buffer.  The handler thread's `EVAL` is for
   macros and the port, not for keys.  A `DEBUG`
   attach turns amilisp's JIT shadow frames on so natively compiled
   functions show in the backtrace.  The first hardware run found an
   amilisp JIT bug (a throw lost when it unwound through a cleanup holding
   a nested `unwind-protect`; fixed in AmiLisp's
   `src/jit/runtime.c`, pinned by `tests/amiga/dev-repl-tests.lisp`) --
   when a restart "does nothing" on the Amiga but works on the host, run
   that test file straight on the box before blaming the editor.
5. **Menu strip** (2026-09-11): one application-wide
   `MUIA_Application_Menustrip` built from the host-tested table in
   `src/emacs/menudef.c`; an item carries its command id in
   `MUIA_UserData` and the `MUIA_Application_MenuAction` hook runs it
   through `ck_doc_run_command()` on the active document, so the menu is
   a third entrance to the command table, never a second implementation.
   Enable state is polled by `ck_menu_update()` (called after commands,
   edits, activations, replies and `DEBUGGER` messages; only changed
   items are set).  The port's `MENU <name> [STATE]` drives and inspects
   it for `drive.rexx`.  Add a command to the menu by adding a row to
   the table; `tests/test_menudef.c` checks the key shown really runs it.
   Help > Common Lisp HyperSpec (`clamacs-hyperspec`, 2026-09-14) opens
   the URL through `openurl.library` (`src/url.c`, which declares the
   one entry itself: no toolchain ships the OpenURL headers), and shows
   the address in a requester when the library is missing.
6. **Window positions** (2026-09-12): `clamacs-snapshot-windows`
   (Windows > Snapshot Windows) writes every open window's geometry to
   `ENVARC:Clamacs/windows.cfg` + `ENV:`, keyed by role (`doc1`, `doc2`,
   ... for file windows by the lowest free slot, `repl`, `description`,
   `errors`, `inspector`, `debugger`); `src/snapshot.c` reads the file
   at startup and every window is created with `TAG_MORE` into the tags
   `ck_snapshot_tags()` fills.  The store (`src/emacs/winstore.c`) is
   data, host-tested.  **The windows carry no `MUIA_Window_ID` on
   purpose**: MUI's own snapshot would override the editor's, and MUI
   3.8 has no way to take one from code.  The port's `GETWINDOW`
   answers `role left top width height` for `drive.rexx`, whose leg
   snapshots, checks the file, then starts a second editor against a
   hand-written file and reads where it came up.

## Build and toolchain

- There is no toolchain in this repository: `Makefile.cross` uses the
  superproject's `../tools/m68k-amigaos-gcc/prefix` (AmiLisp's
  `tools/setup-toolchain.sh` installs it; a nested copy would make a
  recursive clone of AmiLisp fetch the toolchain sources twice).
  `TOOLCHAIN=...` points a standalone clone at any install.
- Mirror AmiLisp's flags: `-noixemul -mcpu=68020 -std=c99 -Os
  -fomit-frame-pointer`, link with `-s`. This gcc **miscompiles at -O2**
  (flexible-array pointer arithmetic) and `-flto` is broken — stay at `-Os`,
  no LTO.
- C89/C99 only. Sized integers (`uint32_t`, `int32_t`), no `size_t` or
  pointer-sized fields in anything that crosses the OS boundary.
- MorphOS build: native on the box (`make -f Makefile.mos`, the SDK's gcc),
  as AmiLisp does -- there is no PPC cross-compiler on the Mac.
  `Makefile.mos` mirrors the TextEditor.mcc demo's MorphOS flags and leaves
  `muistubs.c` out (its `&tag1` trick is m68k-only; the SDK supplies the
  varargs entry points).  First built on the box 2026-09-11; `run-drive`
  passes there.  Two MUI 4 differences bit: window activation is
  reported late (so the app tracks its active document itself,
  `ck_doc_activate()`), and an active `String`'s keys never reach
  `MUIA_String_EditHook` but come through the subclass's
  `MUIM_HandleEvent` twice, once per handler node, so the mini class
  hands the second visit to the superclass -- the spec's "Still open"
  list has the details.

## Testing

- Unattended FS-UAE runs follow AmiLisp's `verify/realamiga/run-fs-uae.sh`
  pattern (watchdog, auto-quit). The amilisp runtime is the superproject:
  the `AmiLisp:` volume mounts `..` (the AmiLisp checkout), and the
  integration leg reads its `build/cross/amilisp` (`make -f Makefile.cross
  amiga` up there first; without it the leg is skipped with a NOTE). The
  emulator assets (the aos3 Workbench with MUI + TextEditor.mcc, and
  FS-UAE.app) are not tracked in git; `run-fs-uae.sh` takes them from the
  superproject too (`EMU_DIR` overrides; `AMILISP_DIR` points the runtime at
  another checkout; a standalone clone falls back to `../amilisp`, then `../cl-amiga`, for both).
  The `.fs-uae` configs carry the same two paths as absolute
  `hard_drive_1`/`hard_drive_2` entries and must agree with them.
  amilisp's FASL cache lives on that Workbench image (`S:amilisp/faslcache`)
  and is validated by source mtime, so after a fresh clone or a pull of the
  superproject the first run compiles the port's library from source: that needs
  the `stack 128000` the boot scripts set (at 65000 the reader's guard fires
  before the port opens, and the leg is silently skipped) and a minute or two
  of startup.  When the leg is skipped, the log ends with `amilisp.log` and a
  `status` process list that say whether amilisp was still compiling or dead.
  A fixture the run *saves* (`clamacs-load-buffer` saves first) gets an
  FS-UAE `.uaem` metadata file pinning the date the Amiga sees, so a later
  host edit loads the cached old contents: `run-fs-uae.sh` deletes
  `verify/realamiga/*.uaem` before each run for that.
  `quit.rexx` ends the run: it quits the editor, waits for its port to go,
  then sets the flag `arexx-host.lisp` waits on through every `AMILISP`
  port it finds, and the host stops its port and exits.  Never let an
  amilisp exit with its port thread alive: the process `_exit`s around the
  thread, which stays on the public port with the VM torn down, and the
  next message to it crashes the task while the sender (and the box agent
  behind it) waits forever.  `amiga.arexx:start` now registers `stop` as an
  exit hook for exactly that.
- Real hardware: the `vamp` (Vampire, AmigaOS 3) and `mos` (MorphOS) MCP
  servers, see AmiLisp's memory notes for the workflow.  When the MCP
  config is stale (or, as in this checkout, absent),
  `~/Development/MySources/amimcp/server/amiga.py` (`Amiga(host,
  token=...)`: `exec_command`, `write_file`, `arexx`, `input_script`)
  drives a box directly.  `verify/realamiga/run-drive` is the whole
  phase-1 run for a box that is up: `Assign Clamacs:` to a drawer with the
  checkout's `build/amiga/`, `verify/realamiga/` and `examples/arexx/`,
  an amilisp with its `lib/` under `Clamacs:amilisp/`, then `Run >NIL:
  Execute Clamacs:verify/realamiga/run-drive` and wait for
  `build/amiga/drive-done`.  Passed on the Vampire 2026-09-08 (phase 1,
  raw-key leg included) and 2026-09-11 (phases 1-4, 93 `OK`).  The
  `Clamacs:` assign and the box's DHCP address do not survive a reboot:
  re-assign, and scan the LAN for the agent port if the old address is
  silent.  On the MorphOS box the same layout lives under
  `Work:DevelAdd/Sources/clamacs` (a tarball of `src/`, `Makefile.mos`
  and the vendored headers, built with `gg:bin/sh` + `make -f
  Makefile.mos`; `build/amiga/clamacs` is a copy of the PPC binary so
  `run-drive` finds it), with an amilisp built from the phase-4 branch
  under `Clamacs:amilisp/`; `run-drive` passed there 2026-09-11 (93
  `OK`).  Warm amilisp's FASL cache on that box before a run (a
  `--load` of a file that requires `amiga/arexx`), since `run-drive`
  waits 15 s for the port.  The box agent has one command slot: a
  message to an editor that is not answering its port wedges it until
  someone touches the box, so check `status` and the port list before
  every `ADDRESS 'CLAMACS.1'`.  And never `IF EXISTS <volume>:` for a
  volume AmigaOS 3 may not have -- the "please insert volume" requester
  parks the script.
  `verify/realamiga/run-lisp-drive` (`Execute ... PHASE n`) is the same
  run for the Lisp editor (the cross-built amilisp under
  `Clamacs:amilisp/`, `lisp/` in the drawer): it warms the FASL cache
  with `warm.lisp`, deletes `T:clamacs-exit.log` first so `quit.rexx`
  reads this run's log, and runs `drive.rexx HARDWARE PHASE n`.  **On a
  Vampire about every second launch of amilisp loses memory stores**
  (the 68080 defect, AmiLisp's README "CPU store self-test"): `drive.rexx`
  asks both ports for `:CPU-LOST-STORES` before driving anything and ends
  such a run with a FAIL that names it -- the run is void, start it
  again; never hunt a red leg on a launch the self-test flagged.
- **Pauses in the ARexx drive scripts go through `sendkey WAIT <ticks>`**
  (a C `Delay()`), not rexxsupport.library's `DELAY()`.  In September 2026
  every external ARexx function call on the real A4000/A1200 zeroed
  Intuition's screen-font record and no MUI window would open afterwards;
  the cause was Roadie 1.3.7 registered as an ARexx function host, fixed by
  Roadie 1.4.  If MUI windows ever stop opening on a box, that record
  (`sc_Font`'s TextAttr, values in `ENV:sys/font.prefs`) is the first
  thing to check.
- LF line endings are forced by `.gitattributes`.
