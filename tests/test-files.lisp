;;;; test-files.lisp -- files, buffers and windows, on the fake frontend and
;;;; real files under TMPDIR.

(in-package :clamacs)

;;; TEMP-FILE is in framework.lisp: test-wire and test-introspect use it too.

(defun answer-prompt (doc text)
  (type-text doc text)
  (type-keys doc "RET"))

;;; --- names ----------------------------------------------------------------

(deftest path-basename-cuts-at-slash-and-colon
  (is-equal (path-basename "Work:src/main.lisp") "main.lisp")
  (is-equal (path-basename "Work:main.lisp") "main.lisp")
  (is-equal (path-basename "/tmp/a/b.lisp") "b.lisp")
  (is-equal (path-basename "plain.lisp") "plain.lisp")
  (is-equal (path-basename "dir/") ""))

(deftest path-directory-cuts-at-slash-and-colon
  ;; What both frontends seed the requester with, and the MUI one splits
  ;; into drawer and file: the path up to and including the last separator.
  (is-equal (path-directory "Work:a/b.lisp") "Work:a/")
  (is-equal (path-directory "Work:src/main.lisp") "Work:src/")
  (is-equal (path-directory "/tmp/a/b.lisp") "/tmp/a/")
  (is-equal (path-directory "T:x") "T:")
  (is-equal (path-directory "Work:") "Work:")
  (is-equal (path-directory "a/") "a/")
  (is-equal (path-directory "x.lisp") "")
  (is-equal (path-directory "") ""))

