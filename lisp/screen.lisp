;;;; screen.lisp -- the screen the editor's windows open on, that screen's
;;;; font, and the text area's font: three choices of the View menu.
;;;;
;;;; Kept the theme's way (theme.lisp): each is one variable set by one
;;;; function of the init-file form's name, which tells the frontend and
;;;; writes the form into the init file.
;;;;
;;;;   (editor-screen :own)                 a screen of the editor's own
;;;;   (editor-screen "Workbench")          a public screen, by its name
;;;;   (editor-screen nil)                  wherever MUI's settings say
;;;;   (screen-mode #x29000 :width 640 :height 512 :depth 4)
;;;;   (screen-font "helvetica.font" :size 13)
;;;;   (editor-font "XCourier.font")        its size is `(font-size N)'
;;;;
;;;; SCREEN-MODE and SCREEN-FONT describe the editor's OWN screen; NIL is
;;;; the Workbench's.  Screens are the MUI editor's alone: a frontend that
;;;; has them lists the :SCREEN group (EDITOR-DYNAMIC-GROUPS), which is
;;;; also what the commands ask.  The editor font is every frontend's.
;;;;
;;;; Pure: no MUI, no OS types.

(in-package :clamacs)

(defparameter *screen-persist-comment*
  ";; Written by the View menu's Screen and Editor Font items")

(defvar *editor-screen* nil
  "Where the windows open: NIL (MUI's own choice), :OWN, or the name of a
public screen.")
(defvar *screen-mode* nil
  "The own screen's (DISPLAY-ID WIDTH HEIGHT DEPTH), or NIL for the
Workbench's.")
(defvar *screen-font* nil
  "The own screen's font, (NAME SIZE), or NIL for the Workbench's.")
(defvar *editor-font* nil
  "The text area's font by name, or NIL for the frontend's own.")

;;; ------------------------------------------------------------------
;;; The protocol
;;; ------------------------------------------------------------------

(defgeneric editor-apply-screen (editor)
  (:documentation "Bring the windows onto the screen *EDITOR-SCREEN*,
*SCREEN-MODE* and *SCREEN-FONT* describe.  Called whenever one of them
changes.  A frontend without screens does nothing.")
  (:method ((editor editor)) nil))

(defgeneric editor-apply-font (editor name)
  (:documentation "Show the text areas in the font NAME, or in the
frontend's own for NIL, at the size in effect (FONT-SIZE).")
  (:method ((editor editor) name)
    (declare (ignore name))
    nil))

(defgeneric editor-public-screens (editor)
  (:documentation "The names of the public screens open now.")
  (:method ((editor editor)) '()))

(defgeneric doc-ask-font (doc title name size fixed)
  (:documentation "The system's font requester, NAME and SIZE preselected
\(either may be NIL), fixed-width fonts alone when FIXED: the name and the
size chosen, NIL for a cancel, :NONE when the frontend has no such
requester.")
  (:method ((doc document) title name size fixed)
    (declare (ignore title name size fixed))
    :none))

(defgeneric doc-ask-screen-mode (doc title mode)
  (:documentation "The system's screen mode requester, MODE (as
*SCREEN-MODE* holds it, or NIL) preselected: the mode chosen, or NIL for a
cancel.")
  (:method ((doc document) title mode)
    (declare (ignore title mode))
    nil))

;;; ------------------------------------------------------------------
;;; The settings
;;; ------------------------------------------------------------------

(defun valid-setting-name-p (name)
  "A font's or a public screen's name: one line of text, and short enough
for the buffers the system takes it in."
  (and (stringp name) (<= 1 (length name) 60)
       (every (lambda (c) (<= 32 (char-code c))) name)))

(defun valid-screen-mode-p (mode)
  (and (consp mode) (= (length mode) 4)
       (every #'integerp mode)
       (destructuring-bind (id width height depth) mode
         (and (<= 0 id #xFFFFFFFF)
              (<= 320 width 16368) (<= 200 height 16384) (<= 1 depth 32)))))

(defun screen-setting-form-text (head value)
  "The init file's form for the setting HEAD at VALUE."
  (let ((*print-base* 10) (*print-radix* nil) (*print-case* :downcase))
    (cond ((null value) (format nil "(~A nil)" head))
          ((string= head "screen-mode")
           (destructuring-bind (id width height depth) value
             (format nil "(~A #x~X :width ~D :height ~D :depth ~D)" head id width height depth)))
          ((string= head "screen-font")
           (format nil "(~A ~S :size ~D)" head (first value) (second value)))
          (t (format nil "(~A ~S)" head value)))))

(defun keep-screen-setting (head value apply save)
  "The tail of every setting below: APPLY called with the running editor on
its task and, unless SAVE is NIL or the init file is loading its own form,
the form written.  Answers VALUE."
  (let ((editor *editor*))
    (when editor
      (theme-on-editor-task (lambda () (funcall apply editor)))))
  (when (and save *theme-persist*)
    (unless (init-form-persist head (screen-setting-form-text head value)
                               *screen-persist-comment*)
      (theme-note "Cannot write ~A; the setting holds for this session" *init-file*)))
  value)

(defun editor-screen (which &key (save t))
  "Open the windows on WHICH: NIL for MUI's own choice, :OWN for a screen
of the editor's own, a string for the public screen of that name.
Answers it, or NIL for anything else, which changes nothing."
  (cond ((or (null which) (eq which :own) (valid-setting-name-p which))
         (setq *editor-screen* which)
         (keep-screen-setting "editor-screen" which #'editor-apply-screen save))
        (t (theme-note "Editor screen ~S is neither :own nor a public screen's name" which)
           nil)))

(defun screen-mode (id &key (width 640) (height 512) (depth 4) (save t))
  "The mode of the editor's own screen: the display ID and the size, or
NIL for the Workbench's.  Answers *SCREEN-MODE*, or NIL for a mode that
makes no sense, which changes nothing."
  (let ((mode (and id (list id width height depth))))
    (cond ((or (null mode) (valid-screen-mode-p mode))
           (setq *screen-mode* mode)
           (keep-screen-setting "screen-mode" mode #'editor-apply-screen save))
          (t (theme-note "Screen mode ~S is not a display id with a sensible size" mode)
             nil))))

(defun screen-font (name &key (size 8) (save t))
  "The font of the editor's own screen -- its title bar and its menus, and
what MUI draws in the screen's font -- or NIL for the Workbench's."
  (let ((font (and name (list name size))))
    (cond ((or (null font) (and (valid-setting-name-p name) (valid-font-size-p size)))
           (setq *screen-font* font)
           (keep-screen-setting "screen-font" font #'editor-apply-screen save))
          (t (theme-note "Screen font ~S ~S is not a font name and a size" name size)
             nil))))

(defun editor-font (name &key (save t))
  "The text area's font: a diskfont's name on the Amiga, a font family on
the host, or NIL for the frontend's own.  Its size is FONT-SIZE's."
  (cond ((or (null name) (valid-setting-name-p name))
         (setq *editor-font* name)
         (keep-screen-setting "editor-font" name
                              (lambda (editor) (editor-apply-font editor name)) save))
        (t (theme-note "Editor font ~S is not a font name" name)
           nil)))

(defun font-file-name (name)
  "NAME as diskfont.library wants it, ending in `.font'."
  (let ((n (length name)))
    (if (and (> n 5) (string-equal (subseq name (- n 5)) ".font"))
        name
        (concatenate 'string name ".font"))))

(defun font-item-text (name size)
  "The font NAME at SIZE as TextEditor.mcc's prefs spell it: `XCourier/13', the
name without its `.font', which that class adds."
  (let ((name (font-file-name name)))
    (format nil "~A/~D" (subseq name 0 (- (length name) 5)) size)))

(defun fit-window (left top width height screen-width screen-height)
  "A window's place on a screen of another size: four values, no larger
than the screen and wholly on it."
  (let ((width (min width screen-width))
        (height (min height screen-height)))
    (values (max 0 (min left (- screen-width width)))
            (max 0 (min top (- screen-height height)))
            width height)))

;;; ------------------------------------------------------------------
;;; The View menu's Screen submenu
;;; ------------------------------------------------------------------

(defun screen-menu ()
  "The Screen submenu, (LABEL . COMMAND) and :BAR, and as second value the
command whose item is ticked: where the windows open now."
  (values '(("Default Screen" . clamacs-default-screen)
            ("Own Screen" . clamacs-own-screen)
            ("Public Screen..." . clamacs-public-screen)
            :bar
            ("Own Screen's Mode..." . clamacs-screen-mode)
            ("Own Screen's Font..." . clamacs-screen-font)
            ("Mode and Font as Workbench" . clamacs-screen-like-workbench))
          (cond ((null *editor-screen*) 'clamacs-default-screen)
                ((eq *editor-screen* :own) 'clamacs-own-screen)
                (t 'clamacs-public-screen))))

(defun screen-menu-pick (editor command)
  (let ((doc (editor-active-document editor)))
    (and doc (command-name command)
         (progn (run-command doc command) t))))

;;; ------------------------------------------------------------------
;;; The commands
;;; ------------------------------------------------------------------

(defun session-suffix (save)
  (if save "" " (this session)"))

(defun screens-here-p (doc)
  "Whether DOC's frontend has screens to choose from; says so when not."
  (or (and (member :screen (editor-dynamic-groups (doc-editor doc))) t)
      (progn (doc-message doc "Screens are the Amiga editor's; there is none to choose here")
             (doc-beep doc)
             nil)))

(define-command clamacs-default-screen (doc arg)
  "Open the windows where MUI's settings say, the default public screen as
a rule.  With `C-u' for this session only."
  (when (screens-here-p doc)
    (let ((save (eql arg 1)))
      (message doc "Screen: the default~A" (session-suffix save))
      (editor-screen nil :save save))))

(define-command clamacs-own-screen (doc arg)
  "Open the windows on a screen of the editor's own, a public one named
CLAMACS, in the mode and font picked for it or else the Workbench's.  With
`C-u' for this session only."
  (when (screens-here-p doc)
    (let ((save (eql arg 1)))
      (message doc "Screen: Clamacs' own~A" (session-suffix save))
      (editor-screen :own :save save))))

(define-command clamacs-public-screen (doc arg)
  "Open the windows on a public screen, picked by name with completion.
With `C-u' for this session only."
  (when (screens-here-p doc)
    (let ((save (eql arg 1))
          (names (editor-public-screens (doc-editor doc))))
      (prompt doc "Public screen: "
              (lambda (doc answer)
                ;; The system knows screens by name whatever the case.
                (let ((name (find answer names :test #'string-equal)))
                  (cond ((null name)
                         (message doc "No public screen named ~A" answer)
                         (doc-beep doc))
                        (t
                         (message doc "Screen: ~A~A" name (session-suffix save))
                         (editor-screen name :save save)))))
              :completer (lambda (prefix) (complete names prefix))))))

(defun own-screen-note ()
  "What a mode or font message adds while the windows are elsewhere."
  (if (eq *editor-screen* :own) "" ", used by View > Screen > Own Screen"))

(define-command clamacs-screen-mode (doc arg)
  "Pick the mode and depth of the editor's own screen in the screen mode
requester.  With `C-u' for this session only."
  (when (screens-here-p doc)
    (let* ((save (eql arg 1))
           (mode (doc-ask-screen-mode doc "Mode of Clamacs' own screen" *screen-mode*)))
      (cond ((null mode) (doc-message doc "Quit"))
            (t
             (destructuring-bind (id width height depth) mode
               (message doc "Own screen: ~D x ~D, ~D bits deep~A~A"
                        width height depth (own-screen-note) (session-suffix save))
               (screen-mode id :width width :height height :depth depth :save save)))))))

(define-command clamacs-screen-font (doc arg)
  "Pick the font of the editor's own screen -- its title bar and menus --
in the font requester.  With `C-u' for this session only."
  (when (screens-here-p doc)
    (let ((save (eql arg 1)))
      (multiple-value-bind (name size)
          (doc-ask-font doc "Font of Clamacs' own screen"
                        (first *screen-font*) (second *screen-font*) nil)
        (cond ((not (stringp name)) (doc-message doc "Quit"))
              (t
               (message doc "Own screen's font: ~A ~D~A~A" name size
                        (own-screen-note) (session-suffix save))
               (screen-font name :size size :save save)))))))

(define-command clamacs-screen-like-workbench (doc arg)
  "Give the editor's own screen the Workbench's mode and font again.  With
`C-u' for this session only."
  (when (screens-here-p doc)
    (let ((save (eql arg 1)))
      (message doc "Own screen: mode and font as the Workbench's~A~A"
               (own-screen-note) (session-suffix save))
      (screen-mode nil :save save)
      (screen-font nil :save save))))

(define-command clamacs-editor-font (doc arg)
  "Pick the text area's font by name: a fixed-width font of FONTS: on the
Amiga, a font family on the host; an empty name is the default font.  With
`C-u' for this session only."
  (let ((save (eql arg 1)))
    (prompt doc "Editor font: "
            (lambda (doc answer)
              (let ((name (string-trim " " answer)))
                (cond ((string= name "")
                       (message doc "Editor font: the default~A" (session-suffix save))
                       (editor-font nil :save save))
                      (t
                       (message doc "Editor font: ~A~A" name (session-suffix save))
                       (editor-font name :save save)))))
            :initial (or *editor-font* ""))))

(define-command clamacs-editor-font-requester (doc arg)
  "Pick the text area's font and its size in the font requester -- by name,
as `clamacs-editor-font' does, where there is no such requester."
  (let ((save (eql arg 1)))
    (multiple-value-bind (name size)
        (doc-ask-font doc "Editor font" *editor-font*
                      (effective-font-size (doc-editor doc)) t)
      (cond ((eq name :none) (clamacs-editor-font doc arg))
            ((null name) (doc-message doc "Quit"))
            (t
             (message doc "Editor font: ~A ~D~A" name size (session-suffix save))
             (editor-font name :save save)
             (font-size size :save save))))))

(define-command clamacs-default-editor-font (doc arg)
  "Back to the default font of the text area, at its default size.  With
`C-u' for this session only."
  (let ((save (eql arg 1)))
    (message doc "Editor font: the default~A" (session-suffix save))
    (editor-font nil :save save)
    (font-size nil :save save)))

;;; SCREEN [label]: the Screen submenu from a macro.
(define-port-verb "SCREEN" (editor arg)
  (dynamic-menu-verb editor :screen arg "no such item"))
