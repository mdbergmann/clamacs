;;;; test-menu.lisp -- the menu strip as data (the cases of
;;;; tests/test_menudef.c), the port's MENU verb on the fake frontend
;;;; (drive.rexx's menu legs), and the two Help items.
;;;;
;;;; Three promises the table makes, each checkable on the host:
;;;;   - every item names a real command, and no command is listed twice;
;;;;   - the key shown in an item's shortcut column really runs that
;;;;     command, fed through the real state machine against the real maps
;;;;     -- a rebinding that forgets the menu fails here, not on an Amiga;
;;;;   - the enable rules answer as menu.lisp documents them.

(in-package :clamacs)

(defun resolve-keys (keys local)
  "The command KEYS runs against the global map and LOCAL, or NIL."
  (let ((st (make-keystate (global-keymap) local))
        (result nil) (command nil))
    (dolist (key (split-key-sequence keys))
      (multiple-value-setq (result command) (keystate-feed st key)))
    (and (eq result :command) command)))

;;; --- the table -------------------------------------------------------------

(deftest menu-table-is-well-formed
  (let ((entries (menu-entries))
        (seen '()) (titles 0) (items 0))
    (is-equal (menu-entry-kind (first entries)) :title)   ; the first entry opens a menu
    (loop for (e next) on entries
          for i from 0
          do (ecase (menu-entry-kind e)
               (:title
                (is (and (stringp (menu-entry-title e)) (string/= (menu-entry-title e) "")))
                (incf titles))
               (:bar
                (is (null (menu-entry-title e)))
                ;; A bar never opens or closes a menu.
                (is (and (> i 0) (not (eq (menu-entry-kind (nth (1- i) entries)) :title))))
                (is (and next (member (menu-entry-kind next) '(:item :dynamic)))))
               (:item
                (is (and (stringp (menu-entry-title e)) (string/= (menu-entry-title e) "")))
                (let ((command (menu-entry-command e))
                      (pick (menu-entry-pick e)))
                  (is (command-name command))            ; a real command
                  (is (find-command (command-name command)))
                  (is (not (member command seen)))       ; listed once
                  (push command seen)
                  ;; A mouse command of its own is a real one too.
                  (when pick
                    (is (command-function pick))
                    (is (not (eq pick command)))
                    (is-equal (menu-entry-picks e) pick))
                  (unless pick
                    (is-equal (menu-entry-picks e) command)))
                (is (member (menu-entry-rule e) *menu-rules*))
                (is (member (menu-entry-map e) '(:global :lisp :repl)))
                (incf items))
               (:dynamic
                ;; The place of a group made at run time without a title:
                ;; the tail of its menu, right after its title or after a
                ;; bar closing the menu's own items (the Buffers menu;
                ;; View's text sizes, then its themes, its minimap item,
                ;; its cursor item; the Project menu's open projects).  A
                ;; titled group is a submenu and sits among the items
                ;; (Recent Projects after Open Project).
                (unless (menu-entry-title e)
                  (is (and (> i 0) (member (menu-entry-kind (nth (1- i) entries)) '(:title :dynamic :bar))))
                  (is (or (null next) (member (menu-entry-kind next) '(:title :dynamic)))))
                (is-equal (menu-entry-title
                           (find :title (reverse (subseq entries 0 i)) :key #'menu-entry-kind))
                          (ecase (menu-entry-dynamic e)
                            (:buffers "Buffers")
                            (:themes "View")
                            (:screen "View")
                            (:minimap "View")
                            (:cursor "View")
                            (:projects "Project")
                            (:recent "Project"))))))
    (is-equal (count :dynamic entries :key #'menu-entry-kind) 7)
    (is-equal (menu-count) (length entries))
    (is-equal titles 10)
    (is (> items 30))
    ;; View sits between Windows and Project, Project before Buffers;
    ;; View's text-size items come before its groups; the Project menu
    ;; opens with Open Project, its Recent submenu and Close, then the
    ;; switching, then the open projects at its tail.
    (is (< (position "Windows" entries :key #'menu-entry-title :test #'equal)
           (menu-find 'clamacs-increase-font-size)
           (menu-find 'clamacs-decrease-font-size)
           (menu-find 'clamacs-reset-font-size)
           (menu-find 'clamacs-editor-font)
           (menu-find 'clamacs-default-editor-font)
           (menu-find-dynamic :screen)
           (menu-find-dynamic :themes)
           (menu-find 'clamacs-project-open)
           (menu-find-dynamic :recent)
           (menu-find 'clamacs-project-close)
           (menu-find 'clamacs-project-switch)
           (menu-find 'clamacs-project-next)
           (menu-find 'clamacs-project-previous)
           (menu-find 'clamacs-project-move-buffer)
           (menu-find-dynamic :projects)
           (menu-find-dynamic :buffers)))
    (is (null (menu-entry-title (menu-entry (menu-find-dynamic :projects)))))
    (is-equal (menu-entry-title (menu-entry (menu-find-dynamic :recent))) "Recent Projects")
    (is-equal (menu-entry-rule (menu-entry (menu-find 'clamacs-project-close))) :in-project)
    (is-equal (menu-entry-rule (menu-entry (menu-find 'clamacs-project-next))) :projects)
    (is-equal (menu-entry-rule (menu-entry (menu-find 'clamacs-project-previous))) :projects)
    ;; What left the menu stays a command, reachable at M-x.
    (dolist (name '("clamacs-project-rename" "clamacs-project-save" "clamacs-project-restore"))
      (is (null (menu-find name)))
      (is (find-command name)))
    (is-equal (menu-entry-dynamic (menu-entry (menu-find-dynamic :themes))) :themes)
    (is (null (menu-entry-dynamic (menu-entry 0))))
    (is (null (menu-find-dynamic :nothing)))
    ;; The themes go into a submenu named after them; the buffers fill
    ;; their menu; the minimap's item follows the Themes submenu, the
    ;; cursor's the minimap's.
    (is-equal (menu-entry-title (menu-entry (menu-find-dynamic :themes))) "Themes")
    (is (null (menu-entry-title (menu-entry (menu-find-dynamic :buffers)))))
    (is (null (menu-entry-title (menu-entry (menu-find-dynamic :minimap)))))
    (is (null (menu-entry-title (menu-entry (menu-find-dynamic :cursor)))))
    (is-equal (menu-find-dynamic :minimap) (1+ (menu-find-dynamic :themes)))
    (is-equal (menu-find-dynamic :cursor) (1+ (menu-find-dynamic :minimap)))))

;;; The ASDF menu is for a machine that can carry ASDF: a 68k Amiga's
;;; strip is made without it, and the commands are there all the same.
(deftest the-system-menu-is-left-out-on-a-68k
  (flet ((titles (table)
           (mapcar #'menu-entry-title
                   (remove :title table :key #'menu-entry-kind :test-not #'eq)))
         (commands (table)
           (mapcar #'menu-entry-command
                   (remove :item table :key #'menu-entry-kind :test-not #'eq))))
    (let ((with (make-menu-table :systems t))
          (without (make-menu-table :systems nil)))
      (is-equal (titles with)
                '("File" "Edit" "Lisp" "ASDF" "AmiLisp" "Windows" "View"
                  "Project" "Buffers" "Help"))
      (is-equal (titles without) (remove "ASDF" (titles with) :test #'equal))
      (is-equal (set-difference (commands with) (commands without))
                '(clamacs-load-system clamacs-load-system-from clamacs-test-system))
      (is-equal (length without) (- (length with) 5))
      ;; This host is no 68k, so its strip has the menu.
      (is (eq (system-menu-wanted-p) (not (member :m68k *features*))))
      (is (menu-find 'clamacs-load-system))
      (is-equal (menu-entry-picks (menu-entry (menu-find 'clamacs-load-system-from)))
                'clamacs-load-system-from-requester)
      (is-equal (menu-entry-rule (menu-entry (menu-find 'clamacs-test-system)))
                :connected)
      (dolist (name '("clamacs-load-system" "clamacs-load-system-from"
                      "clamacs-test-system"))
        (is (find-command name))))))

(deftest a-title-with-nothing-drawn-under-it-is-hidden
  ;; The model draws the three groups every frontend has: everything but
  ;; the minimap's item (the host page's alone) and the Screen submenu
  ;; (the MUI editor's) is drawn, and View is drawn for its themes and its
  ;; cursor item.
  (let ((editor (make-fake-editor))
        (undrawn (list (menu-find-dynamic :minimap) (menu-find-dynamic :screen))))
    (is-equal (editor-dynamic-groups editor) '(:buffers :themes :cursor :projects :recent))
    (dotimes (i (menu-count))
      (cond ((member i undrawn)
             (is (not (menu-entry-drawn-p editor i)))
             (is (eq (menu-wire-kind editor i) :hidden)))
            (t
             (is (menu-entry-drawn-p editor i))
             (is (not (eq (menu-wire-kind editor i) :hidden))))))
    (is-equal (menu-wire-kind editor 0) :title)
    (is-equal (menu-wire-kind editor (menu-find 'find-file)) :item)
    (is-equal (menu-wire-kind editor (menu-find-dynamic :themes)) :themes)
    (is-equal (menu-wire-kind editor (menu-find-dynamic :buffers)) :buffers)
    (is-equal (menu-wire-kind editor (menu-find-dynamic :cursor)) :cursor)
    (is-equal (menu-wire-kind editor (menu-find-dynamic :projects)) :projects)
    (is-equal (menu-wire-kind editor (menu-find-dynamic :recent)) :recent)
    (is (menu-entry-drawn-p editor (1- (menu-find-dynamic :screen))))))

(deftest the-minimap-item-is-a-setting-every-frontend-keeps
  ;; The View menu's other group: one line, ticked while the minimap is
  ;; shown; a pick toggles it and writes the init file, as a theme pick
  ;; does -- on a frontend without a minimap too (the fake), since the
  ;; init file is one file for every frontend.
  (multiple-value-bind (doc tr wire) (sample-doc)
    (declare (ignore tr wire))
    (let ((editor (doc-editor doc))
          (*minimap* t)
          (*init-file* (temp-file "menu-minimap-rc")))
      (unwind-protect
           (progn
             (is-equal (port editor "MINIMAP") '(0 "> Minimap"))
             (is-equal (dynamic-menu editor :minimap) '(("Minimap" . :minimap)))
             (is-equal (nth-value 1 (dynamic-menu editor :minimap)) :minimap)
             (is-equal (port editor "MINIMAP Minimap") '(0 ""))
             (is (null *minimap*))
             (is-equal (port editor "MINIMAP") '(0 "  Minimap"))
             (is (null (nth-value 1 (dynamic-menu editor :minimap))))
             (is (search "(show-minimap nil)" (read-file-text *init-file*)))
             (is-equal (port editor "MINIMAP nobody") '(0 "no such item"))
             (is (null *minimap*))
             ;; The command is the same toggle; C-u keeps it to the session
             (is (find-command "clamacs-toggle-minimap"))
             (run-command doc 'clamacs-toggle-minimap)
             (is *minimap*)
             (is-equal (fake-last-message doc) "Minimap on")
             (is (search "(show-minimap t)" (read-file-text *init-file*)))
             (run-command doc 'clamacs-toggle-minimap 4)
             (is (null *minimap*))
             (is-equal (fake-last-message doc) "Minimap off (this session)")
             (is (search "(show-minimap t)" (read-file-text *init-file*)))
             (is (not (search "(show-minimap nil)" (read-file-text *init-file*)))))
        (delete-quietly *init-file*)))))

(deftest the-cursor-item-is-a-setting-every-frontend-keeps
  ;; The View menu's cursor group: one line, ticked while the cursor is a
  ;; block (the default); a pick makes it a bar and writes the init file,
  ;; as the minimap's pick does -- on every frontend, the fake included,
  ;; whose frontend method records the shape.
  (multiple-value-bind (doc tr wire) (sample-doc)
    (declare (ignore tr wire))
    (let ((editor (doc-editor doc))
          (*block-cursor* t)
          (*init-file* (temp-file "menu-cursor-rc")))
      (unwind-protect
           (let ((*editor* editor))
             (is-equal (port editor "CURSOR") '(0 "> Block Cursor"))
             (is-equal (dynamic-menu editor :cursor) '(("Block Cursor" . :cursor)))
             (is-equal (nth-value 1 (dynamic-menu editor :cursor)) :cursor)
             (is-equal (port editor "CURSOR Block Cursor") '(0 ""))
             (is (null *block-cursor*))
             (is (eq (fake-editor-cursor-style editor) :bar))
             (is-equal (port editor "CURSOR") '(0 "  Block Cursor"))
             (is (null (nth-value 1 (dynamic-menu editor :cursor))))
             (is (search "(block-cursor nil)" (read-file-text *init-file*)))
             (is-equal (port editor "CURSOR nobody") '(0 "no such item"))
             (is (null *block-cursor*))
             ;; The command is the same toggle; C-u keeps it to the session
             (is (find-command "clamacs-toggle-block-cursor"))
             (run-command doc 'clamacs-toggle-block-cursor)
             (is *block-cursor*)
             (is (eq (fake-editor-cursor-style editor) :block))
             (is-equal (fake-last-message doc) "Cursor: block")
             (is (search "(block-cursor t)" (read-file-text *init-file*)))
             (run-command doc 'clamacs-toggle-block-cursor 4)
             (is (null *block-cursor*))
             (is-equal (fake-last-message doc) "Cursor: bar (this session)")
             (is (search "(block-cursor t)" (read-file-text *init-file*)))
             (is (not (search "(block-cursor nil)" (read-file-text *init-file*)))))
        (delete-quietly *init-file*)))))

(deftest menu-find-returns-the-item
  (let ((i (menu-find 'save-buffer)))
    (is i)
    (is-equal (menu-entry-command (menu-entry i)) 'save-buffer)
    (is-equal (menu-entry-rule (menu-entry i)) :doc-changed))
  (is-equal (menu-find "save-buffer") (menu-find 'save-buffer))
  (is (null (menu-find 'forward-char)))    ; not in the menu
  (is (null (menu-find "forward-char")))
  (is (null (menu-find nil)))
  (is (null (menu-find "no-such-command")))
  (is (null (menu-entry -1)))
  (is (null (menu-entry (menu-count)))))

(deftest the-file-items-open-the-requester-from-the-mouse
  ;; The key beside Open... prompts; the pick asks in the requester.
  (dolist (pair '((find-file . find-file-requester)
                  (find-file-other-window . find-file-other-window-requester)
                  (save-buffer . save-buffer-requester)
                  (write-file . write-file-requester)
                  (clamacs-load-file . clamacs-load-file-requester)))
    (let ((e (menu-entry (menu-find (car pair)))))
      (is-equal (menu-entry-pick e) (cdr pair))
      (is-equal (menu-entry-picks e) (cdr pair))))
  (is (null (menu-entry-pick (menu-entry (menu-find 'kill-buffer)))))
  ;; Open Project... prompts from the menu too (TAB there opens the
  ;; folder requester); the requester command is M-x's alone.
  (is (null (menu-entry-pick (menu-entry (menu-find 'clamacs-project-open)))))
  (is (null (menu-find 'clamacs-project-open-requester)))
  ;; MENU-FIND goes by the key's command, which is what a macro names.
  (is (null (menu-find 'find-file-requester))))

(deftest the-unbound-commands-are-reachable-from-the-menu
  ;; The reason the menu exists for these: they have no key.
  (dolist (command '(clamacs-new-buffer clamacs-connect run-lisp clamacs-compile-file
                     clamacs-arglist clamacs-debugger clamacs-snapshot-windows
                     clamacs-hyperspec clamacs-about clamacs-list-commands))
    (is (menu-find command))))

(deftest every-shortcut-shown-runs-its-command
  (let ((lisp (lisp-keymap)) (repl (repl-keymap)))
    (dolist (e (menu-entries))
      (when (and (eq (menu-entry-kind e) :item) (menu-entry-keys e))
        (let ((got (resolve-keys (menu-entry-keys e)
                                 (ecase (menu-entry-map e)
                                   (:global nil) (:lisp lisp) (:repl repl)))))
          (unless (eq got (menu-entry-command e))
            (test-failure (list :shortcut (menu-entry-title e) (menu-entry-keys e))
                          (format nil " runs ~A" (or got "nothing")))))))))

(deftest menu-rules
  (let ((s (make-menu-state)))
    (is (menu-rule-holds-p :always s))
    (is (not (menu-rule-holds-p :doc-changed s)))
    (is (not (menu-rule-holds-p :doc-has-path s)))
    (is (not (menu-rule-holds-p :connected s)))
    (is (menu-rule-holds-p :not-connected s))
    (is (not (menu-rule-holds-p :repl-window s)))
    (is (not (menu-rule-holds-p :debugging s)))
    (is (not (menu-rule-holds-p :diagnostics s)))
    (is (not (menu-rule-holds-p :can-pop s)))
    (is (not (menu-rule-holds-p :projects s)))
    (is (not (menu-rule-holds-p :in-project s)))
    (setf (menu-state-doc-changed s) t (menu-state-doc-has-path s) t
          (menu-state-connected s) t (menu-state-repl-window s) t
          (menu-state-debugging s) t (menu-state-diagnostics s) t
          (menu-state-can-pop s) t (menu-state-projects s) t (menu-state-in-project s) t)
    (is (menu-rule-holds-p :projects s))
    (is (menu-rule-holds-p :in-project s))
    (is (menu-rule-holds-p :doc-changed s))
    (is (menu-rule-holds-p :doc-has-path s))
    (is (menu-rule-holds-p :connected s))
    (is (not (menu-rule-holds-p :not-connected s)))
    (is (menu-rule-holds-p :repl-window s))
    (is (menu-rule-holds-p :debugging s))
    (is (menu-rule-holds-p :diagnostics s))
    (is (menu-rule-holds-p :can-pop s))))

;;; --- the state, read off the editor ---------------------------------------------

(deftest menu-state-follows-the-editor
  (multiple-value-bind (doc tr wire) (make-wired-fake "(a)|" :port nil)
    (let ((editor (doc-editor doc)))
      (doc-activate doc)
      (let ((s (menu-state editor)))
        (is (not (menu-state-doc-changed s)))
        (is (not (menu-state-doc-has-path s)))
        (is (not (menu-state-connected s)))
        (is (not (menu-state-diagnostics s)))
        (is (not (menu-state-can-pop s)))
        (is (not (menu-state-debugging s)))
        (is (not (menu-state-repl-window s))))
      (type-text doc "x")
      (setf (doc-path doc) "T:x.lisp")
      (is (menu-state-doc-changed (menu-state editor)))
      (is (menu-state-doc-has-path (menu-state editor)))
      ;; The port appears: connected.
      (setf (fake-transport-port tr) "AMILISP")
      (wire-find-port wire)
      (is (menu-state-connected (menu-state editor)))
      ;; Two diagnostics: the error list is not empty.
      (wire-diagnostics wire doc (lines "T:x.lisp:1: ERROR: one" "T:x.lisp:2: ERROR: two"
                                        "2 error(s), 0 warning(s)"))
      (is (menu-state-diagnostics (menu-state editor)))
      ;; M-. was used: there is a place to go back to.
      (locstack-push (editor-locations editor) "T:x.lisp" 1 0)
      (is (menu-state-can-pop (menu-state editor)))
      ;; The debugger entered and left.
      (debug-entered editor 1 (lines "SIMPLE-ERROR: bad" "0: ABORT Return to top level"))
      (is (menu-state-debugging (menu-state editor)))
      (debug-left editor)
      (is (not (menu-state-debugging (menu-state editor))))
      ;; Without an active document the document flags are off.
      (close-document doc nil)
      (let ((s (menu-state editor)))
        (is (not (menu-state-doc-changed s)))
        (is (menu-state-connected s))))))

(deftest menu-state-without-a-wire
  ;; The host tests' bare fake has no wire: nothing is connected, no
  ;; diagnostics, no error.
  (let ((doc (make-fake "|")))
    (let ((s (menu-state (doc-editor doc))))
      (is (not (menu-state-connected s)))
      (is (not (menu-state-diagnostics s))))
    (is (menu-item-enabled-p (doc-editor doc) (menu-find 'run-lisp)))
    (is (not (menu-item-enabled-p (doc-editor doc) (menu-find 'clamacs-eval-defun))))))

(deftest menu-enabled-items-is-one-flag-per-entry
  (let* ((doc (make-fake "|"))
         (flags (menu-enabled-items (doc-editor doc))))
    (is-equal (length flags) (menu-count))
    (is (nth (menu-find 'find-file) flags))
    (is (not (nth (menu-find 'save-buffer) flags)))
    ;; Titles and bars count as enabled.
    (is (nth 0 flags))))

;;; --- MENU, drive.rexx's menu leg --------------------------------------------------

(deftest menu-verb-reports-and-picks
  (multiple-value-bind (doc tr wire) (sample-doc)
    (declare (ignore tr wire))
    (let ((editor (doc-editor doc)))
      (is-equal (port editor "MENU find-file STATE") '(0 "enabled"))
      ;; Cursor motion is deliberately not in the menu.
      (is-equal (port editor "MENU forward-char STATE") '(0 "no such menu item"))
      (is-equal (port editor "MENU forward-char") '(0 "no such menu item"))
      (is-equal (port editor "MENU no-such-command STATE") '(0 "no such menu item"))
      (is-equal (first (port editor "MENU")) 10)
      ;; STATE is case-insensitive, as ReadArgs keywords are.
      (is-equal (port editor "MENU find-file state") '(0 "enabled"))
      ;; Save follows the buffer: dimmed while it is clean, enabled by the
      ;; first edit, dimmed again once the menu has saved it.
      (let ((path (temp-file "menu-test.lisp")))
        (let ((new (open-document editor path)))
          (is-equal (fake-last-message new) "(New file)")
          (doc-activate new)
          (is-equal (port editor "MENU save-buffer STATE") '(0 "disabled"))
          ;; A pick of a disabled item does not run it.
          (is-equal (port editor "MENU save-buffer") '(0 "disabled"))
          (is (null (probe-file path)))
          (port editor "INSERT (defun menu-test () 42)")
          (is-equal (port editor "MENU save-buffer STATE") '(0 "enabled"))
          (is-equal (port editor "MENU save-buffer") '(0 ""))
          (is-equal (read-file-text path) "(defun menu-test () 42)")
          (is-equal (port editor "MENU save-buffer STATE") '(0 "disabled"))
          ;; Close Buffer from the menu; the saved buffer goes without a question.
          (is-equal (port editor "MENU kill-buffer") '(0 ""))
          (is (doc-closing new))
          (is (null (fake-asked new)))
          (is-equal (port editor "GETFILE") '(0 "Clamacs:verify/realamiga/sample.lisp"))
          (delete-file path)))
      ;; A pick runs the command on the active document: the same defun
      ;; the EVAL check finds from line 6.
      (port editor "GOTOLINE 6")
      (is-equal (port editor "MENU beginning-of-defun") '(0 ""))
      (is-equal (port editor "TE GETCURSOR LINE") '(0 "2"))
      ;; The REPL window's own items are dimmed in a file buffer.
      (is-equal (port editor "MENU clamacs-repl-clear STATE") '(0 "disabled"))
      ;; Help > Common Lisp HyperSpec is always live.
      (is-equal (port editor "MENU clamacs-hyperspec STATE") '(0 "enabled")))))

(deftest the-amilisp-menu-follows-the-port
  (multiple-value-bind (doc tr wire) (make-wired-fake "(+ 1 2)|" :port nil)
    (let ((editor (doc-editor doc)))
      (doc-activate doc)
      (is-equal (port editor "MENU clamacs-eval-defun STATE") '(0 "disabled"))
      (is-equal (port editor "MENU run-lisp STATE") '(0 "enabled"))
      (is-equal (port editor "MENU clamacs-next-error STATE") '(0 "disabled"))
      ;; The port is found: the AmiLisp menu wakes up, Start amilisp dims.
      (setf (fake-transport-port tr) "AMILISP")
      (wire-find-port wire)
      (is-equal (port editor "MENU clamacs-eval-defun STATE") '(0 "enabled"))
      (is-equal (port editor "MENU run-lisp STATE") '(0 "disabled"))
      ;; A load's reply filled the error list: Next Error wakes up.
      (wire-diagnostics wire doc (lines "T:e.lisp:7: ERROR: a" "T:e.lisp:9: ERROR: b"
                                        "2 error(s), 0 warning(s)"))
      (is-equal (port editor "MENU clamacs-next-error STATE") '(0 "enabled"))
      (is-equal (port editor "MENU clamacs-previous-error STATE") '(0 "enabled")))))

(deftest the-windows-menu-follows-the-repl-and-the-debugger
  (multiple-value-bind (source repl tr wire) (repl-fixture)
    (declare (ignore tr wire))
    (let ((editor (doc-editor source)))
      ;; C-c C-z opened the REPL: its items are live there ...
      (is (eq (editor-active-document editor) repl))
      (is-equal (port editor "MENU clamacs-repl-clear STATE") '(0 "enabled"))
      (is-equal (port editor "MENU clamacs-repl-previous-input STATE") '(0 "enabled"))
      ;; ... and dimmed in the source window.
      (doc-activate source)
      (is-equal (port editor "MENU clamacs-repl-clear STATE") '(0 "disabled"))
      ;; The Debugger item follows the DEBUGGER messages.
      (is-equal (port editor "MENU clamacs-debugger STATE") '(0 "disabled"))
      (fake-inbound editor (lines "DEBUGGER 1 CL-USER" "SIMPLE-ERROR: bad 12"
                                  "0: ABORT Return to top level"))
      (is-equal (port editor "MENU clamacs-debugger STATE") '(0 "enabled"))
      (fake-inbound editor "DEBUGGER 0 CL-USER")
      (is-equal (port editor "MENU clamacs-debugger STATE") '(0 "disabled")))))

(deftest menu-pick-needs-an-active-document
  (let ((editor (make-fake-editor)))
    (is (not (menu-pick editor (menu-find 'find-file))))
    (is (not (menu-pick editor nil)))
    (is (not (menu-pick editor 0)))         ; a title
    ;; A pick over the port without a document is still answered.
    (is-equal (port editor "MENU find-file STATE") '(0 "enabled"))
    ;; The dynamic groups' slots are no items to pick.
    (is (not (menu-pick editor (menu-find-dynamic :buffers))))
    (is (not (menu-pick editor (menu-find-dynamic :themes))))))

;;; --- the Buffers menu --------------------------------------------------------

(defun named-fake (editor name &optional path)
  (let ((doc (make-fake "|" :editor editor)))
    (setf (doc-name doc) name (doc-path doc) path)
    doc))

(deftest the-buffers-menu-puts-sources-before-tools
  (let* ((editor (make-fake-editor))
         (a (named-fake editor "a.lisp" "Work:a.lisp"))
         (repl (named-fake editor "*clamacs-repl*"))
         (u (make-fake "|" :editor editor))
         (desc (named-fake editor "*clamacs-description*")))
    ;; Sources in the order they were opened, a bar, then the tools.
    (is-equal (buffer-menu editor)
              (list (cons "a.lisp" a) (cons "(unnamed)" u) :bar
                    (cons "*clamacs-repl*" repl) (cons "*clamacs-description*" desc)))
    (is (tool-document-p repl))
    (is (not (tool-document-p a)))
    (is (not (tool-document-p u)))
    ;; A closed buffer leaves the menu; without tools there is no bar.
    (close-document repl nil)
    (close-document desc nil)
    (is-equal (buffer-menu editor) (list (cons "a.lisp" a) (cons "(unnamed)" u)))
    ;; Only tools: no bar either.
    (close-document a nil)
    (close-document u nil)
    (let ((apropos (named-fake editor "*clamacs-apropos*")))
      (is-equal (buffer-menu editor) (list (cons "*clamacs-apropos*" apropos))))))

(deftest a-name-in-stars-with-a-file-is-a-source
  ;; What makes a tool is having no file: a file called *x* is a source.
  (let* ((editor (make-fake-editor))
         (odd (named-fake editor "*x*" "T:*x*"))
         (star (named-fake editor "*")))
    (is (not (tool-document-p odd)))
    ;; A lone star is no Emacs-style name.
    (is (not (tool-document-p star)))
    (is-equal (mapcar #'car (buffer-menu editor)) '("*x*" "*"))))

(deftest buffers-with-the-same-name-are-told-apart
  (let* ((editor (make-fake-editor))
         (x1 (named-fake editor "x.lisp" "Work:a/x.lisp"))
         (x2 (named-fake editor "x.lisp" "Work:b/x.lisp"))
         (u1 (make-fake "|" :editor editor))
         (u2 (make-fake "|" :editor editor))
         (y (named-fake editor "y.lisp" "y.lisp")))
    (declare (ignore x1 x2 u1 u2))
    (is-equal (mapcar #'car (buffer-menu editor))
              '("x.lisp  (Work:a/)" "x.lisp  (Work:b/)"
                "(unnamed)" "(unnamed)<2>" "y.lisp"))
    ;; A relative path with no directory has nothing to add.
    (let ((y2 (named-fake editor "y.lisp" "Work:y.lisp")))
      (declare (ignore y2))
      (is-equal (last (mapcar #'car (buffer-menu editor)) 2)
                '("y.lisp" "y.lisp  (Work:)")))
    (close-document y nil)))

(deftest dynamic-menu-equal-compares-labels-and-objects
  (let* ((editor (make-fake-editor))
         (a (named-fake editor "a.lisp" "T:a.lisp"))
         (b (named-fake editor "*clamacs-repl*"))
         (menu (buffer-menu editor)))
    (is (dynamic-menu-equal menu (buffer-menu editor)))
    (is (dynamic-menu-equal '() '()))
    (is (not (dynamic-menu-equal menu (butlast menu))))
    (is (not (dynamic-menu-equal menu '())))
    ;; Same documents, a label changed (a buffer saved under a new name).
    (setf (doc-name a) "c.lisp" (doc-path a) "T:c.lisp")
    (is (not (dynamic-menu-equal menu (buffer-menu editor))))
    ;; Same labels, another document.
    (is (not (dynamic-menu-equal (list (cons "x" a)) (list (cons "x" b)))))
    (is (not (dynamic-menu-equal (list :bar) (list (cons "x" b)))))
    (is (not (dynamic-menu-equal (list (cons "x" b)) (list :bar))))))

(deftest the-buffers-group-is-read-off-the-dynamic-table
  (let* ((editor (make-fake-editor))
         (a (named-fake editor "a.lisp" "T:a.lisp"))
         (b (named-fake editor "b.lisp" "T:b.lisp")))
    (doc-activate a)
    (multiple-value-bind (entries ticked) (dynamic-menu editor :buffers)
      (is (dynamic-menu-equal entries (buffer-menu editor)))
      (is (eq ticked a)))
    (is-equal (dynamic-menu-lines (buffer-menu editor) a) '("> a.lisp" "  b.lisp"))
    (is-equal (editor-dynamic-menu-lines editor :buffers) '("> a.lisp" "  b.lisp"))
    ;; A pick by object, and by label.
    (is (dynamic-menu-pick editor :buffers b))
    (is (eq (editor-active-document editor) b))
    (is (editor-dynamic-menu-pick editor :buffers "a.lisp"))
    (is (eq (editor-active-document editor) a))
    (is (not (editor-dynamic-menu-pick editor :buffers "c.lisp")))
    (is (not (dynamic-menu-pick editor :buffers nil)))))

(deftest buffer-menu-pick-switches-windows
  (let* ((editor (make-fake-editor))
         (a (named-fake editor "a.lisp" "T:a.lisp"))
         (b (named-fake editor "b.lisp" "T:b.lisp")))
    (doc-activate a)
    (is (buffer-menu-pick editor b))
    (is (eq (editor-active-document editor) b))
    (is-equal (fake-activations b) 1)
    ;; A buffer closed since the menu was made is not activated.
    (close-document a nil)
    (is (not (buffer-menu-pick editor a)))
    (is-equal (fake-activations a) 1)
    (is (not (buffer-menu-pick editor nil)))))

(deftest buffers-verb-lists-and-picks
  (multiple-value-bind (source repl tr wire) (repl-fixture)
    (declare (ignore tr wire))
    (let ((editor (doc-editor source)))
      ;; C-c C-z left the REPL active.
      (is-equal (port editor "BUFFERS")
                (list 0 (lines "  intro.lisp" "-" "> *clamacs-repl*")))
      (is-equal (port editor "BUFFERS intro.lisp") '(0 ""))
      (is (eq (editor-active-document editor) source))
      (is-equal (port editor "BUFFERS")
                (list 0 (lines "> intro.lisp" "-" "  *clamacs-repl*")))
      (is-equal (port editor "BUFFERS *clamacs-repl*") '(0 ""))
      (is (eq (editor-active-document editor) repl))
      ;; The label is matched exactly.
      (is-equal (port editor "BUFFERS INTRO.LISP") '(0 "no such buffer"))
      (is-equal (port editor "BUFFERS nothing") '(0 "no such buffer"))
      (is (eq (editor-active-document editor) repl)))))

;;; --- the View menu -----------------------------------------------------------

;;; The themes as menu entries: theme.lisp's own tests cover the themes;
;;; this is the group's side, the twin of the Buffers cases above.  A pick
;;; is LOAD-THEME, which writes the init file: bound to a scratch path.
(deftest themes-verb-lists-and-picks
  (multiple-value-bind (doc tr wire) (sample-doc)
    (declare (ignore tr wire))
    (let ((editor (doc-editor doc))
          (*theme* nil)
          (*editor* nil)
          (*init-file* (temp-file "menu-themes-rc")))
      (unwind-protect
           (progn
             ;; Without a pick the default is ticked.
             (is-equal (first (editor-dynamic-menu-lines editor :themes)) "> Light")
             (is (member "  Gruvbox Dark" (editor-dynamic-menu-lines editor :themes)
                         :test #'string=))
             (is-equal (port editor "THEMES")
                       (list 0 (format nil "~{~A~^~%~}" (editor-dynamic-menu-lines editor :themes))))
             ;; A pick by label loads the theme, the tick follows *THEME*,
             ;; and the init file remembers it.
             (is-equal (port editor "THEMES One Dark") '(0 ""))
             (is (eq *theme* (find-theme :one-dark)))
             (is-equal (second (port editor "THEMES"))
                       (format nil "  Light~%  Dark~%  Solarized Light~%  Solarized Dark~%> One Dark~%  Gruvbox Dark"))
             (is (search "(load-theme :one-dark)" (read-file-text *init-file*)))
             ;; The label is matched exactly; nothing changes on a miss.
             (is-equal (port editor "THEMES one dark") '(0 "no such theme"))
             (is-equal (port editor "THEMES nothing") '(0 "no such theme"))
             (is (eq *theme* (find-theme :one-dark)))
             ;; The group's slot is no item; a pick by object goes the same way.
             (is (dynamic-menu-pick editor :themes (find-theme :dark)))
             (is (eq *theme* (find-theme :dark)))
             (is (not (dynamic-menu-pick editor :themes :no-such-theme)))
             (is (eq *theme* (find-theme :dark))))
        (delete-quietly *init-file*)))))

;;; --- About and the HyperSpec ---------------------------------------------------

(deftest about-says-what-it-runs-on
  (multiple-value-bind (doc tr wire) (make-wired-fake "|" :port nil)
    (let ((editor (doc-editor doc)))
      (let ((text (about-text editor)))
        (is (search (format nil "clamacs ~A" *clamacs-version*) text))
        (is (search *clamacs-tagline* text))
        ;; Whose it is: the copyright names the author, the licence is named.
        (is (search *clamacs-copyright* text))
        (is (search *clamacs-author* *clamacs-copyright*))
        (is (search "Apache License" text))
        (is (search "fake frontend 1.0" text))
        (is (search "amilisp: not connected" text))
        ;; The Lisp the editor itself runs in, by name and version, on a
        ;; line of its own before the toolkit's.
        (is-equal (about-runtime-line)
                  (format nil "~A ~A" (lisp-implementation-type)
                          (lisp-implementation-version)))
        (is (search (format nil "~%~A~%fake frontend 1.0~%" (about-runtime-line)) text))
        (is-equal (about-running-on-lines editor)
                  (list (about-runtime-line) "fake frontend 1.0"))
        ;; In that order: the name first, the connection last.
        (is (< (search "clamacs " text) (search *clamacs-copyright* text)
               (search (about-runtime-line) text)
               (search "fake frontend" text) (search "amilisp:" text))))
      (is-equal (about-amilisp-line editor) "amilisp: not connected")
      ;; Connected but the version not asked yet: the port's name.
      (setf (fake-transport-port tr) "AMILISP.1")
      (wire-find-port wire)
      (is (search "amilisp: AMILISP.1" (about-text editor)))
      (setf (wire-version wire) "amilisp 0.11")
      (is (search "amilisp: amilisp 0.11" (about-text editor)))
      (is-equal (about-amilisp-line editor) "amilisp: amilisp 0.11")
      ;; The command shows it the frontend's way; the default is a
      ;; requester with one button holding the whole text.
      (setf (fake-answers doc) '(:ok))
      (run-command doc 'clamacs-about)
      (let ((asked (first (fake-asked doc))))
        (is-equal (second asked) '(:ok))
        (is-equal (first asked) (about-text editor))
        (is (search "amilisp 0.11" (first asked)))
        (is (search *clamacs-copyright* (first asked))))))
  ;; Without a wire (the bare fake): not connected, no error.
  (is (search "not connected" (about-text (make-fake-editor)))))

(deftest hyperspec-goes-to-the-browser
  (let* ((doc (make-fake "|"))
         (editor (doc-editor doc)))
    (run-command doc 'clamacs-hyperspec)
    (is-equal (first (fake-urls doc)) *hyperspec-url*)
    (is-equal (fake-last-message doc) (format nil "Opened ~A" *hyperspec-url*))
    (is-equal (fake-beeps doc) 0)
    ;; No browser took it: said so, with a beep.
    (setf (fake-editor-url-answer editor) :refused)
    (run-command doc 'clamacs-hyperspec)
    (is-equal (fake-last-message doc)
              (format nil "No browser took ~A (check the OpenURL prefs)" *hyperspec-url*))
    (is-equal (fake-beeps doc) 1)
    ;; No openurl.library: the URL goes in a requester, where the user can
    ;; read it off.
    (setf (fake-editor-url-answer editor) :missing
          (fake-answers doc) '(:ok))
    (run-command doc 'clamacs-hyperspec)
    (let ((asked (first (fake-asked doc))))
      (is-equal (second asked) '(:ok))
      (is (search *hyperspec-url* (first asked)))
      (is (search "openurl.library is not installed" (first asked))))
    (is-equal (fake-last-message doc) "openurl.library not found")
    (is-equal (length (fake-urls doc)) 3)))

(deftest list-commands-opens-a-window-with-the-listing
  (let* ((doc (make-fake "|"))
         (editor (doc-editor doc)))
    (run-command doc 'clamacs-list-commands)
    (let ((out (editor-active-document editor)))
      (is (not (eq out doc)))
      (is-equal (doc-name out) "*clamacs-commands*")
      (is (tool-document-p out))
      (is (not (doc-lisp-mode out)))
      (is-equal (doc-point out) 0)
      (is-equal (fake-text out) (command-listing-text))
      (is (search "clamacs-list-commands" (fake-text out)))
      ;; Again: the same window, refreshed, not a second one.
      (doc-activate doc)
      (run-command doc 'clamacs-list-commands)
      (is (eq (editor-active-document editor) out))
      (is-equal (count "*clamacs-commands*" (editor-documents editor)
                       :key #'doc-name :test #'equal)
                1))
    ;; Help > List Commands is that command, always live.
    (let ((e (menu-entry (menu-find 'clamacs-list-commands))))
      (is-equal (menu-entry-title e) "List Commands")
      (is-equal (menu-entry-rule e) :always))))

;;; --- the init file ------------------------------------------------------------

;;; The release compiles the FASLs with the HOST binary, whose *FEATURES* has
;;; no :AMIGAOS: a `#+amigaos' in the source is settled there, and the shipped
;;; editor would look for ~/.clamacsrc on the Amiga.  Binding *FEATURES* here
;;; only changes the answer when it is asked at run time.
(deftest the-init-file-is-chosen-when-the-editor-loads
  (let ((*features* (cons :amigaos *features*)))
    (is-equal (default-init-file) "S:.clamacsrc"))
  #-amigaos
  (let ((*features* (remove :amigaos *features*)))
    (is-equal (default-init-file)
              (namestring (merge-pathnames ".clamacsrc" (user-homedir-pathname))))))

(deftest the-init-file-defines-commands-and-binds-keys
  (let ((rc (temp-file "clamacsrc"
                       (lines "(define-command my-init-command (doc arg)"
                              "  (declare (ignore arg))"
                              "  (doc-message doc \"from the init file\"))"
                              "(bind-key \"C-c t\" 'my-init-command)"
                              "(bind-key \"C-c C-t\" 'my-init-command :lisp)")))
        (global *global-bindings*)
        (lisp *lisp-bindings*))
    (unwind-protect
         (progn
           (is-equal (load-init-file rc) t)
           (is (find-command "my-init-command"))
           ;; A document made afterwards has the bindings.
           (let ((doc (make-fake "|")))
             (type-keys doc "C-c t")
             (is-equal (fake-last-message doc) "from the init file")
             (setf (fake-messages doc) '())
             (type-keys doc "C-c C-t")
             (is-equal (fake-last-message doc) "from the init file"))
           ;; A missing file is nothing.  (A broken form is LOAD's own
           ;; business: it reports the file and line and goes on with the
           ;; forms after it, but only with no handler above it, so nothing
           ;; can show it from inside this runner's HANDLER-CASE.  No test
           ;; here covers it -- it would take an amilisp subprocess on a
           ;; broken rc file -- which is why the README does not promise it.)
           (is (null (load-init-file (temp-path "no-such-rc"))))
           ;; What cannot be bound is refused at once, not when the next
           ;; window is made.
           (is (typep (handler-case (bind-key "" 'my-init-command) (error (e) e)) 'error))
           (is (typep (handler-case (bind-key "C-c u" "not-a-symbol") (error (e) e)) 'error))
           (is (typep (handler-case (bind-key "C-c u" 'my-init-command :nowhere) (error (e) e)) 'error)))
      (setq *global-bindings* global *lisp-bindings* lisp)
      (delete-file rc))))

;;; KEYMAP-BIND-SEQ replaces silently -- a command by a prefix, a prefix by a
;;; command -- so the scratch-map rehearsal in BIND-KEY only catches a
;;; spelling that does not parse.  A clash with what is bound is refused too.
(deftest bind-key-refuses-a-key-that-is-both-a-command-and-a-prefix
  (let ((global *global-bindings*)
        (lisp *lisp-bindings*)
        (repl *repl-bindings*))
    (flet ((refused-p (keys map)
             (typep (handler-case (bind-key keys 'clamacs-about map) (error (e) e))
                    'error)))
      (unwind-protect
           (progn
             ;; A prefix cannot become a command (C-x's whole map would go),
             ;; and a key bound to a command cannot be run through.
             (is (refused-p "C-x" :global))
             (is (refused-p "M-g" :global))
             (is (refused-p "C-x C-f x" :global))
             (is (refused-p "C-M-f x" :lisp))
             ;; The REPL's map is the Lisp map with its own bindings on top.
             (is (refused-p "C-c C-c x" :repl))
             (is (refused-p "C-M-f x" :repl))
             ;; A refusal binds nothing.
             (is (eq *global-bindings* global))
             (is (eq *lisp-bindings* lisp))
             (is (eq *repl-bindings* repl))
             ;; What the user bound earlier counts as much as the defaults.
             (bind-key "C-c t" 'clamacs-about)
             (is (refused-p "C-c t x" :global))
             (is-equal (length *global-bindings*) (1+ (length global)))
             ;; The same keys again replace; a sibling and a new prefix are
             ;; fine.
             (bind-key "C-c t" 'clamacs-about)
             (bind-key "C-c u" 'clamacs-about)
             (bind-key "C-c v w" 'clamacs-about)
             (bind-key "C-c C-q" 'clamacs-about :repl)
             (is-equal (length *global-bindings*) (+ 4 (length global)))
             (is-equal (length *repl-bindings*) (1+ (length repl)))
             ;; The message names the binding it ran into.
             (is (search "\"C-x C-f\""
                         (format nil "~A" (handler-case (bind-key "C-x C-f x" 'clamacs-about)
                                            (error (e) e))))))
        (setq *global-bindings* global *lisp-bindings* lisp *repl-bindings* repl)))))