(deftest directory-only-p-is-empty-or-ends-in-slash-or-colon
  (dolist (text '("" "dir/" "/" "T:" "Work:src/" "/tmp/a/"))
    (is (directory-only-p text)))
  (dolist (text '("x" "dir/file" "T:x" "Work:src/main.lisp" "a.b"))
    (is (not (directory-only-p text)))))

(deftest lisp-path-p-goes-by-the-extension
  (dolist (path '("a.lisp" "Work:b.lsp" "c.cl" "sys.asd" "x.y.lisp"))
    (is (lisp-path-p path)))
  (dolist (path '("a.txt" "lisp" "a.lispx" "a.LISP" "README" "a.lisp/b"))
    (is (not (lisp-path-p path)))))

(deftest lisp-path-p-knows-the-init-files
  (dolist (path '("S:.clamacsrc" ".clamacsrc" "/home/me/.amilisprc" "S:.ClamacsRC"
                  "S:.clamigarc"))
    (is (lisp-path-p path)))
  (dolist (path '("S:clamacsrc" "S:.clamacsrc.bak" "S:.clamacsrc/x" "S:.bashrc"))
    (is (not (lisp-path-p path)))))

;;; --- reading and writing ------------------------------------------------------

(deftest file-text-is-utf-8-on-the-host-and-latin-1-on-an-amiga
  (is-equal *text-external-format*
            (if (member :amigaos *features*) :latin-1 :utf-8)))

(deftest file-text-round-trips-byte-for-character-as-latin-1
  ;; The Amiga's format: ISO-8859-1 whatever the host's default encoding
  ;; is, one byte per character, CR kept.
  (let* ((*text-external-format* :latin-1)
         (text (coerce (list #\a (code-char 228) (code-char 255) #\Return
                             #\Newline #\z)
                       'string))
         (path (temp-file "latin1.txt" text)))
    (multiple-value-bind (got format) (read-file-text path)
      (is-equal got text)
      (is-equal format :latin-1))
    (with-open-file (in path :element-type '(unsigned-byte 8))
      (is-equal (file-length in) 6))
    (delete-file path)))

(deftest file-text-round-trips-utf-8-and-reads-a-latin-1-file-as-one
  ;; The host's format: a German umlaut is two bytes in the file and one
  ;; character in the text (the complaint of 2026-11-06: read as Latin-1
  ;; it was two), a euro sign three bytes and one character above 255 --
  ;; which the text holds, so the string must be a general CHARACTER one.
  (let* ((*text-external-format* :utf-8)
         (umlauts (coerce (list #\G #\r (code-char 252) (code-char 223) #\e) 'string))
         (text (concatenate 'string umlauts " " (string (code-char 8364))
                            (string #\Newline)))
         (path (temp-file "utf8.txt" text)))
    (multiple-value-bind (got format) (read-file-text path)
      (is-equal got text)
      (is-equal format :utf-8)
      (is-equal (char-code (char got 6)) 8364))
    (with-open-file (in path :element-type '(unsigned-byte 8))
      (is-equal (file-length in) 12))
    (delete-file path)
    ;; The same umlauts as Latin-1 bytes -- a file from an Amiga -- are
    ;; not valid UTF-8: read as Latin-1, whole, and said so
    (let ((latin (temp-path "latin1-on-host.txt")))
      (is (write-file-text latin umlauts :latin-1))
      (with-open-file (in latin :element-type '(unsigned-byte 8))
        (is-equal (file-length in) 5))
      (multiple-value-bind (got format) (read-file-text latin)
        (is-equal got umlauts)
        (is-equal format :latin-1))
      (delete-file latin))))

(deftest a-literal-replacement-character-is-not-a-latin-1-file
  ;; Valid UTF-8 that holds U+FFFD itself stays UTF-8; the same character
  ;; next to a stray Latin-1 byte is still a Latin-1 file.
  (let* ((*text-external-format* :utf-8)
         (fffd (string (code-char #xFFFD)))
         (text (concatenate 'string "a" fffd "b" (string (code-char 252)) "c"))
         (path (temp-file "fffd.txt" text)))
    (multiple-value-bind (got format) (read-file-text path)
      (is-equal got text)
      (is-equal format :utf-8))
    (delete-file path)
    (let ((mixed (temp-path "fffd-mixed.txt")))
      (is (write-file-text mixed (concatenate 'string "a" fffd) :utf-8))
      (with-open-file (out mixed :direction :output :if-exists :append
                                 :element-type '(unsigned-byte 8))
        (write-byte 252 out))
      (multiple-value-bind (got format) (read-file-text mixed)
        (declare (ignore got))
        (is-equal format :latin-1))
      (delete-file mixed))))

(deftest a-file-is-saved-in-the-format-it-was-read-with
  ;; A Latin-1 file opened on the host stays Latin-1 when saved there; a
  ;; new buffer and a UTF-8 file are written in the system's format.
  (let* ((*text-external-format* :utf-8)
         (umlauts (coerce (list #\G #\r (code-char 252) (code-char 223) #\e) 'string))
         (latin (temp-path "coding-latin.txt"))
         (utf (temp-file "coding-utf.txt" umlauts))
         (fresh (temp-file "coding-new.txt")))
    (is (write-file-text latin umlauts :latin-1))
    (let ((doc (make-fake "|")))
      (type-keys doc "C-x C-f")
      (answer-prompt doc latin)
      (is-equal (doc-coding doc) :latin-1)
      (is-equal (fake-text doc) umlauts)
      (type-keys doc "C-e ! C-x C-s")
      (is (not (doc-modified-p doc)))
      (with-open-file (in latin :element-type '(unsigned-byte 8))
        (is-equal (file-length in) 6))
      (is-equal (read-file-text latin) (concatenate 'string umlauts "!"))
      ;; Save As keeps the format too: it is the text's, not the path's
      (is (save-file doc fresh))
      (is-equal (doc-path doc) fresh)
      (with-open-file (in fresh :element-type '(unsigned-byte 8))
        (is-equal (file-length in) 6)))
    (let ((doc (make-fake "|")))
      (type-keys doc "C-x C-f")
      (answer-prompt doc utf)
      (is-equal (doc-coding doc) :utf-8)
      (type-keys doc "C-e ! C-x C-s")
      (with-open-file (in utf :element-type '(unsigned-byte 8))
        (is-equal (file-length in) 8)))
    (let ((doc (make-fake "|")))
      (is-equal (doc-coding doc) nil)
      (type-keys doc "C-x C-f")
      (answer-prompt doc (temp-file "coding-none.txt"))
      (is-equal (doc-coding doc) nil)
      (type-text doc umlauts)
      (type-keys doc "C-x C-s")
      (with-open-file (in (doc-path doc) :element-type '(unsigned-byte 8))
        (is-equal (file-length in) 7))
      (delete-file (doc-path doc)))
    (delete-file latin)
    (delete-file utf)
    (delete-file fresh)))

(deftest unreadable-and-unwritable-files-are-nil-not-errors
  (is-equal (read-file-text (temp-file "missing.txt")) nil)
  (is-equal (write-file-text (temp-path "no-such-dir/x.txt") "x") nil))

;;; --- version cookies ------------------------------------------------------

(defun temp-binary (name bytes)
  "A file of BYTES (a list) under TMPDIR."
  (let ((path (temp-file name)))
    (with-open-file (out path :direction :output :element-type '(unsigned-byte 8))
      (write-sequence (coerce bytes '(vector (unsigned-byte 8))) out))
    path))

(defun ascii-bytes (text)
  (map 'list #'char-code text))

(defconstant +te-cookie+ "TextEditor.mcc 15.56 (08.06.2021) Copyright (C) 2005-2021 TextEditor.mcc Open Source Team [OS3/m68k]")

(deftest file-version-string-reads-the-cookie-across-a-chunk-boundary
  ;; 4089 bytes of filler, a decoy "$VE", then "$VER:" at 4092-4096: the
  ;; marker itself straddles the 4096-byte read edge ("$VER" before it, ":"
  ;; after), and the text ends at a NUL with more cookie-like bytes after it.
  (let ((path (temp-binary "cookie.bin"
                           (append (make-list 4089 :initial-element 7)
                                   (ascii-bytes "$VE$VER:  ")
                                   (ascii-bytes +te-cookie+)
                                   (list 0)
                                   (ascii-bytes "$VER: other 1.2")
                                   (list 10)))))
    (is-equal (file-version-string path) +te-cookie+)
    (delete-file path)))

(deftest file-version-string-ends-at-a-newline-or-the-file
  (let ((lf (temp-binary "cookie-lf.bin"
                         (append (ascii-bytes "junk $VER: amilisp 0.12.0 (27.10.2026)")
                                 (list 10) (ascii-bytes "tail"))))
        (eof (temp-binary "cookie-eof.bin" (ascii-bytes "$VER: amilisp 0.12.0")))
        (none (temp-binary "cookie-none.bin" (ascii-bytes "$VER $ VER: nothing")))
        (empty (temp-binary "cookie-empty.bin" (append (ascii-bytes "$VER:") (list 0)))))
    (is-equal (file-version-string lf) "amilisp 0.12.0 (27.10.2026)")
    (is-equal (file-version-string eof) "amilisp 0.12.0")
    (is-equal (file-version-string none) nil)
    (is-equal (file-version-string empty) nil)
    (is-equal (file-version-string (temp-file "cookie-missing.bin")) nil)
    (dolist (path (list lf eof none empty)) (delete-file path))))

(deftest file-version-string-caps-a-runaway-cookie
  (let ((path (temp-binary "cookie-long.bin"
                           (append (ascii-bytes "$VER: ")
                                   (make-list 500 :initial-element (char-code #\x))))))
    (is-equal (length (file-version-string path)) 200)
    (delete-file path)))

(deftest parse-version-string-takes-the-first-dotted-number
  (is-equal (multiple-value-list (parse-version-string +te-cookie+)) '(15 56))
  (is-equal (multiple-value-list (parse-version-string "amilisp 0.12.0 (27.10.2026)")) '(0 12))
  (is-equal (multiple-value-list (parse-version-string "15.29")) '(15 29))
  ;; "v2." has no revision; the date after it does.
  (is-equal (multiple-value-list (parse-version-string "thing v2. (1.4.2000)")) '(1 4))
  (is-equal (parse-version-string "no digits here") nil)
  (is-equal (parse-version-string "15") nil)
  (is-equal (parse-version-string "") nil))

(deftest texteditor-check-message-is-nil-for-a-class-that-will-do
  (is-equal (texteditor-check-message 15 29 t nil) nil)
  (is-equal (texteditor-check-message 15 56 t +te-cookie+) nil)
  (is-equal (texteditor-check-message 16 0 nil nil) nil))

(deftest texteditor-check-message-names-the-installed-and-the-needed-version
  ;; A class that opened but is too old.
  (let ((message (texteditor-check-message 15 28 t nil)))
    (is (search "too old" message))
    (is (search "TextEditor.mcc 15.28 is installed" message))
    (is (search "at least TextEditor.mcc 15.29" message)))
  ;; No object, and the cookie on disk says why: too old to open.
  (let ((message (texteditor-check-message nil nil t "TextEditor.mcc 15.10 (1.1.2000)")))
    (is (search "too old" message))
    (is (search "15.10 is installed, and it did not open" message))
    (is (search "at least TextEditor.mcc 15.29" message))))

(deftest texteditor-check-message-tells-a-missing-file-from-one-that-will-not-open
  (let ((message (texteditor-check-message nil nil nil nil)))
    (is (search "not installed" message))
    (is (search "MUI:Libs/mui/TextEditor.mcc" message))
    (is (search "at least TextEditor.mcc 15.29" message)))
  ;; Installed, new enough by its cookie, and still no object.
  (let ((message (texteditor-check-message nil nil t +te-cookie+)))
    (is (search "did not open" message))
    (is (search +te-cookie+ message))
    (is (search "Avail flush" message))
    (is (not (search "too old" message))))
  ;; Installed without a cookie to read.
  (let ((message (texteditor-check-message nil nil t nil)))
    (is (search "did not open" message))
    (is (search "MUI:Libs/mui/TextEditor.mcc is installed." message))))

;;; --- find-file ------------------------------------------------------------------

(deftest find-file-loads-into-this-window
  (let ((path (temp-file "one.lisp" (lines "(defun one ()" "  1)")))
        (doc (make-fake "|")))
    (type-keys doc "C-x C-f")
    (is-equal (fake-prompt doc) "Find file (TAB: browse): ")
    (answer-prompt doc path)
    (is-equal (fake-state doc) (lines "|(defun one ()" "  1)"))
    (is-equal (doc-path doc) path)
    (is-equal (doc-name doc) "clamacs-test-one.lisp")
    (is-equal (fake-title doc) "clamacs-test-one.lisp")
    ;; The title bar of a file window shows the full path, a buffer
    ;; without a file its title (both frontends' DOC-SET-TITLE).
    (is-equal (doc-window-title doc (fake-title doc)) path)
    (is-equal (doc-window-title (make-fake "|") "(unnamed)") "(unnamed)")
    (is (not (doc-modified-p doc)))
    ;; Coloured on the way in.
    (is-equal (fake-line-colours doc 0) '((1 6 :defining)))
    (is-equal (length (live-documents (doc-editor doc))) 1)
    ;; The path is in the file history.
    (type-keys doc "C-x C-f M-p")
    (is-equal (fake-mini-text doc) path)
    (type-keys doc "C-g")
    (delete-file path)))

(deftest find-file-of-a-new-name-is-a-new-buffer
  (let ((path (temp-file "new.txt"))
        (doc (make-fake "|")))
    (type-keys doc "C-x C-f")
    (answer-prompt doc path)
    (is-equal (fake-last-message doc) "(New file)")
    (is-equal (doc-path doc) path)
    (is-equal (fake-state doc) "|")
    ;; The mode follows the name: no Lisp keys in a .txt.
    (is (not (doc-lisp-mode doc)))
    (is-equal (type-keys doc "TAB") '("TAB"))
    (is (not (probe-file path)))))

(deftest find-file-asks-before-dropping-unsaved-text
  (let ((path (temp-file "two.lisp" "two"))
        (doc (make-fake "|")))
    (type-keys doc "x")
    (is (doc-modified-p doc))
    ;; Unnamed: Discard or Cancel only.  Cancel keeps the text.
    (setf (fake-answers doc) '(:cancel))
    (type-keys doc "C-x C-f")
    (answer-prompt doc path)
    (is-equal (first (fake-asked doc))
              '("(unnamed) has unsaved changes." (:discard :cancel)))
    (is-equal (fake-state doc) "x|")
    (setf (fake-answers doc) '(:discard))
    (type-keys doc "C-x C-f")
    (answer-prompt doc path)
    (is-equal (fake-state doc) "|two")
    ;; Named and modified: Save writes it first.
    (let ((other (temp-file "three.lisp" "three")))
      (type-keys doc "y")
      (setf (fake-answers doc) '(:save))
      (type-keys doc "C-x C-f")
      (answer-prompt doc other)
      (is-equal (read-file-text path) "ytwo")
      (is-equal (fake-state doc) "|three")
      (delete-file other))
    (delete-file path)))

(deftest find-file-goes-to-the-window-that-has-the-file
  (let* ((path (temp-file "shared.lisp" "shared"))
         (doc (make-fake "|"))
         (editor (doc-editor doc)))
    (type-keys doc "C-x C-f")
    (answer-prompt doc path)
    (let ((second (make-fake "|" :editor editor)))
      (type-keys second "C-x C-f")
      (answer-prompt second path)
      (is-equal (fake-activations doc) 1)
      (is-equal (fake-state second) "|")
      ;; C-x 2 always opens another window, even for an open file.
      (type-keys second "C-x 2")
      (answer-prompt second path)
      (is-equal (length (live-documents editor)) 3)
      (let ((third (first (last (live-documents editor)))))
        (is-equal (fake-text third) "shared")
        (is-equal (doc-path third) path)
        (is (doc-lisp-mode third))))
    (delete-file path)))

(deftest find-file-with-an-empty-answer-opens-the-requester
  (let ((path (temp-file "asked.lisp" "asked"))
        (doc (make-fake "|")))
    (setf (fake-answers doc) (list path))
    (type-keys doc "C-x C-f RET")
    ;; An unnamed buffer has no directory to start in.
    (is-equal (first (fake-asked doc)) '(:file "Open" nil ""))
    (is-equal (fake-text doc) "asked")
    ;; ... a named one does.
    (setf (fake-answers doc) (list path))
    (type-keys doc "C-x C-f RET")
    (is-equal (first (fake-asked doc)) (list :file "Open" nil (path-directory path)))
    ;; Cancelled: nothing happens.
    (setf (fake-answers doc) (list nil))
    (type-keys doc "C-x C-f RET")
    (is-equal (fake-text doc) "asked")
    (is (not (minibuffer-open-p doc)))
    (delete-file path)))

;;; --- TAB at the file prompt ------------------------------------------------------

(defun completion-fixture ()
  "A directory with two files and a subdirectory in it; its path, with the
separator."
  (let ((dir (temp-path "cdir/")))
    (ensure-directories-exist (concatenate 'string dir "sub/"))
    (write-file-text (concatenate 'string dir "alpha.lisp") "a")
    (write-file-text (concatenate 'string dir "alps.txt") "b")
    dir))

(deftest tab-completes-a-file-name-against-its-directory
  (let ((dir (completion-fixture)))
    (multiple-value-bind (matches common shown) (complete-path (concatenate 'string dir "al"))
      (is-equal matches (list (concatenate 'string dir "alpha.lisp")
                              (concatenate 'string dir "alps.txt")))
      (is-equal common (concatenate 'string dir "alp"))
      ;; The names to list: the base names, the directory being on the line.
      (is-equal shown '("alpha.lisp" "alps.txt")))
    ;; Case does not matter for the typed part; the completion is the
    ;; file's own spelling.
    (multiple-value-bind (matches common) (complete-path (concatenate 'string dir "ALPH"))
      (is-equal matches (list (concatenate 'string dir "alpha.lisp")))
      (is-equal common (concatenate 'string dir "alpha.lisp")))
    ;; A directory completes with its separator, so the next TAB descends.
    (multiple-value-bind (matches common shown) (complete-path (concatenate 'string dir "s"))
      (is-equal matches (list (concatenate 'string dir "sub/")))
      (is-equal common (concatenate 'string dir "sub/"))
      (is-equal shown '("sub/")))
    ;; Nothing there, or no such directory: nothing, not an error.
    (is-equal (complete-path (concatenate 'string dir "zzz")) '())
    (is-equal (complete-path (temp-path "no-such-dir/x")) '())
    ;; Through the keys: the common prefix goes into the line, and the
    ;; candidates are listed by base name.
    (let ((doc (make-fake "|")))
      (type-keys doc "C-x C-f")
      (type-text doc (concatenate 'string dir "al"))
      (type-keys doc "TAB")
      (is-equal (fake-mini-text doc) (concatenate 'string dir "alp"))
      (is-equal (fake-mini-label doc) "[2 completions: alpha.lisp alps.txt]")
      (type-text doc "h")
      (type-keys doc "TAB")
      (is-equal (fake-mini-text doc) (concatenate 'string dir "alpha.lisp"))
      (is-equal (fake-mini-label doc) "[Sole completion]")
      (type-keys doc "RET")
      (is-equal (fake-text doc) "a")
      (is-equal (doc-path doc) (concatenate 'string dir "alpha.lisp")))))

;;; --- a folder opened as a whole ---------------------------------------------------

(deftest a-folders-text-files-are-the-ones-directly-in-it-by-name
  ;; No subfolder and nothing below it, no dot file, nothing with a NUL in
  ;; it; sorted, and the same with or without the separator typed.
  (let* ((dir (folder-fixture "folder-files"))
         (a (concatenate 'string dir "a.lisp"))
         (b (concatenate 'string dir "b.txt")))
    (is (text-file-p a))
    (is (text-file-p (temp-file "folder-empty.txt" "")))
    (is (not (text-file-p (concatenate 'string dir "image.bin"))))
    (is (not (text-file-p (temp-file "folder-none.txt"))))
    (multiple-value-bind (files more) (folder-text-files dir)
      (is-equal files (list a b))
      (is-equal more 0))
    (is-equal (folder-text-files (string-right-trim "/" dir)) (list a b))
    ;; The limit cuts the list and counts the rest
    (let ((*folder-file-limit* 1))
      (multiple-value-bind (files more) (folder-text-files dir)
        (is-equal files (list a))
        (is-equal more 1)))
    ;; No such folder: nothing, not an error
    (multiple-value-bind (files more) (folder-text-files (temp-path "no-such-folder/"))
      (is-equal files '())
      (is-equal more 0))))

(deftest tab-keeps-what-was-typed-when-matches-differ-in-case
  ;; The name is matched without regard to case but COMPLETE's common
  ;; prefix is not: `alpha.lisp' and `Alps.txt' share nothing past the
  ;; directory, and TAB must not cut the `al' the user typed back to it.
  (let ((dir (temp-path "case-dir/")))
    (ensure-directories-exist dir)
    (write-file-text (concatenate 'string dir "alpha.lisp") "a")
    (write-file-text (concatenate 'string dir "Alps.txt") "b")
    (let ((typed (concatenate 'string dir "al")))
      (multiple-value-bind (matches common) (complete-path typed)
        (is-equal (length matches) 2)
        (is (member (concatenate 'string dir "alpha.lisp") matches :test #'string=))
        (is (member (concatenate 'string dir "Alps.txt") matches :test #'string=))
        (is-equal common typed))
      ;; Through the keys: the line stays, both names are listed (in the
      ;; directory's order, which is the file system's).
      (let ((doc (make-fake "|")))
        (type-keys doc "C-x C-f")
        (type-text doc typed)
        (type-keys doc "TAB")
        (is-equal (fake-mini-text doc) typed)
        (let ((label (fake-mini-label doc)))
          (is (or (string= label "[2 completions: alpha.lisp Alps.txt]")
                  (string= label "[2 completions: Alps.txt alpha.lisp]"))))
        (type-keys doc "C-g")))))

(deftest tab-after-a-device-name-opens-the-requester-there
  ;; A `:' ends a directory as a `/' does.
  (let ((doc (make-fake "|")))
    (setf (fake-answers doc) (list nil))
    (type-keys doc "C-x C-f")
    (type-text doc "Work:")
    (type-keys doc "TAB")
    (is-equal (first (fake-asked doc)) '(:file "Open" nil "Work:"))
    ;; Cancelled: the prompt is still there, with the line as typed.
    (is (minibuffer-open-p doc))
    (is-equal (fake-mini-text doc) "Work:")
    (type-keys doc "C-g")))

(deftest tab-on-a-line-that-names-no-file-opens-the-requester
  (let ((dir (completion-fixture))
        (doc (make-fake "|")))
    ;; Empty line: the requester, and the prompt is over once a file was
    ;; chosen.
    (setf (fake-answers doc) (list (concatenate 'string dir "alps.txt")))
    (type-keys doc "C-x C-f TAB")
    (is-equal (first (fake-asked doc)) '(:file "Open" nil ""))
    (is (not (minibuffer-open-p doc)))
    (is-equal (fake-text doc) "b")
    ;; A bare directory: the requester opens there.
    (setf (fake-answers doc) (list nil))
    (type-keys doc "C-x C-f")
    (type-text doc dir)
    (type-keys doc "TAB")
    (is-equal (first (fake-asked doc)) (list :file "Open" nil dir))
    ;; Cancelled: the prompt is still there, with the line as typed.
    (is (minibuffer-open-p doc))
    (is-equal (fake-mini-text doc) dir)
    (type-keys doc "C-g")
    ;; The requester's choice is in the file history like a typed one.
    (type-keys doc "C-x C-f M-p")
    (is-equal (fake-mini-text doc) (concatenate 'string dir "alps.txt"))
    (type-keys doc "C-g")))

(deftest the-requester-commands-are-the-menus-entrances
  (let ((path (temp-file "picked.lisp" "picked"))
        (doc (make-fake "|")))
    ;; Open... from the menu: the requester, no prompt.
    (setf (fake-answers doc) (list path))
    (is (menu-pick (doc-editor doc) (menu-find 'find-file)))
    (is-equal (first (fake-asked doc)) '(:file "Open" nil ""))
    (is (not (minibuffer-open-p doc)))
    (is-equal (fake-text doc) "picked")
    ;; Open in New Window... from the menu.
    (setf (fake-answers doc) (list path))
    (is (menu-pick (doc-editor doc) (menu-find 'find-file-other-window)))
    (is-equal (first (fake-asked doc))
              (list :file "Open in New Window" nil (path-directory path)))
    (is-equal (length (live-documents (doc-editor doc))) 2)
    ;; Save As... offers the buffer's own name in save mode.
    (let ((other (temp-file "picked-as.lisp")))
      (setf (fake-answers doc) (list other))
      (is (menu-pick (doc-editor doc) (menu-find 'write-file)))
      (is-equal (first (fake-asked doc)) (list :file "Save As" t path))
      (is-equal (read-file-text other) "picked")
      (is-equal (doc-path doc) other)
      (delete-file other))
    ;; Cancelled: nothing, and no prompt either.
    (setf (fake-answers doc) (list nil))
    (is (menu-pick (doc-editor doc) (menu-find 'write-file)))
    (is (not (minibuffer-open-p doc)))
    (delete-file path)))

(deftest the-menus-save-never-prompts
  ;; Save on a named buffer writes it; on an unnamed one it asks in the
  ;; requester, where the mouse already is.
  (let ((path (temp-file "menu-save.lisp"))
        (doc (make-fake "one|")))
    (setf (fake-answers doc) (list path))
    (run-command doc 'save-buffer-requester)
    (is-equal (first (fake-asked doc)) '(:file "Save As" t ""))
    (is-equal (read-file-text path) "one")
    (type-keys doc "SPC t w o")
    (run-command doc 'save-buffer-requester)
    (is-equal (length (fake-asked doc)) 1)
    (is-equal (read-file-text path) "one two")
    (is (not (doc-modified-p doc)))
    (delete-file path)))

(deftest a-scratch-window-keeps-its-text
  ;; *errors* and friends are not file windows: find-file opens another.
  (let* ((doc (make-fake "diagnostics|"))
         (path (temp-file "four.lisp" "four")))
    (setf (doc-name doc) "*errors*")
    (type-keys doc "C-x C-f")
    (answer-prompt doc path)
    (is-equal (fake-text doc) "diagnostics")
    (is-equal (length (live-documents (doc-editor doc))) 2)
    (delete-file path)))

;;; --- saving -----------------------------------------------------------------------

(deftest save-buffer-writes-and-clears-the-flag
  (let ((path (temp-file "save.lisp" "old"))
        (doc (make-fake "|")))
    (type-keys doc "C-x C-f")
    (answer-prompt doc path)
    (type-keys doc "n e w SPC C-x C-s")
    (is-equal (read-file-text path) "new old")
    (is (not (doc-modified-p doc)))
    (is-equal (fake-last-message doc)
              (concatenate 'string "Wrote " path))
    ;; The cursor is where it was.
    (is-equal (fake-state doc) "new |old")
    (delete-file path)))

;;; --- the file changed by someone else ---------------------------------------------

(defun visiting-fake (path)
  "A fake document visiting PATH through `C-x C-f'."
  (let ((doc (make-fake "|")))
    (type-keys doc "C-x C-f")
    (answer-prompt doc path)
    doc))

(deftest a-file-stamp-tells-a-changed-file
  (let ((path (temp-file "stamp.txt" "one")))
    (let ((stamp (file-stamp path)))
      (is (consp stamp))
      (is-equal (cdr stamp) 3)
      (is-equal (file-stamp path) stamp)
      (is (write-file-text path "longer"))
      (is (not (equal (file-stamp path) stamp))))
    (delete-file path)
    (is-equal (file-stamp path) nil)))

(deftest an-unmodified-buffer-follows-its-changed-file
  (let* ((path (temp-file "follow.txt" "one two"))
         (doc (visiting-fake path)))
    (type-keys doc "C-f C-f C-f C-f")
    ;; Nothing changed: nothing happens.
    (is (not (check-file-on-disk doc)))
    (is-equal (fake-state doc) "one |two")
    ;; Someone else writes the file; the window gets the keyboard back.
    (is (write-file-text path "ONE TWO THREE"))
    (is (doc-file-changed-p doc))
    (is (check-file-on-disk doc))
    (is-equal (fake-state doc) "ONE |TWO THREE")
    (is (not (doc-modified-p doc)))
    (is-equal (fake-last-message doc)
              "clamacs-test-follow.txt changed on disk: read again")
    (is-equal (fake-asked doc) '())
    ;; In step again.
    (is (not (doc-file-changed-p doc)))
    ;; A shorter file: the cursor is clamped.
    (is (write-file-text path "ab"))
    (is (check-file-on-disk doc))
    (is-equal (fake-state doc) "ab|")
    ;; A file that went away is not a change.
    (delete-file path)
    (is (not (check-file-on-disk doc)))
    (is-equal (fake-state doc) "ab|")))

(deftest a-modified-buffer-is-warned-once-and-the-save-asks
  (let* ((path (temp-file "clash.txt" "mine"))
         (doc (visiting-fake path)))
    (type-keys doc "x")
    (is (write-file-text path "somebody else's"))
    ;; The warning: the text stays, and it is said once per change.
    (is (check-file-on-disk doc))
    (is-equal (fake-state doc) "x|mine")
    (is (doc-modified-p doc))
    (is-equal (fake-last-message doc)
              "clamacs-test-clash.txt changed on disk; M-x revert-buffer reads it again")
    (is-equal (fake-beeps doc) 1)
    (doc-message doc "something else")
    (is (check-file-on-disk doc))
    (is-equal (fake-last-message doc) "something else")
    (is-equal (fake-beeps doc) 1)
    (is (write-file-text path "somebody else's, again"))
    (is (check-file-on-disk doc))
    (is-equal (fake-beeps doc) 2)
    ;; Save asks; Cancel writes nothing.
    (setf (fake-answers doc) '(:cancel))
    (type-keys doc "C-x C-s")
    (is-equal (first (fake-asked doc))
              '("clamacs-test-clash.txt changed on disk since it was read."
                (:overwrite :revert :cancel)))
    (is-equal (read-file-text path) "somebody else's, again")
    (is (doc-modified-p doc))
    (is-equal (fake-last-message doc)
              "Not saved: clamacs-test-clash.txt changed on disk")
    ;; Overwrite writes, and the two agree again: the next save asks nothing
    ;; (the fake signals on a requester nobody scripted).
    (setf (fake-answers doc) '(:overwrite))
    (type-keys doc "C-x C-s")
    (is-equal (read-file-text path) "xmine")
    (is (not (doc-modified-p doc)))
    (is (not (doc-file-changed-p doc)))
    (type-keys doc "y C-x C-s")
    (is-equal (read-file-text path) "xymine")
    (is-equal (length (fake-asked doc)) 2)
    ;; Revert, from the save's requester: the file's text, nothing written.
    (type-keys doc "z")
    (is (write-file-text path "theirs now"))
    (setf (fake-answers doc) '(:revert))
    (type-keys doc "C-x C-s")
    (is-equal (read-file-text path) "theirs now")
    (is-equal (fake-state doc) "the|irs now")
    (is (not (doc-modified-p doc)))
    (delete-file path)))

(deftest a-new-files-buffer-asks-when-someone-made-the-file
  (let* ((path (temp-file "made-meanwhile.txt"))
         (doc (visiting-fake path)))
    (is-equal (doc-file-stamp doc) nil)
    (type-keys doc "x")
    (is (write-file-text path "first"))
    (setf (fake-answers doc) '(:cancel))
    (type-keys doc "C-x C-s")
    (is-equal (read-file-text path) "first")
    ;; Save As to ANOTHER file asks nothing about this one.
    (let ((other (temp-file "made-other.txt")))
      (type-keys doc "C-x C-w")
      (doc-set-minibuffer-text doc other)
      (type-keys doc "RET")
      (is-equal (read-file-text other) "x")
      (is-equal (doc-path doc) other)
      (is (not (doc-file-changed-p doc)))
      (delete-file other))
    (delete-file path)))

(deftest revert-buffer-reads-the-file-again
  (let* ((path (temp-file "revert.txt" "on disk"))
         (doc (visiting-fake path)))
    ;; Unmodified: no question.
    (is (write-file-text path "on disk, newer"))
    (run-command doc 'revert-buffer)
    (is-equal (fake-state doc) "|on disk, newer")
    (is-equal (fake-last-message doc) "Reverted clamacs-test-revert.txt")
    ;; Modified: Cancel keeps the text, Discard drops it.
    (type-keys doc "x C-SPC")
    (setf (fake-answers doc) '(:cancel))
    (run-command doc 'revert-buffer)
    (is-equal (first (fake-asked doc))
              '("Discard the changes to clamacs-test-revert.txt and read its file again?"
                (:discard :cancel)))
    (is-equal (fake-state doc) "x|on disk, newer")
    (setf (fake-answers doc) '(:discard))
    (run-command doc 'revert-buffer)
    (is-equal (fake-state doc) "o|n disk, newer")
    (is (not (doc-modified-p doc)))
    (is-equal (doc-mark doc) nil)
    ;; A file that cannot be read leaves the buffer alone.
    (delete-file path)
    (run-command doc 'revert-buffer)
    (is-equal (fake-state doc) "o|n disk, newer")
    (is-equal (fake-last-message doc) (concatenate 'string "Cannot read " path))
    ;; No file, nothing to read.
    (let ((plain (make-fake "text|")))
      (run-command plain 'revert-buffer)
      (is-equal (fake-last-message plain) "(unnamed) has no file")
      (is-equal (fake-state plain) "text|"))))

(deftest saving-an-unnamed-buffer-asks-for-a-name
  (let ((path (temp-file "named.lisp"))
        (doc (make-fake "(text)|")))
    (type-keys doc "C-SPC C-x C-s")
    (is-equal (fake-prompt doc) "Write file (TAB: browse): ")
    (answer-prompt doc path)
    (is-equal (read-file-text path) "(text)")
    (is-equal (doc-path doc) path)
    (is-equal (fake-title doc) "clamacs-test-named.lisp")
    ;; Naming the buffer is not loading it: cursor and mark stay.
    (is-equal (fake-state doc) "(text)|")
    (is-equal (doc-mark doc) 6)
    ;; C-x C-w offers the current name.
    (type-keys doc "C-x C-w")
    (is-equal (fake-mini-text doc) path)
    (type-keys doc "C-g")
    (delete-file path)))

(deftest save-as-into-lisp-mode-colours-the-buffer
  ;; Renaming a plain-text buffer to a `.lisp' name through C-x C-w flips it
  ;; into Lisp mode -- it must get the same syntax colouring FIND-FILE gives
  ;; a `.lisp' file loaded from disk.
  (let ((doc (make-fake (lines "(defun g ()" "  2)") :lisp-mode nil))
        (path (temp-file "became.lisp")))
    (is (not (doc-lisp-mode doc)))
    (is (save-file doc path))
    (is (doc-lisp-mode doc))
    (is-equal (fake-line-colours doc 0) '((1 6 :defining)))
    (delete-file path)))

(deftest save-as-clears-a-stale-paren-highlight
  ;; A shown paren-match highlight is DOC-PAREN-SHOWN state the widget was
  ;; told to paint; Save-As must take it down, not just forget about it.
  (let ((doc (make-fake (lines "(defun f ()" "  1)"))))
    (colour-all doc)
    (doc-set-point doc 11)
    (show-paren doc)
    (is (doc-paren-shown doc))
    (let ((path (temp-file "moved.lisp")))
      (is (save-file doc path))
      (is (not (doc-paren-shown doc)))
      (is (not (find :paren-match (fake-line-colours doc 0) :key #'third)))
      (delete-file path))))

(deftest a-failed-write-says-so-and-stays-modified
  ;; A name that is a directory (the completion fixture's `sub/').
  (let ((doc (make-fake "|"))
        (path (concatenate 'string (completion-fixture) "sub")))
    (type-keys doc "x C-x C-w")
    (answer-prompt doc path)
    (is-equal (fake-asked doc) '())
    (is-equal (fake-last-message doc)
              (concatenate 'string "Cannot write " path))
    (is (doc-modified-p doc))
    (is-equal (doc-path doc) nil)))

;;; --- windows ------------------------------------------------------------------------

(deftest new-buffer-and-other-window
  (let* ((doc (make-fake "|"))
         (editor (doc-editor doc)))
    (is (run-command doc 'clamacs-new-buffer))
    (let ((second (second (live-documents editor))))
      (is-equal (doc-name second) "(unnamed)")
      (is (doc-lisp-mode second))
      (type-keys doc "C-x o")
      (is-equal (fake-activations second) 1)
      ;; ... and round again.
      (type-keys second "C-x b")
      (is-equal (fake-activations doc) 1)))
  ;; Alone, there is nowhere to go.
  (let ((doc (make-fake "|")))
    (type-keys doc "C-x o")
    (is-equal (fake-activations doc) 0)))

(deftest kill-buffer-asks-about-unsaved-text
  (let ((doc (make-fake "|")))
    (type-keys doc "C-x k")
    (is (doc-closing doc))
    (is (not (fake-window-open doc)))
    (is-equal (fake-asked doc) '())
    (is-equal (live-documents (doc-editor doc)) '()))
  (let ((doc (make-fake "|")))
    (type-keys doc "x")
    (setf (fake-answers doc) '(:cancel))
    (type-keys doc "C-x k")
    (is (fake-window-open doc))
    (setf (fake-answers doc) '(:discard))
    (type-keys doc "C-x k")
    (is (not (fake-window-open doc)))))

(deftest kill-buffer-save-needs-a-name-first
  ;; The user is in a requester: the name is asked in one too, never in
  ;; the minibuffer, and a name given closes the window in one go.
  (let ((doc (make-fake "|"))
        (path (temp-file "closing.lisp")))
    (type-keys doc "x")
    ;; Save, then cancel the name: the window stays, the text is kept.
    (setf (fake-answers doc) '(:save nil))
    (type-keys doc "C-x k")
    (is (fake-window-open doc))
    (is (not (minibuffer-open-p doc)))
    (is-equal (first (fake-asked doc)) '(:file "Save As" t ""))
    (is-equal (fake-text doc) "x")
    (is (doc-modified-p doc))
    ;; Save with a name: written and closed.
    (setf (fake-answers doc) (list :save path))
    (type-keys doc "C-x k")
    (is-equal (read-file-text path) "x")
    (is (not (fake-window-open doc)))
    (delete-file path)))

(deftest kill-buffer-save-stays-open-when-the-write-fails
  ;; A name that is a directory: nothing to ask, and the write fails.
  (let ((doc (make-fake "|"))
        (dir (completion-fixture)))
    (type-keys doc "x")
    (setf (fake-answers doc) (list :save (concatenate 'string dir "sub")))
    (type-keys doc "C-x k")
    (is (fake-window-open doc))
    (is (doc-modified-p doc))
    (is-equal (length (fake-asked doc)) 2)
    (is (search "Cannot write" (fake-last-message doc))))
  ;; A name in a directory that is not there: asked whether to make it,
  ;; and a No keeps the window and the text.
  (let ((doc (make-fake "|"))
        (path (temp-path "no-such-dir/x.lisp")))
    (type-keys doc "x")
    (setf (fake-answers doc) (list :save path :no))
    (type-keys doc "C-x k")
    (is (fake-window-open doc))
    (is (doc-modified-p doc))
    (is-equal (first (fake-asked doc))
              (list (format nil "Directory ~A does not exist; create?"
                            (temp-path "no-such-dir/"))
                    '(:yes :no)))
    (is-equal (fake-last-message doc)
              (format nil "Not saved: ~A does not exist" (temp-path "no-such-dir/")))
    (is (not (probe-file path)))))

;;; --- saving into a directory that does not exist yet ------------------------

(defun missing-dir-fixture ()
  "A path two directories deep under the temp path, neither of them
there: (values path dir/ parent/).  What `C-x C-f src/foo.lisp' names in
a project opened on an empty folder.  The runtime has no way to remove a
directory on the host (DELETE-FILE is unlink there), so a run that made
the directories leaves them, and the next run takes the first name that
is free: newproj, newproj-1, ..."
  (let ((parent (loop for n from 0
                      for name = (if (zerop n)
                                     "newproj/"
                                     (format nil "newproj-~D/" n))
                      for dir = (temp-path name)
                      unless (directory-exists-p dir)
                        return dir)))
    (let* ((dir (concatenate 'string parent "src/"))
           (path (concatenate 'string dir "foo.lisp")))
      (is (not (directory-exists-p dir)))
      (values path dir parent))))

(defun delete-missing-dir-fixture (path dir parent)
  "What can be taken away: the file everywhere, the directories where
DELETE-FILE removes an empty one (AmigaDOS)."
  (ignore-errors (delete-file path))
  (ignore-errors (delete-file (string-right-trim "/" dir)))
  (ignore-errors (delete-file (string-right-trim "/" parent))))

(deftest find-file-says-when-the-new-files-directory-is-missing
  (multiple-value-bind (path dir parent) (missing-dir-fixture)
    (let ((doc (make-fake "|")))
      (type-keys doc "C-x C-f")
      (answer-prompt doc path)
      (is-equal (doc-path doc) path)
      (is-equal (fake-last-message doc) "(New file; its directory does not exist yet)")
      ;; Nothing is made by opening.
      (is (not (directory-exists-p parent)))
      ;; The same through a window of its own.
      (let ((other (make-fake "|" :editor (doc-editor doc))))
        (type-keys other "C-x 2")
        (answer-prompt other path)
        (let ((new (first (last (live-documents (doc-editor doc))))))
          (is-equal (doc-path new) path)
          (is-equal (fake-last-message new) "(New file; its directory does not exist yet)"))))
    (delete-missing-dir-fixture path dir parent)))

(deftest save-offers-to-make-the-missing-directory
  (multiple-value-bind (path dir parent) (missing-dir-fixture)
    (let ((doc (make-fake "|")))
      (type-keys doc "C-x C-f")
      (answer-prompt doc path)
      (type-text doc "(defun foo)")
      ;; No: nothing written, the buffer still modified, and the message
      ;; names the directory.
      (setf (fake-answers doc) '(:no))
      (type-keys doc "C-x C-s")
      (is-equal (first (fake-asked doc))
                (list (format nil "Directory ~A does not exist; create?" dir)
                      '(:yes :no)))
      (is (doc-modified-p doc))
      (is (not (probe-file path)))
      (is (not (directory-exists-p parent)))
      (is-equal (fake-last-message doc)
                (format nil "Not saved: ~A does not exist" dir))
      ;; Yes: both levels made, the file written, the flag cleared.
      (setf (fake-answers doc) '(:yes))
      (type-keys doc "C-x C-s")
      (is (directory-exists-p parent))
      (is (directory-exists-p dir))
      (is-equal (read-file-text path) "(defun foo)")
      (is (not (doc-modified-p doc)))
      (is-equal (fake-last-message doc) (concatenate 'string "Wrote " path))
      ;; The next save asks nothing: the directory is there.
      (type-keys doc "x C-x C-s")
      (is-equal (length (fake-asked doc)) 2)
      (is-equal (read-file-text path) "(defun foo)x"))
    (delete-missing-dir-fixture path dir parent)))

(deftest write-file-into-a-missing-directory-asks-too
  ;; C-x C-w and the menu's Save As go through the same save.
  (multiple-value-bind (path dir parent) (missing-dir-fixture)
    (let ((doc (make-fake "(text)|")))
      (setf (fake-answers doc) '(:yes))
      (type-keys doc "C-x C-w")
      (answer-prompt doc path)
      (is-equal (read-file-text path) "(text)")
      (is-equal (doc-path doc) path)
      (is-equal (first (fake-asked doc))
                (list (format nil "Directory ~A does not exist; create?" dir)
                      '(:yes :no))))
    (delete-missing-dir-fixture path dir parent)))

(deftest closed-windows-are-out-of-the-rotation
  (let* ((one (make-fake "|"))
         (editor (doc-editor one))
         (two (make-fake "|" :editor editor))
         (three (make-fake "|" :editor editor)))
    (type-keys two "C-x k")
    (type-keys one "C-x o")
    (is-equal (fake-activations three) 1)
    (is-equal (fake-activations two) 0)))

(deftest quit-raises-the-flag
  (let ((doc (make-fake "|")))
    (is (not (editor-quitting (doc-editor doc))))
    (type-keys doc "C-x C-c")
    (is (editor-quitting (doc-editor doc)))))

(deftest quitting-asks-about-unsaved-text-unless-killed
  (let* ((doc (make-fake "|"))
         (editor (doc-editor doc)))
    (doc-insert doc "unsaved")
    ;; C-x C-c: asked, and Cancel keeps the editor running.
    (type-keys doc "C-x C-c")
    (push :cancel (fake-answers doc))
    (is (not (quit-requested editor)))
    (is-equal (length (fake-asked doc)) 1)
    (is (fake-window-open doc))
    (is (not (editor-quitting editor)))
    ;; kill-emacs: no question, the window goes.
    (run-command doc 'kill-emacs)
    (is (quit-requested editor))
    (is-equal (length (fake-asked doc)) 1)
    (is (not (fake-window-open doc)))))
