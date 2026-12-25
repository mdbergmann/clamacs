;;;; fake-frontend.lisp -- the frontend protocol over a string.
;;;;
;;;; The second implementation of lisp/frontend.lisp, and the reason the
;;;; commands are host-tested: a document whose "widget" is a text mirror
;;;; (lisp/textmirror.lisp: a string, a cursor and an undo list -- the
;;;; same model the host frontend runs on), which records what it was told
;;;; to show (the echo area, beeps, colours, the clipboard) so a test can
;;;; ask.  It is deliberately as dumb as TextEditor.mcc is opaque: it
;;;; implements the protocol and nothing the commands could lean on by
;;;; accident.

(in-package :clamacs)

(defclass fake-document (document)
  ((mirror :initarg :mirror :initform (make-mirror) :accessor fake-mirror)
   (messages :initform '() :accessor fake-messages) ; newest first
   (beeps :initform 0 :accessor fake-beeps)
   (colours :initform '() :accessor fake-colours)   ; (y x0 x1 colour) ...
   (clipboard :initform nil :accessor fake-clipboard)
   (quiet-calls :initform 0 :accessor fake-quiet-calls)
   ;; Where the cursor was when the last quiet call's function returned:
   ;; what a frontend that settles its view then (the MUI one) sees
   (quiet-end-point :initform nil :accessor fake-quiet-end-point)
   ;; How often DOC-REVEAL-POINT was asked for context around the cursor
   (reveals :initform 0 :accessor fake-reveals)
   ;; The input line: NIL while hidden, else its contents; and its label.
   (mini-text :initform nil :accessor fake-mini-text)
   (mini-label :initform nil :accessor fake-mini-label)
   (completions :initform nil :accessor fake-completions)   ; the list shown, or NIL
   (completion-index :initform -1 :accessor fake-completion-index)
   ;; Whether this fake stands for a frontend WITH a completion list (the
   ;; host's page: the echo row then only counts) or without one (the MUI
   ;; String: the echo row names the candidates).  The list is recorded
   ;; either way.
   (lists-completions :initform nil :accessor fake-lists-completions)
   (title :initform nil :accessor fake-title)
   ;; Whether the window is shown (DOC-SET-SHOWN, perspective.lisp)
   (shown :initform t :accessor fake-shown)
   ;; The status line's arglist field
   (arglist :initform "" :accessor fake-arglist)
   (active :initform 0 :accessor fake-activations)
   (window-open :initform t :accessor fake-window-open)
   ;; Where the window "is" (snapshot.lisp): a test moves it by SETF.
   (geometry :initform (list 0 11 640 200) :accessor fake-geometry)
   ;; The URLs DOC-OPEN-URL was handed, newest first
   (urls :initform '() :accessor fake-urls)
   ;; What the requesters will answer, a test's script: keywords for
   ;; DOC-ASK, paths (or NIL, cancel) for DOC-ASK-FILE; and what was asked.
   (answers :initform '() :accessor fake-answers)
   (asked :initform '() :accessor fake-asked)))

;;; The mirror's state under the names the tests have always used.

(defun fake-text (doc) (mirror-text (fake-mirror doc)))
(defun (setf fake-text) (text doc)
  (setf (mirror-text (fake-mirror doc)) (coerce text 'simple-string)))
(defun fake-point (doc) (mirror-point (fake-mirror doc)))
(defun (setf fake-point) (point doc) (setf (mirror-point (fake-mirror doc)) point))
(defun fake-selection (doc) (mirror-selection (fake-mirror doc)))
(defun fake-modified (doc) (mirror-modified (fake-mirror doc)))
(defun fake-page-lines (doc) (mirror-page-lines (fake-mirror doc)))
(defun (setf fake-page-lines) (n doc) (setf (mirror-page-lines (fake-mirror doc)) n))

;;; The editor whose documents are fake ones.  It records what the
;;; diagnostics window was told, and which document was activated last.
(defstruct (fake-editor (:include editor)
                        (:constructor make-fake-editor ()))
  (active nil)
  (diag-rows '())
  (diag-open nil)
  (diag-selected nil)
  ;; The debugger window: open or not, raised (given the keyboard) how
  ;; often, and what it was told to show
  (dbg-open nil)
  (dbg-raised 0)
  (dbg-shown nil)                ; (level condition restarts has-continue)
  (dbg-frames '())
  (dbg-selected nil)
  (dbg-locals '())
  ;; The inspector window
  (insp-open nil)
  (insp-shown nil)               ; (type depth object parts)
  ;; What DOC-OPEN-URL answers: :OPENED, :REFUSED or :MISSING
  (url-answer :opened)
  ;; The theme EDITOR-APPLY-THEME was last handed (theme.lisp), and how
  ;; often it was
  (theme nil)
  (theme-applied 0)
  ;; The text size EDITOR-APPLY-FONT-SIZE was last handed, and how often
  (font-size nil)
  (font-size-applied 0)
  ;; The screens (screen.lisp): the public ones, a list, for a frontend
  ;; that has screens (NIL: it has none), how often a change was applied;
  ;; the font EDITOR-APPLY-FONT was last handed; and what the two
  ;; requesters answer, with what they were asked
  (screens nil)
  (screen-applied 0)
  (font nil)
  (font-answer '(:none))
  (mode-answer nil)
  (asked nil)
  ;; The cursor's shape EDITOR-APPLY-CURSOR-STYLE was last handed (:BLOCK
  ;; or :BAR; NIL before), and how often
  (cursor-style nil)
  (cursor-style-applied 0))

;;; --- the theme (theme.lisp)

(defmethod editor-apply-theme ((editor fake-editor) theme)
  (setf (fake-editor-theme editor) theme)
  (incf (fake-editor-theme-applied editor)))

(defmethod editor-apply-font-size ((editor fake-editor) size)
  (setf (fake-editor-font-size editor) size)
  (incf (fake-editor-font-size-applied editor)))

(defmethod editor-apply-cursor-style ((editor fake-editor) block)
  (setf (fake-editor-cursor-style editor) (if block :block :bar))
  (incf (fake-editor-cursor-style-applied editor)))

(defmethod editor-apply-font ((editor fake-editor) name)
  (setf (fake-editor-font editor) name))

(defmethod editor-apply-screen ((editor fake-editor))
  (incf (fake-editor-screen-applied editor)))

(defmethod editor-public-screens ((editor fake-editor))
  (fake-editor-screens editor))

(defmethod editor-dynamic-groups ((editor fake-editor))
  (append (call-next-method) (and (fake-editor-screens editor) '(:screen))))

(defmethod doc-ask-font ((doc fake-document) title name size fixed)
  (let ((editor (doc-editor doc)))
    (setf (fake-editor-asked editor) (list title name size fixed))
    (values-list (fake-editor-font-answer editor))))

(defmethod doc-ask-screen-mode ((doc fake-document) title mode)
  (let ((editor (doc-editor doc)))
    (setf (fake-editor-asked editor) (list title mode))
    (fake-editor-mode-answer editor)))

;;; The fake's own size: 14, the default method's.

;;; --- window positions (snapshot.lisp) and the browser (menu.lisp)

(defmethod doc-geometry ((doc fake-document))
  (and (fake-window-open doc)
       (values-list (fake-geometry doc))))

(defmethod editor-aux-windows ((editor fake-editor))
  (append (and (fake-editor-diag-open editor) '(("errors" 10 20 300 100)))
          (and (fake-editor-insp-open editor) '(("inspector" 30 40 320 240)))
          (and (fake-editor-dbg-open editor) '(("debugger" 50 60 400 300)))))

(defmethod doc-open-url ((doc fake-document) url)
  (push url (fake-urls doc))
  (fake-editor-url-answer (doc-editor doc)))

(defmethod editor-toolkit-lines ((editor fake-editor))
  '("fake frontend 1.0"))

;;; --- the debugger and inspector windows (debugger.lisp, inspector.lisp)

(defmethod editor-debugger-open ((editor fake-editor) dbg)
  (setf (fake-editor-dbg-open editor) t
        (fake-editor-dbg-shown editor) (list (debugger-level dbg)
                                             (debugger-condition dbg)
                                             (debugger-restarts dbg)
                                             (debugger-has-continue dbg))
        (fake-editor-dbg-frames editor) '()
        (fake-editor-dbg-selected editor) nil
        (fake-editor-dbg-locals editor) '()))

(defmethod editor-debugger-close ((editor fake-editor))
  (setf (fake-editor-dbg-open editor) nil))

(defmethod editor-debugger-raise ((editor fake-editor))
  (setf (fake-editor-dbg-open editor) t)
  (incf (fake-editor-dbg-raised editor)))

(defmethod editor-debugger-frames ((editor fake-editor) rows)
  (setf (fake-editor-dbg-frames editor) rows
        (fake-editor-dbg-selected editor) nil))

(defmethod editor-debugger-select-frame ((editor fake-editor) n)
  (setf (fake-editor-dbg-selected editor) n))

(defmethod editor-debugger-locals ((editor fake-editor) rows)
  (setf (fake-editor-dbg-locals editor) rows))

(defmethod editor-inspector-open ((editor fake-editor) insp)
  (setf (fake-editor-insp-open editor) t
        (fake-editor-insp-shown editor) (list (inspector-type insp)
                                              (inspector-depth insp)
                                              (inspector-object insp)
                                              (inspector-parts insp))))

(defmethod editor-active-document ((editor fake-editor))
  (let ((active (fake-editor-active editor)))
    (or (and active (not (doc-closing active)) active)
        (first (shown-documents editor)))))

(defmethod doc-set-shown ((doc fake-document) flag)
  (setf (fake-shown doc) (and flag t)))

(defmethod editor-show-diagnostics ((editor fake-editor) rows &key open)
  (setf (fake-editor-diag-rows editor) rows
        (fake-editor-diag-selected editor) nil)
  (when (or open rows)
    (setf (fake-editor-diag-open editor) t)))

(defmethod editor-select-diagnostic ((editor fake-editor) row)
  (setf (fake-editor-diag-selected editor) row))

(defmethod editor-make-document ((editor fake-editor)
                                 &key path name lisp-mode)
  (make-instance 'fake-document :editor editor :path path :name name
                                :lisp-mode lisp-mode
                                :mirror (make-mirror)))

(defun make-fake (text &key (point 0) (lisp-mode t)
                       (editor (make-fake-editor)))
  "A document holding TEXT.  A `|' in TEXT is removed and marks the cursor."
  (let ((bar (position #\| text)))
    (when bar
      (setq text (concatenate 'string (subseq text 0 bar)
                              (subseq text (1+ bar)))
            point bar))
    (make-instance 'fake-document :editor editor :lisp-mode lisp-mode
                                  :mirror (make-mirror :text text :point point))))

(defun fake-state (doc)
  "The text with a `|' where the cursor is."
  (let ((text (fake-text doc)) (point (fake-point doc)))
    (concatenate 'string (subseq text 0 point) "|" (subseq text point))))

(defun fake-last-message (doc)
  (first (fake-messages doc)))

(defun lines (&rest lines)
  "LINES joined by newlines: (lines \"(a\" \" b)\")."
  (format nil "~{~A~^~%~}" lines))

;;; --- text access and editing: the mirror's ----------------------

(defmethod doc-point ((doc fake-document))
  (mirror-point (fake-mirror doc)))

(defmethod doc-set-point ((doc fake-document) index)
  (mirror-set-point (fake-mirror doc) index))

(defmethod doc-end ((doc fake-document))
  (mirror-end (fake-mirror doc)))

(defmethod doc-line-count ((doc fake-document))
  (mirror-line-count (fake-mirror doc)))

(defmethod doc-index-line ((doc fake-document) index)
  (mirror-index-line (fake-mirror doc) index))

(defmethod doc-line-index ((doc fake-document) y)
  (mirror-line-index (fake-mirror doc) y))

(defmethod doc-text ((doc fake-document) start end)
  (mirror-substring (fake-mirror doc) start end))

(defmethod doc-lines-text ((doc fake-document) y0 y1)
  (mirror-lines-text (fake-mirror doc) y0 y1))

(defmethod doc-insert ((doc fake-document) text)
  (mirror-insert (fake-mirror doc) text))

(defmethod doc-delete ((doc fake-document) start end)
  (mirror-delete (fake-mirror doc) start end))

(defmethod doc-move ((doc fake-document) motion)
  (mirror-move (fake-mirror doc) motion))

(defmethod doc-edit ((doc fake-document) operation)
  (mirror-edit (fake-mirror doc) operation))

(defmethod doc-clipboard-copy ((doc fake-document) start end cut)
  (setf (fake-clipboard doc) (doc-text doc start end))
  (when cut
    (doc-delete doc start end)))

;;; --- presentation ---------------------------------------------------

(defmethod doc-message ((doc fake-document) text)
  (push text (fake-messages doc)))

(defmethod doc-message-text ((doc fake-document))
  ;; A prompt's label takes the message line's place while it is open,
  ;; exactly as the MUI echo area shows it.
  (or (fake-mini-label doc) (first (fake-messages doc)) ""))

(defmethod doc-widget-command ((doc fake-document) command)
  "The few TextEditor.mcc commands the tests send through `TE': the
cursor as the class reports it (0-based), the cursor line, the four
POSITIONs.  NIL for anything else, as the class answers FALSE."
  (let ((words (split-words (string-upcase command))))
    (multiple-value-bind (y x) (doc-index-line doc (fake-point doc))
      (cond ((equal words '("GETCURSOR" "LINE")) (princ-to-string y))
            ((equal words '("GETCURSOR" "COLUMN")) (princ-to-string x))
            ((equal words '("GETLINE")) (doc-lines-text doc y y))
            ((equal words '("POSITION" "SOL")) (doc-move doc :line-start) t)
            ((equal words '("POSITION" "EOL")) (doc-move doc :line-end) t)
            ((equal words '("POSITION" "SOF")) (doc-move doc :text-start) t)
            ((equal words '("POSITION" "EOF")) (doc-move doc :text-end) t)
            (t nil)))))

(defmethod doc-beep ((doc fake-document))
  (incf (fake-beeps doc)))

(defmethod doc-show-arglist ((doc fake-document) text)
  (setf (fake-arglist doc) text))

(defmethod doc-colour ((doc fake-document) y x0 x1 colour)
  (push (list y x0 x1 colour) (fake-colours doc)))

;;; An iedit mark is recorded like a colour, so FAKE-LINE-COLOURS shows
;;; it (and shows it wiped by a recolour, as the host's runs are).
(defmethod doc-style ((doc fake-document) y x0 x1 style)
  (push (list y x0 x1 style) (fake-colours doc)))

(defmethod doc-call-quietly ((doc fake-document) function)
  (incf (fake-quiet-calls doc))
  (prog1 (funcall function)
    (setf (fake-quiet-end-point doc) (doc-point doc))))

(defmethod doc-reveal-point ((doc fake-document))
  (incf (fake-reveals doc)))

(defun fake-line-colours (doc y)
  "What line Y looks like after every DOC-COLOUR so far: (x0 x1 colour) for
each coloured run, left to right, as a painter's algorithm gives it."
  (let* ((width (length (doc-lines-text doc y y)))
         (pens (make-list width :initial-element nil)))
    (dolist (entry (reverse (fake-colours doc)))
      (destructuring-bind (ey x0 x1 colour) entry
        (when (= ey y)
          (loop for x from x0 below (min x1 width)
                do (setf (nth x pens) colour)))))
    (let ((runs '()) (x 0))
      (loop
        (when (>= x width)
          (return (nreverse runs)))
        (let ((pen (nth x pens)) (start x))
          (loop while (and (< x width) (eq (nth x pens) pen))
                do (incf x))
          (when pen
            (push (list start x pen) runs)))))))

;;; --- files and windows ---------------------------------------------

(defmethod doc-set-text ((doc fake-document) text)
  (mirror-set-text (fake-mirror doc) text))

(defmethod doc-modified-p ((doc fake-document))
  (mirror-modified (fake-mirror doc)))

(defmethod doc-set-modified ((doc fake-document) flag)
  (setf (mirror-modified (fake-mirror doc)) flag))

(defmethod doc-set-title ((doc fake-document) title)
  (setf (fake-title doc) title))

(defmethod doc-ask-file ((doc fake-document) title mode initial)
  (push (list :file title mode initial) (fake-asked doc))
  (pop (fake-answers doc)))

(defmethod doc-ask ((doc fake-document) question choices)
  (push (list question choices) (fake-asked doc))
  (let ((answer (pop (fake-answers doc))))
    (unless (member answer choices :test #'equal)
      (error "The test scripted ~S for a requester offering ~S."
             answer choices))
    answer))

(defmethod doc-activate ((doc fake-document))
  (incf (fake-activations doc))
  (let ((editor (doc-editor doc)))
    (when (fake-editor-p editor)
      (setf (fake-editor-active editor) doc))))

(defmethod doc-close-window ((doc fake-document))
  (setf (fake-window-open doc) nil))

;;; --- the minibuffer ------------------------------------------------

(defmethod doc-open-minibuffer ((doc fake-document) label initial)
  (setf (fake-mini-label doc) label
        (fake-mini-text doc) (copy-seq initial)))

(defmethod doc-close-minibuffer ((doc fake-document))
  (setf (fake-mini-label doc) nil
        (fake-mini-text doc) nil))

(defmethod doc-minibuffer-text ((doc fake-document))
  (fake-mini-text doc))

(defmethod doc-set-minibuffer-text ((doc fake-document) text)
  (setf (fake-mini-text doc) (copy-seq text)))

(defmethod doc-set-minibuffer-label ((doc fake-document) label)
  (setf (fake-mini-label doc) label))

(defmethod doc-show-completions ((doc fake-document) names index)
  (setf (fake-completions doc) names
        (fake-completion-index doc) index)
  (fake-lists-completions doc))

(defmethod doc-search ((doc fake-document) pattern backwards again)
  (mirror-search (fake-mirror doc) pattern backwards again))

(defun fake-prompt (doc)
  "The input line as the user sees it, label and contents; NIL when hidden."
  (and (fake-mini-text doc)
       (concatenate 'string (fake-mini-label doc) (fake-mini-text doc))))

;;; --- driving it -----------------------------------------------------

(defun type-minibuffer-key (doc key)
  "A key while the input line has the keyboard: the minibuffer's own keys
first, then the input line's editing, which is the widget's half -- the
protocol's default DOC-MINIBUFFER-EDIT, which is also what the port's KEY
uses."
  (or (minibuffer-key doc key)
      (doc-minibuffer-edit doc key)))

(defun type-keys (doc keys)
  "Feed the keys spelled in KEYS (\"C-x C-f\") to whatever has the keyboard:
the input line while a prompt is open, else HANDLE-KEY.  In the text an
unbound printable key self-inserts and an unbound BS deletes backwards,
which is the widget's half of the bargain; the list of the keys the Emacs
layer did NOT take is returned."
  (let ((passed '()))
    (dolist (key (split-key-sequence keys) (nreverse passed))
      (cond ((minibuffer-open-p doc)
             (type-minibuffer-key doc key)
             (note-cursor-moved doc))
            ((not (handle-key doc key))
             (push (key-to-string key) passed)
             (cond ((printable-key-p key)
                    (doc-insert doc (string (code-char (key-code key)))))
                   ((eql key +key-backspace+)
                    (doc-edit doc :backspace)))
             ;; In the class's order: a key it edits reports the cursor's
             ;; move inside MUIM_HandleEvent and the change after the
             ;; method (TextEditor.mcc's Dispatcher.c) -- the order that
             ;; wiped the highlight of a `)' just typed once.
             (note-cursor-moved doc)
             (note-text-changed doc))
            (t (note-cursor-moved doc))))))

(defun type-text (doc text)
  "Type the characters of TEXT, spaces included."
  (loop for c across text
        do (type-keys doc (if (char= c #\Space) "SPC" (string c)))))
