;;;; files.lisp -- files, buffers and windows.
;;;;
;;;; A document is one text in one window, so "buffer" and "window" commands
;;;; are both about documents: find-file loads into THIS window (as Emacs
;;;; does) unless the file already has one, find-file-other-window always
;;;; opens another, kill-buffer closes the window.  File I/O is Common Lisp's
;;;; own; the toolkit's part -- replacing the text, the modified flag, the
;;;; title, the file requester, the "unsaved changes" requester, raising and
;;;; closing a window, making a new one -- is the protocol below.
;;;;
;;;; The editor is 8-bit: files are read and written as ISO-8859-1, byte for
;;;; character, whatever the host's default encoding is.
;;;;
;;;; Pure: no MUI, no OS types.

(in-package :clamacs)

;;; ------------------------------------------------------------------
;;; The frontend's part
;;; ------------------------------------------------------------------

(defgeneric doc-set-text (doc text)
  (:documentation "Replace the whole text; the cursor goes to the start.
This is not an edit: the text is unmodified afterwards."))

(defgeneric doc-modified-p (doc))

(defgeneric doc-set-modified (doc flag))

(defgeneric doc-set-title (doc title)
  (:documentation "The window's title."))

(defgeneric doc-ask-file (doc title mode initial)
  (:documentation "The file requester: a path, or NIL when the user
cancelled.  MODE is NIL for a file to read, T for a file to write and
:DIRECTORY for a folder (Open Project: the drawers alone are listed, and
the folder chosen is the answer).  INITIAL is where it opens -- a
directory, or a file whose directory it shows and whose name it offers
(what Save As seeds it with); \"\" leaves that to the toolkit."))

(defgeneric doc-ask (doc question choices)
  (:documentation "A requester with QUESTION and one button per entry in
CHOICES -- a keyword with a label of its own, or a string shown as it is
(a system's name) -- the last of which is the cancel position.  Returns
the entry chosen (compare with EQUAL)."))

(defgeneric doc-activate (doc)
  (:documentation "Bring the window to the front and give its text the
keyboard."))

(defgeneric doc-close-window (doc)
  (:documentation "Take the window off the screen.  Called from inside the
window's own event handling, so a frontend retires the window here and
disposes of it later, from its event loop."))

(defgeneric editor-make-document (editor &key path name lisp-mode)
  (:documentation "A new document in a window of its own, empty and named
NAME; the caller loads PATH into it."))

;;; ------------------------------------------------------------------
;;; The file as it was when the text and the file last agreed
;;; ------------------------------------------------------------------

(defun file-stamp (path)
  "What tells one state of the file PATH from another: its write date and
its length (the date alone has a second's resolution).  NIL when there is
no such file, or it cannot be looked at."
  (handler-case
      (and (probe-file path)
           (cons (file-write-date path)
                 (with-open-file (in path :element-type '(unsigned-byte 8))
                   (file-length in))))
    (error () nil)))

(defun doc-note-file (doc)
  "DOC's text and its file agree now: it was just read or written."
  (setf (doc-file-stamp doc) (and (doc-path doc) (file-stamp (doc-path doc)))
        (doc-file-warned doc) nil))

(defun doc-file-changed-p (doc)
  "Whether DOC's file is there and is not as DOC last read or wrote it:
someone else wrote it.  A file that went away has not changed -- the next
save simply writes it again."
  (let ((stamp (and (doc-path doc) (file-stamp (doc-path doc)))))
    (and stamp (not (equal stamp (doc-file-stamp doc))))))

;;; ------------------------------------------------------------------
;;; Names and modes
;;; ------------------------------------------------------------------

(defparameter *unnamed* "(unnamed)")

(defun path-basename (path)
  "What follows the last `/' or `:' -- AmigaDOS and POSIX paths alike."
  (let ((cut (position-if (lambda (c) (or (char= c #\/) (char= c #\:)))
                          path :from-end t)))
    (if cut (subseq path (1+ cut)) path)))

(defun path-directory (path)
  "PATH up to and including its last `/' or `:'; \"\" when it has none."
  (subseq path 0 (- (length path) (length (path-basename path)))))

(defun doc-directory (doc)
  "Where a file prompt of DOC starts: its file's directory, else its
perspective's project directory (perspective.lisp), else nowhere in
particular (\"\")."
  (let ((path (doc-path doc)))
    (cond (path (path-directory path))
          (t (let ((p (doc-perspective doc)))
               (or (and p (perspective-root p)) ""))))))

(defun doc-prompt-directory (doc)
  "What `find-file' seeds its line with: the project directory in a
buffer without a file, nothing otherwise -- a file-backed buffer's
prompt stays empty, so a macro that types a whole path there is
unaffected."
  (if (doc-path doc) "" (doc-directory doc)))

(defun doc-window-title (doc title)
  "What DOC's window shows in its title bar when DOC is titled TITLE (its
name, or the REPL's title naming the perspective): the file's FULL PATH
for a file window, since the name alone -- `tasks-test.lisp' -- says
nothing of which project's it is, and TITLE for a buffer without a file.
Both frontends' DOC-SET-TITLE go through it; a tab or the Buffers menu
keeps the name."
  (or (doc-path doc) title))

(defparameter *lisp-init-files* '(".clamacsrc" ".amilisprc" ".clamigarc")
  "Files of Lisp forms without an extension that says so: the init files
of the editor and of amilisp, its old name's included.")

(defun lisp-path-p (path)
  "Is PATH a file of Lisp, by its extension or as one of
*LISP-INIT-FILES* -- which are looked up whatever the case, as the Amiga's
file systems do?"
  (let ((dot (position #\. path :from-end t)))
    (and dot
         (or (member (subseq path dot) '(".lisp" ".lsp" ".cl" ".asd")
                     :test #'string=)
             (member (path-basename path) *lisp-init-files*
                     :test #'string-equal))
         t)))

(defun doc-holds-file-p (doc)
  "Is this a file window -- one that find-file may load another file into?
A window with a path is; so is the unnamed window the editor opens at
startup.  The scratch windows (*description*, *errors*, ...: no path, a name
of their own) keep their text and get a new window instead."
  (and (or (doc-path doc) (equal (doc-name doc) *unnamed*)) t))

(defun set-lisp-mode (doc lisp-mode)
  (let ((lisp-mode (and lisp-mode t)))
    (unless (eq lisp-mode (and (doc-lisp-mode doc) t))
      (setf (doc-lisp-mode doc) lisp-mode
            (doc-keys doc) (make-keystate (global-keymap)
                                          (and lisp-mode (lisp-keymap))))
      (doc-lisp-mode-changed doc))))

(defun visit-path (doc path)
  "DOC now shows PATH: the name, the title, the mode and the state that
belonged to the old text."
  (setf (doc-path doc) path
        (doc-name doc) (path-basename path)
        (doc-mark doc) nil
        (doc-paren-shown doc) nil)
  (doc-set-title doc (doc-name doc))
  (doc-note-file doc)
  (set-lisp-mode doc (lisp-path-p path))
  ;; A tool buffer that became a file is a source now: it joins the
  ;; perspective in front (perspective.lisp).
  (perspective-adopt doc))

;;; ------------------------------------------------------------------
;;; Reading and writing
;;; ------------------------------------------------------------------

;;; A file's bytes are the system's character set: Latin-1 on an Amiga
;;; (what TextEditor.mcc draws and the system's fonts hold -- the editor's
;;; text is 8-bit there), UTF-8 on the host, where a German umlaut in a
;;; file read as Latin-1 came out as two characters (2026-11-06).  The
;;; choice is made when this file LOADS, never with #+amigaos: the
;;; release compiles the FASL with the host binary.  A file on the host
;;; that is not valid UTF-8 is a Latin-1 file and is read as one -- and
;;; written back as one, since the document remembers what it was read
;;; with (DOC-CODING): a source shared with an Amiga is not turned into
;;; UTF-8 by a save on the Mac.

(defvar *text-external-format*
  (if (member :amigaos *features*) :latin-1 :utf-8)
  "The external format files are read and written with: :LATIN-1 on an
Amiga, :UTF-8 elsewhere.  READ-FILE-TEXT falls back to Latin-1 for a file
that is not valid UTF-8 and says so in its second value.")

(defun count-fffd-bytes (latin)
  "How often the bytes EF BF BD (UTF-8 for U+FFFD) occur in LATIN, a
file's text read as Latin-1."
  (let ((n 0) (e (code-char #xEF)) (b (code-char #xBF)) (d (code-char #xBD)))
    (loop for i from 0 to (- (length latin) 3)
          when (and (char= (char latin i) e)
                    (char= (char latin (+ i 1)) b)
                    (char= (char latin (+ i 2)) d))
            do (incf n))
    n))

(defun read-file-text (path)
  "The contents of PATH as a string, or NIL when it cannot be read; the
second value is the external format the file was read with -- the
default, or :LATIN-1 for a file that is not valid UTF-8 (the runtime's
decoder puts U+FFFD where a byte starts no sequence, and a Latin-1 file
has such a byte wherever it has an umlaut)."
  (flet ((read-with (format)
           (with-open-file (in path :external-format format)
             ;; A general CHARACTER string: the runtime's plain MAKE-STRING
             ;; is 8-bit and a code point above 255 stored into it keeps
             ;; its low byte only.
             (let* ((text (make-string (file-length in) :element-type 'character))
                    (n (read-sequence text in)))
               (if (= n (length text)) text (subseq text 0 n))))))
    (handler-case
        (let* ((format *text-external-format*)
               (text (read-with format)))
          (if (and (eq format :utf-8) (find (code-char #xFFFD) text))
              ;; A U+FFFD is a decode error unless the file really holds
              ;; the character (bytes EF BF BD): compare the count of
              ;; U+FFFD with the count of that byte triple in the Latin-1
              ;; reading; a stray byte makes the first count the larger.
              (let ((latin (read-with :latin-1)))
                (if (= (count (code-char #xFFFD) text)
                       (count-fffd-bytes latin))
                    (values text format)
                    (values latin :latin-1)))
              (values text format)))
      (error () nil))))

(defun write-file-text (path text &optional (format *text-external-format*))
  "Write TEXT to PATH in the external FORMAT.  True when it was written."
  (handler-case
      (with-open-file (out path :direction :output :if-exists :supersede
                                :external-format format)
        (write-string text out)
        t)
    (error () nil)))

(defun delete-quietly (path)
  "Remove PATH if it exists; a failure is nobody's concern (a launch's
scratch files)."
  (ignore-errors (when (probe-file path) (delete-file path))))

;;; ------------------------------------------------------------------
;;; Version cookies, and what the startup check says about TextEditor.mcc
;;; ------------------------------------------------------------------
;;;
;;; An Amiga binary names its version in a `$VER:' cookie (`TextEditor.mcc
;;; 15.56 (08.06.2021) ...'), which `Version FILE full' prints.  The MUI
;;; frontend reads it off the class FILE when MUI would not make an object
;;; of the class: a bare object's MUIA_Version is the version of a class
;;; that OPENS, and one that is too old for MUI, built for another system
;;; or short of a library it needs answers nothing -- so a requester that
;;; said only "did not open" over an installed file was no help (2026-10-27).

(defconstant +te-min-version+ 15)
(defconstant +te-min-revision+ 29)
(defparameter *texteditor-file* "MUI:Libs/mui/TextEditor.mcc"
  "Where MUI loads the class from.")

(defun version-at-least (version revision min-version min-revision)
  (or (> version min-version)
      (and (= version min-version) (>= revision min-revision))))

(defun file-version-string (path)
  "The text of the first `$VER:' cookie in the file at PATH, up to the end
of its line (a NUL, LF or CR) and without the blanks around it; NIL when
the file cannot be read or carries none.  Read in pieces -- a class library
is a few hundred KB -- with the cookie's own text capped at 200 characters."
  (handler-case
      (with-open-file (in path :element-type '(unsigned-byte 8))
        (let ((buffer (make-array 4096 :element-type '(unsigned-byte 8)))
              (cookie (map 'vector #'char-code "$VER:"))
              (matched 0)
              (collecting nil)
              (text (make-array 32 :element-type 'character
                                   :adjustable t :fill-pointer 0)))
          (flet ((done ()
                   (let ((trimmed (string-right-trim '(#\Space #\Tab) text)))
                     (return-from file-version-string
                       (and (plusp (length trimmed)) trimmed)))))
            (loop
              (let ((end (read-sequence buffer in)))
                (when (zerop end)
                  (return (and collecting (done))))
                (dotimes (i end)
                  (let ((byte (aref buffer i)))
                    (cond (collecting
                           (when (or (zerop byte) (= byte 10) (= byte 13)
                                     (>= (length text) 200))
                             (done))
                           ;; The blanks after the colon are not the text.
                           (unless (and (zerop (length text))
                                        (or (= byte 32) (= byte 9)))
                             (vector-push-extend (code-char byte) text)))
                          ((= byte (aref cookie matched))
                           (incf matched)
                           (when (= matched (length cookie))
                             (setf collecting t)))
                          (t
                           (setf matched (if (= byte (aref cookie 0)) 1 0)))))))))))
    (error () nil)))

(defun parse-version-string (text)
  "The version and revision named in a cookie's TEXT -- the first `N.M' of
digits, 15 and 56 for `TextEditor.mcc 15.56 (08.06.2021)' -- as two values,
or NIL when there is none."
  (let ((length (length text)) (i 0))
    (flet ((digits (start)
             (let ((end start))
               (loop while (and (< end length) (digit-char-p (char text end)))
                     do (incf end))
               end)))
      (loop while (< i length)
            do (let ((end (digits i)))
                 (if (and (> end i) (< end length) (char= (char text end) #\.)
                          (> (digits (1+ end)) (1+ end)))
                     (return-from parse-version-string
                       (values (parse-integer text :start i :end end)
                               (parse-integer text :start (1+ end)
                                                   :end (digits (1+ end)))))
                     (setf i (1+ (max i (1- end))))))))
    nil))

(defun texteditor-check-message (version revision file-found-p file-cookie)
  "What the startup requester says about TextEditor.mcc, or NIL when the
class will do.  VERSION and REVISION are what a bare object of the class
answered, VERSION NIL when MUI made none; then FILE-FOUND-P says whether
the class file is there and FILE-COOKIE is its version cookie's text (NIL
without one)."
  (let ((need (format nil "You need at least TextEditor.mcc ~D.~D (Aminet dev/mui/MCC_TextEditor.lha)."
                      +te-min-version+ +te-min-revision+)))
    (flet ((too-old (v r &optional tail)
             (format nil "The TextEditor MUI component is too old: TextEditor.mcc ~D.~D is installed~@[~A~].~%~A"
                     v r tail need)))
      (cond ((and version
                  (version-at-least version revision +te-min-version+ +te-min-revision+))
             nil)
            (version (too-old version revision))
            ((not file-found-p)
             (format nil "The TextEditor MUI component is not installed: there is no ~A.~%~A"
                     *texteditor-file* need))
            (t
             (multiple-value-bind (fv fr)
                 (and file-cookie (parse-version-string file-cookie))
               (if (and fv (not (version-at-least fv fr +te-min-version+ +te-min-revision+)))
                   (too-old fv fr ", and it did not open")
                   (format nil "The TextEditor MUI component did not open, though ~A is installed~@[ (~A)~].  Either it is a build for another system, a library it needs is missing (locale, layers, keymap, rexxsyslib, diskfont, iffparse), or an older copy is still in memory: try `Avail flush' and start Clamacs again.~%~A"
                           *texteditor-file* file-cookie need))))))))

(defun show-file-text (doc path text &optional coding)
  (doc-set-text doc text)
  (setf (doc-coding doc) coding)
  (visit-path doc path)
  ;; The arglist shown belonged to the old text (introspect.lisp).
  (forget-arglist doc)
  (colour-all doc)
  t)

(defun load-file (doc path)
  "Show the file PATH in DOC.  NIL, with DOC untouched, when it cannot be
read."
  (multiple-value-bind (text coding) (read-file-text path)
    (and text (show-file-text doc path text coding))))

(defun ensure-file-directory (doc path)
  "The directory PATH is in, made when it is not there yet -- after asking,
as Emacs's save does: `C-x C-f src/foo.lisp' in a project opened on an
empty folder names a directory nobody made.  True when the directory is
there to write into; a refusal, or a directory that could not be made,
says so and answers NIL.  A path without a directory part is the current
directory's, which exists."
  (let ((dir (path-directory path)))
    (cond ((or (string= dir "") (directory-exists-p dir)) t)
          ((not (eq (doc-ask doc (format nil "Directory ~A does not exist; create?" dir)
                              '(:yes :no))
                    :yes))
           (message doc "Not saved: ~A does not exist" dir)
           nil)
          ((progn (ignore-errors (ensure-directories-exist path))
                  (directory-exists-p dir))
           t)
          (t
           (message doc "Cannot create ~A" dir)
           nil))))

(defun revert-file (doc)
  "Read DOC's file again, dropping the text DOC has; the cursor stays at
its index as far as the new text reaches.  True when it was read."
  (multiple-value-bind (text coding) (read-file-text (doc-path doc))
    (cond ((null text)
           (message doc "Cannot read ~A" (doc-path doc))
           nil)
          (t
           (let ((point (doc-point doc)))
             ;; The occurrences and the highlight belonged to the old text.
             (iedit-end doc)
             (doc-set-text doc text)
             (setf (doc-coding doc) coding
                   (doc-mark doc) nil
                   (doc-mark-active doc) nil
                   (doc-paren-shown doc) nil)
             (doc-note-file doc)
             (forget-arglist doc)
             (colour-all doc)
             (doc-set-point doc (min point (doc-end doc))))
           t))))

(defun check-file-on-disk (doc)
  "DOC has the user's attention again (its window got the keyboard): see
whether someone else wrote its file meanwhile.  A buffer without changes
of its own is read again, and says so; one with changes keeps them and
says, once per change of the file, that the two differ -- the save will
ask (SAVE-FILE).  Never a requester: this runs from a window's activation.
True when the file had changed."
  (when (and (doc-path doc)
             (not (doc-closing doc))
             (not (doc-minibuffer doc))
             (doc-file-changed-p doc))
    (cond ((not (doc-modified-p doc))
           (when (revert-file doc)
             (message doc "~A changed on disk: read again" (doc-name doc))))
          (t
           (let ((stamp (file-stamp (doc-path doc))))
             (unless (equal stamp (doc-file-warned doc))
               (setf (doc-file-warned doc) stamp)
               (message doc "~A changed on disk; M-x revert-buffer reads it again"
                        (doc-name doc))
               (doc-beep doc)))))
    t))

(defun overwrite-changed-file-p (doc path)
  "Before DOC is saved to PATH: when that is its own file and someone else
wrote it since DOC read it, ask.  True when the save may go on; Revert
reads the file again instead, and neither that nor Cancel saves."
  (or (not (equal path (doc-path doc)))
      (not (doc-file-changed-p doc))
      (case (doc-ask doc (format nil "~A changed on disk since it was read."
                                 (doc-name doc))
                     '(:overwrite :revert :cancel))
        (:overwrite t)
        (:revert (revert-file doc)
                 nil)
        (t (message doc "Not saved: ~A changed on disk" (doc-name doc))
           nil))))

(defun save-file (doc path)
  "Write DOC's text to PATH, which becomes its file, in the format the
file was read with -- after asking, when the file was changed by someone
else since DOC read it.  Says what happened."
  (cond ((not (ensure-file-directory doc path)) nil)
        ((not (overwrite-changed-file-p doc path)) nil)
        ((write-file-text path (doc-text doc 0 (doc-end doc))
                          (or (doc-coding doc) *text-external-format*))
         (unless (equal path (doc-path doc))
           (let ((point (doc-point doc)) (mark (doc-mark doc))
                 (shown (doc-paren-shown doc)))
             ;; VISIT-PATH drops PAREN-SHOWN without telling the widget: take
             ;; the highlight down first, or it is left painted with nothing
             ;; that will ever clear it.
             (when shown
               (doc-colour doc (car shown) (cdr shown) (1+ (cdr shown)) nil))
             (visit-path doc path)
             (setf (doc-mark doc) mark)
             (doc-set-point doc point)
             ;; Recolour: harmless when the mode did not change, needed when
             ;; it did (LOAD-FILE's SHOW-FILE-TEXT does the same).
             (colour-all doc)))
         (doc-note-file doc)
         (doc-set-modified doc nil)
         (message doc "Wrote ~A" path)
         t)
        (t
         (message doc "Cannot write ~A" path)
         nil)))

(defun release-text (doc)
  "Before DOC's text is replaced or its window closed: ask about unsaved
changes.  True when the text may go -- it was clean, saved, or discarded.
An unnamed buffer cannot be saved in place, so it is only offered Discard
and Cancel."
  (let ((question (format nil "~A has unsaved changes." (doc-name doc))))
    (cond ((not (doc-modified-p doc)) t)
          ((null (doc-path doc))
           (eq (doc-ask doc question '(:discard :cancel)) :discard))
          (t
           (case (doc-ask doc question '(:save :discard :cancel))
             (:save (save-file doc (doc-path doc)))
             (:discard t)
             (t nil))))))

;;; ------------------------------------------------------------------
;;; Opening and closing
;;; ------------------------------------------------------------------

(defun live-documents (editor)
  "The open documents, oldest first."
  (reverse (remove-if #'doc-closing (editor-documents editor))))

(defun find-document-by-path (editor path)
  "The window showing PATH.  AmigaDOS paths are case-insensitive, and
amilisp spells a path back (a diagnostic's, a source location's) as it
was given, not necessarily as the window was opened."
  (find-if (lambda (doc)
             (let ((p (doc-path doc)))
               (and p (string-equal p path))))
           (live-documents editor)))

(defun find-scratch-document (editor name)
  "The scratch window called NAME -- no file, a name of its own."
  (find-if (lambda (doc)
             (and (null (doc-path doc)) (equal (doc-name doc) name)))
           (live-documents editor)))

(defun ensure-scratch-document (editor name lisp-mode)
  "The scratch window NAME (*clamacs-description*, ...), made when there
is none, in LISP-MODE or not.  NIL when no window could be made."
  (let ((doc (find-scratch-document editor name)))
    (cond (doc
           (set-lisp-mode doc lisp-mode)
           doc)
          (t
           (editor-make-document editor :name name :lisp-mode lisp-mode)))))

(defun new-file-note (doc path)
  "What a buffer for a file nobody wrote yet says: `(New file)', and that
its directory is missing too when it is -- the save will offer to make it
(ENSURE-FILE-DIRECTORY)."
  (let ((dir (path-directory path)))
    (doc-message doc (if (or (string= dir "") (directory-exists-p dir))
                         "(New file)"
                         "(New file; its directory does not exist yet)"))))

(defun open-document (editor path)
  "A new window showing PATH (NIL: an unnamed Lisp buffer; a name no file
has yet: a new buffer with that name, exactly as in Emacs).  NIL when the
file is there but cannot be read."
  (if (null path)
      (editor-make-document editor :name *unnamed* :lisp-mode t)
      (multiple-value-bind (text coding) (read-file-text path)
        (when (or text (not (probe-file path)))
          ;; PATH goes in at creation: the window's role (snapshot.lisp)
          ;; is a file window's from the start.
          (let ((doc (editor-make-document editor
                                           :path path
                                           :name (path-basename path)
                                           :lisp-mode (lisp-path-p path))))
            (cond (text (show-file-text doc path text coding))
                  (t (visit-path doc path)
                     (new-file-note doc path)))
            doc)))))

(defun find-file-named (doc path other-window)
  (let* ((editor (doc-editor doc))
         (open (and (not other-window) (find-document-by-path editor path))))
    (cond
      ;; A file that is open already has a window: go there, as Emacs
      ;; switches to the buffer it already has -- brought over from
      ;; another perspective first, since a window cannot be in two.
      (open
       (let ((from (and (not (doc-shown-p open)) (perspective-bring-over editor open))))
         (doc-activate open)
         (when from
           (message open "~A brought over from ~A" (doc-name open) (perspective-label from)))))
      ((and (not other-window) (doc-holds-file-p doc))
       (when (release-text doc)
         (cond ((load-file doc path))
               ((probe-file path)
                (message doc "Cannot open ~A" path))
               (t
                (doc-set-text doc "")
                (visit-path doc path)
                (new-file-note doc path)))))
      ((null (open-document editor path))
       (message doc "Cannot open ~A" path)))))

;;; ------------------------------------------------------------------
;;; Asking for a file: the prompt and the requester
;;; ------------------------------------------------------------------

;;; Two ways in, as in Emacs on a GUI: the keys open a prompt in the
;;; minibuffer, the menu opens the requester.  At the prompt TAB completes
;;; the name against the directory typed so far, and on a line that names
;;; no file yet -- empty, or a bare directory -- TAB (or RET) opens the
;;; requester there instead, which the label says.  The C editor hid the
;;; requester behind RET on an empty line and nothing else, and nobody
;;; found it.

(defun directory-only-p (text)
  "Whether TEXT names no file: empty, or ending in a `/' or `:'."
  (or (string= text "")
      (let ((last (char text (1- (length text)))))
        (or (char= last #\/) (char= last #\:)))))

(defun complete-path (text)
  "Completion of the file name in TEXT against its directory, as COMPLETE
answers: the matching paths, directories with a `/' after them so the
next TAB descends, and their common prefix; as third value the matches'
base names, which is what the echo area lists (the directory is on the
line already).  The name part is matched
without regard to case (AmigaDOS has none; nor does the Mac), and the
completion is the file's own spelling.  COMPLETE finds the common prefix
case-sensitively, so two matches that differ only in case inside the typed
part share less than TEXT: the line then stays as typed, and TAB only
counts.  A directory that cannot be listed matches nothing."
  (let* ((dir (path-directory text))
         (name (path-basename text))
         (n (length name))
         (paths (ignore-errors
                 (mapcar #'namestring
                         (directory (concatenate 'string dir "*")))))
         (matches '()))
    (dolist (path paths)
      (let ((base (path-basename (string-right-trim "/" path))))
        (when (and (>= (length base) n)
                   (string-equal name base :end2 n))
          (push (concatenate 'string dir base
                             (if (directory-only-p path) "/" ""))
                matches))))
    (multiple-value-bind (matches common) (complete (nreverse matches) "")
      (values matches
              (if (< (length common) (length text)) text common)
              (mapcar (lambda (path)
                        ;; The base name, a directory's `/' kept.
                        (subseq path (length dir)))
                      matches)))))

;;; ------------------------------------------------------------------
;;; A folder opened as a whole
;;; ------------------------------------------------------------------

;;; What a folder handed to the editor stands for (a drop on a window, the
;;; Finder's open): the text files directly in it.  Not what is below it
;;; -- that is a project's, and Open Project is the way to one -- and not
;;; what an editor cannot show.

(defparameter *folder-file-limit* 100
  "The most files a folder opened as a whole brings up: a Downloads folder
dropped by mistake must not be a thousand tabs.")

(defun text-file-p (path)
  "Whether PATH can be read and reads as text: no NUL among its first
1024 characters (what git and grep go by).  An empty file is text."
  (handler-case
      (with-open-file (in path :external-format :latin-1)
        (let* ((head (make-string 1024))
               (n (read-sequence head in)))
          (not (find (code-char 0) head :end n))))
    (error () nil)))

(defun folder-text-files (dir)
  "The text files directly in the folder DIR, by name: no subfolder, no
dot file (DIRECTORY's `*' matches none), nothing that is not text
\(TEXT-FILE-P).  At most *FOLDER-FILE-LIMIT* of them; the second value is
how many more there were.  A folder that cannot be listed has none."
  (let* ((dir (normalize-directory dir))
         (files (sort (remove-if-not
                       #'text-file-p
                       (remove-if #'directory-only-p
                                  (ignore-errors
                                   (mapcar #'namestring
                                           (directory (concatenate 'string dir "*"))))))
                      #'string<))
         (more (max 0 (- (length files) *folder-file-limit*))))
    (values (if (> more 0) (subseq files 0 *folder-file-limit*) files)
            more)))

(defun ask-file-then (doc title mode initial continuation)
  "The requester, titled TITLE, in MODE (DOC-ASK-FILE's: NIL, T or
:DIRECTORY), opening at INITIAL; the path chosen goes to CONTINUATION
with DOC, and into the file history.  Nothing happens when the user
cancelled."
  (let ((path (doc-ask-file doc title mode initial)))
    (when path
      (hist-add (editor-file-history (doc-editor doc)) path)
      (funcall continuation doc path)
      t)))

(defun prompt-for-file (doc label continuation &key (initial "") save
                                                    (title (string-right-trim ": " label)))
  "Prompt for a path with LABEL, completing on TAB.  A line that names no
file (empty, or a directory) opens the requester TITLE there on TAB or
RET; an empty line opens it where INITIAL points, or in the buffer's own
directory.  CONTINUATION gets DOC and the path, unless the user
cancelled."
  (flet ((requester (text)
           ;; From the completer the prompt is still open: it goes before
           ;; the continuation, which may open the next one.
           (let ((seed (cond ((string/= text "") text)
                             ((string/= initial "") initial)
                             (t (doc-directory doc)))))
             (ask-file-then doc title save seed
                            (lambda (doc path)
                              (when (minibuffer-open-p doc)
                                (minibuffer-finish doc))
                              (funcall continuation doc path))))))
    (prompt doc (format nil "~A (TAB: browse): " (string-right-trim ": " label))
            (lambda (doc answer)
              (if (string= answer "")
                  (requester "")
                  (funcall continuation doc answer)))
            :initial initial
            :completer (lambda (text)
                         (if (directory-only-p text)
                             (progn (requester text) :handled)
                             (complete-path text)))
            :history (editor-file-history (doc-editor doc)))))

(define-command find-file (doc arg)
  "Open a file, asked for in the minibuffer with completion (a new buffer for a new name)."
  (declare (ignore arg))
  (prompt-for-file doc "Find file: "
                   (lambda (doc path) (find-file-named doc path nil))
                   :initial (doc-prompt-directory doc)
                   :title "Open"))

(define-command find-file-other-window (doc arg)
  "Open a file in a window of its own."
  (declare (ignore arg))
  (prompt-for-file doc "Find file: "
                   (lambda (doc path) (find-file-named doc path t))
                   :initial (doc-prompt-directory doc)
                   :title "Open in New Window"))

;;; The menu's entrances: Open... and friends carry an ellipsis, so they
;;; open the requester itself, the way Emacs's File menu does with a
;;; mouse.  Each is a command in its own right, for `M-x' or a key of
;;; the user's.

(define-command find-file-requester (doc arg)
  "Open a file chosen in the requester, as `find-file' opens one typed."
  (declare (ignore arg))
  (ask-file-then doc "Open" nil (doc-directory doc)
                 (lambda (doc path) (find-file-named doc path nil))))

(define-command find-file-other-window-requester (doc arg)
  "Open a file chosen in the requester in a window of its own."
  (declare (ignore arg))
  (ask-file-then doc "Open in New Window" nil (doc-directory doc)
                 (lambda (doc path) (find-file-named doc path t))))

(define-command clamacs-new-buffer (doc arg)
  "Open an empty, unnamed Lisp buffer in a new window."
  (declare (ignore arg))
  (unless (open-document (doc-editor doc) nil)
    (doc-message doc "Cannot open a new window")
    (doc-beep doc)))

(define-command write-file (doc arg)
  "Save the buffer under a name asked for in the minibuffer."
  (declare (ignore arg))
  (prompt-for-file doc "Write file: " #'save-file
                   :initial (or (doc-path doc) "") :save t :title "Save As"))

(define-command write-file-requester (doc arg)
  "Save the buffer under a name chosen in the requester, which offers its
current one."
  (declare (ignore arg))
  (ask-file-then doc "Save As" t (or (doc-path doc) "") #'save-file))

(define-command revert-buffer (doc arg)
  "Read the buffer's file again, dropping the buffer's text -- after
asking, when the buffer has changes of its own."
  (declare (ignore arg))
  (cond ((null (doc-path doc))
         (message doc "~A has no file" (doc-name doc)))
        ((or (not (doc-modified-p doc))
             (eq (doc-ask doc (format nil "Discard the changes to ~A and read its file again?"
                                      (doc-name doc))
                          '(:discard :cancel))
                 :discard))
         (when (revert-file doc)
           (message doc "Reverted ~A" (doc-name doc))))))

(define-command save-buffer (doc arg)
  "Save the buffer to its file, asking for a name when it has none."
  (if (doc-path doc)
      (save-file doc (doc-path doc))
      (write-file doc arg)))

(define-command save-buffer-requester (doc arg)
  "Save: in place when the buffer has a file, else under a name from the
requester -- the menu's Save, which never drops into the minibuffer."
  (if (doc-path doc)
      (save-file doc (doc-path doc))
      (write-file-requester doc arg)))

(defun close-document (doc &optional (ask t))
  "Close DOC's window, asking about unsaved changes first when ASK.  Saving
an unnamed buffer needs a name: the requester opens (the user is in a
requester already) and the window stays."
  (unless (doc-closing doc)
    ;; A transcript is not a file: the REPL window never asks to save, and
    ;; closing it stops amilisp's REPL thread (repl.lisp).
    (when (doc-repl doc)
      (repl-closed doc)
      (setq ask nil))
    (when (and ask (doc-modified-p doc))
      ;; A question about a hidden buffer (a quit, Close Project) is
      ;; asked in front of it (perspective.lisp).
      (unless (doc-shown-p doc)
        (let ((p (perspective-of-document (doc-editor doc) doc)))
          (when p (perspective-switch (doc-editor doc) p :say nil))))
      (case (doc-ask doc (format nil "~A has unsaved changes." (doc-name doc))
                     '(:save :discard :cancel))
        (:save
         (cond ((null (doc-path doc))
                ;; Named and written in the requester: the close goes on.
                (write-file-requester doc 1)
                (when (or (null (doc-path doc)) (doc-modified-p doc))
                  (return-from close-document nil)))
               ((not (save-file doc (doc-path doc)))
                (return-from close-document nil))))
        (:discard)
        (t (return-from close-document nil))))
    (setf (doc-closing doc) t)
    (doc-close-window doc)
    ;; Out of its perspective; when that emptied the one in front, another
    ;; with buffers comes in front (perspective.lisp).
    (perspective-forget doc)
    t))

(define-command kill-buffer (doc arg)
  "Close the buffer and its window, asking about unsaved changes."
  (declare (ignore arg))
  (close-document doc))

(defun next-document (doc)
  "The document after DOC among the shown ones -- the perspective in
front's and the tool buffers -- cyclically."
  (let* ((docs (shown-documents (doc-editor doc)))
         (rest (rest (member doc docs))))
    (or (first rest) (first docs))))

(define-command other-window (doc arg)
  "Activate the next window."
  (declare (ignore arg))
  (let ((next (next-document doc)))
    (when (and next (not (eq next doc)))
      (doc-activate next))))

;;; One document per window, so switching buffers is switching windows.
(define-command switch-to-buffer (doc arg)
  "Switch to the next buffer (its window is activated)."
  (other-window doc arg))

(define-command save-buffers-kill-emacs (doc arg)
  "Quit the editor, asking about every unsaved buffer."
  (declare (ignore arg))
  ;; The frontend's event loop sees the flag and leaves; it closes the
  ;; windows through CLOSE-DOCUMENT, which asks about each unsaved text.
  (setf (editor-quitting (doc-editor doc)) t))

(define-command kill-emacs (doc arg)
  "Quit without asking: unsaved changes are discarded.  What a macro or an
unattended run wants -- a requester nobody is there to answer would hold
the editor -- and what the C editor's quit always did."
  (declare (ignore arg))
  (setf (editor-quitting (doc-editor doc)) :discard))

;;; ------------------------------------------------------------------
;;; The user's init file
;;; ------------------------------------------------------------------

;;; Asked when the file loads, not with #+amigaos: the release compiles this
;;; file's FASL with the HOST binary, which reads `#+amigaos' as false, so the
;;; shipped editor would look for the host's ~/.clamacsrc on the Amiga.
(defun default-init-file ()
  "S:.clamacsrc on an Amiga, .clamacsrc in the home directory elsewhere."
  (if (member :amigaos *features*)
      "S:.clamacsrc"
      (namestring (merge-pathnames ".clamacsrc" (user-homedir-pathname)))))

(defparameter *init-file* (default-init-file)
  "Loaded by LOAD-INIT-FILE before the first window is made: DEFINE-COMMAND
and BIND-KEY forms in the CLAMACS package, mostly.  It runs after an image
restores, so EXT:*IMAGE-RESTORED-P* lets it skip loads the image holds.")

(defvar *theme-persist* t
  "Whether LOAD-THEME and SHOW-MINIMAP (theme.lisp) write the choice into
the init file.  Bound to NIL while the init file loads: its own
`(load-theme ...)' or `(show-minimap ...)' form is the record, not
something to write back into the file being read.")

(defun load-init-file (&optional (path *init-file*))
  "LOAD PATH, the user's init file, when there is one, in the CLAMACS
package: T when it loaded, NIL when there is none.  A form that signals
is reported by LOAD itself, with the file and the line, and the forms
after it still load -- deliberately outside any handler, since a
HANDLER-CASE around LOAD would end the load at the first mistake instead."
  (and (probe-file path)
       (let ((*package* (find-package :clamacs))
             (*theme-persist* nil))
         (load path)
         t)))

(defun quit-requested (editor)
  "A quit command set the flag: close every window, asking about each
unsaved text unless the quit was KILL-EMACS.  A Cancel keeps the editor
running.  True when every window closed."
  (let ((ask (not (eq (editor-quitting editor) :discard))))
    (setf (editor-quitting editor) nil)
    ;; The projects file kept in step, once there is a project to record
    ;; (perspective.lisp), and with it the windows' places (snapshot.lisp):
    ;; the session comes back as it was left, where it was left -- while
    ;; the documents are still open.
    (when (perspective-autosave editor)
      (snapshot-autosave editor))
    (dolist (doc (live-documents editor) t)
      (unless (close-document doc ask)
        (return nil)))))
