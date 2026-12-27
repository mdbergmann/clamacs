;;;; test-screen.lisp -- the screen, its mode and font, and the editor
;;;; font (lisp/screen.lisp), kept the theme's way.

(in-package :clamacs)

(defmacro with-screen-state ((doc editor rc) &body body)
  "BODY with a wired fake on an init file RC of its own (LOAD's cache goes
by a file's path and its mtime) and every setting at its default."
  `(let* ((*editor-screen* nil) (*screen-mode* nil) (*screen-font* nil)
          (*editor-font* nil) (*font-size* nil)
          (*init-file* (temp-file ,rc))
          (,doc (make-fake "|"))
          (,editor (doc-editor ,doc))
          (*editor* ,editor))
     (doc-activate ,doc)
     (delete-quietly *init-file*)
     (setf (fake-editor-screens ,editor) '("Workbench" "MorphEd"))
     (unwind-protect (progn ,@body)
       (delete-quietly *init-file*))))

(defun rc-has (form)
  (search form (or (read-file-text *init-file*) "")))

(deftest screen-setting-forms-read-back
  (is-equal (screen-setting-form-text "editor-screen" nil) "(editor-screen nil)")
  (is-equal (screen-setting-form-text "editor-screen" :own) "(editor-screen :own)")
  (is-equal (screen-setting-form-text "editor-screen" "My \"S\"") "(editor-screen \"My \\\"S\\\"\")")
  (is-equal (screen-setting-form-text "screen-mode" '(#x50021000 1024 768 8))
            "(screen-mode #x50021000 :width 1024 :height 768 :depth 8)")
  (is-equal (screen-setting-form-text "screen-font" '("helvetica.font" 13))
            "(screen-font \"helvetica.font\" :size 13)"))

(deftest screen-settings-are-kept-the-themes-way
  (with-screen-state (doc editor "screen-rc")
    (is (eq (editor-screen :own) :own))
    (is-equal (fake-editor-screen-applied editor) 1)
    (is (rc-has "(editor-screen :own)"))
    (is-equal (editor-screen "Workbench" :save nil) "Workbench")
    (is (rc-has "(editor-screen :own)"))
    ;; Nonsense is said and changes nothing
    (is (null (editor-screen :other)))
    (is (null (editor-screen "")))
    (is-equal *editor-screen* "Workbench")
    (is-equal (fake-editor-screen-applied editor) 2)
    (is-equal (screen-mode #x29000 :width 640 :height 512 :depth 4) '(#x29000 640 512 4))
    (is (null (screen-mode #x29000 :width 10)))
    (is (null (screen-mode "PAL")))
    (is (null (screen-mode #x29000 :depth 0)))
    (is-equal *screen-mode* '(#x29000 640 512 4))
    (is-equal (screen-font "helvetica.font" :size 13) '("helvetica.font" 13))
    (is (null (screen-font "helvetica.font" :size 400)))
    (is-equal *screen-font* '("helvetica.font" 13))
    (is-equal (editor-font "XCourier.font") "XCourier.font")
    (is-equal (fake-editor-font editor) "XCourier.font")
    (is (null (editor-font 12)))
    (is-equal *editor-font* "XCourier.font")
    ;; One form each, whatever the number of changes
    (editor-font nil)
    (is (null (fake-editor-font editor)))
    (is (rc-has "(editor-font nil)"))
    (is (not (rc-has "XCourier")))))

(deftest the-init-files-screen-forms-load-without-writing-back
  (with-screen-state (doc editor "screen-load-rc")
    (let ((text (lines "(editor-screen :own)"
                       "(screen-mode #x29000 :width 800 :height 600 :depth 8)"
                       "(screen-font \"helvetica.font\" :size 11)"
                       "(editor-font \"courier\")")))
      (write-file-text *init-file* text)
      (is-equal (load-init-file *init-file*) t)
      (is (eq *editor-screen* :own))
      (is-equal *screen-mode* '(#x29000 800 600 8))
      (is-equal *screen-font* '("helvetica.font" 11))
      (is-equal *editor-font* "courier")
      (is-equal (read-file-text *init-file*) text))))

(deftest the-screen-submenu-ticks-where-the-windows-are
  (with-screen-state (doc editor "screen-menu-rc")
    (is (menu-entry-drawn-p editor (menu-find-dynamic :screen)))
    (is-equal (port editor "SCREEN")
              (list 0 (format nil "~{~A~^~%~}"
                              '("> Default Screen" "  Own Screen" "  Public Screen..." "-"
                                "  Own Screen's Mode..." "  Own Screen's Font..."
                                "  Mode and Font as Workbench"))))
    ;; Every item is a command
    (dolist (e (screen-menu))
      (when (consp e) (is (command-function (cdr e)))))
    (is-equal (port editor "SCREEN Own Screen") '(0 ""))
    (is (eq *editor-screen* :own))
    (is-equal (fake-last-message doc) "Screen: Clamacs' own")
    (is (eq (nth-value 1 (dynamic-menu editor :screen)) 'clamacs-own-screen))
    (is-equal (port editor "SCREEN nobody") '(0 "no such item"))
    (run-command doc 'clamacs-default-screen 4)
    (is (null *editor-screen*))
    (is-equal (fake-last-message doc) "Screen: the default (this session)")
    (is (rc-has "(editor-screen :own)"))))

(deftest a-public-screen-is-picked-by-name
  (with-screen-state (doc editor "screen-pub-rc")
    (run-command doc 'clamacs-public-screen)
    (is-equal (fake-prompt doc) "Public screen: ")
    (type-text doc "Mo")
    (type-keys doc "TAB")
    (is-equal (fake-mini-text doc) "MorphEd")
    (type-keys doc "RET")
    (is-equal *editor-screen* "MorphEd")
    (is (eq (nth-value 1 (screen-menu)) 'clamacs-public-screen))
    ;; Whatever the case; a screen that is not there changes nothing
    (run-command doc 'clamacs-public-screen)
    (type-text doc "workbench")
    (type-keys doc "RET")
    (is-equal *editor-screen* "Workbench")
    (run-command doc 'clamacs-public-screen)
    (type-text doc "Nowhere")
    (type-keys doc "RET")
    (is-equal *editor-screen* "Workbench")
    (is-equal (fake-last-message doc) "No public screen named Nowhere")))

(deftest a-font-is-spelled-the-class-prefs-way
  ;; What a TextEditor.mcc before 15.55 is given its font as
  (is-equal (font-item-text "XCourier.font" 13) "XCourier/13")
  (is-equal (font-item-text "topaz" 8) "topaz/8")
  (is-equal (font-item-text "Topaz.FONT" 11) "Topaz/11"))

(deftest the-own-screens-mode-and-font-come-from-the-requesters
  (with-screen-state (doc editor "screen-asl-rc")
    ;; Cancelled: nothing
    (run-command doc 'clamacs-screen-mode)
    (is (null *screen-mode*))
    (is-equal (fake-last-message doc) "Quit")
    (setf (fake-editor-mode-answer editor) '(#x29000 640 512 4))
    (run-command doc 'clamacs-screen-mode)
    (is-equal *screen-mode* '(#x29000 640 512 4))
    (is-equal (fake-last-message doc)
              "Own screen: 640 x 512, 4 bits deep, used by View > Screen > Own Screen")
    (setf (fake-editor-font-answer editor) '(nil))
    (run-command doc 'clamacs-screen-font)
    (is (null *screen-font*))
    (editor-screen :own)
    (setf (fake-editor-font-answer editor) '("helvetica.font" 13))
    (run-command doc 'clamacs-screen-font)
    (is-equal *screen-font* '("helvetica.font" 13))
    (is-equal (fake-last-message doc) "Own screen's font: helvetica.font 13")
    ;; Asked again, both requesters start from what is set
    (run-command doc 'clamacs-screen-font)
    (is-equal (rest (fake-editor-asked editor)) '("helvetica.font" 13 nil))
    (run-command doc 'clamacs-screen-mode)
    (is-equal (rest (fake-editor-asked editor)) '((#x29000 640 512 4)))
    (run-command doc 'clamacs-screen-like-workbench)
    (is (null *screen-mode*))
    (is (null *screen-font*))
    (is (rc-has "(screen-mode nil)"))
    (is (rc-has "(screen-font nil)"))))

(deftest the-editor-font-comes-from-the-requester-or-by-name
  (with-screen-state (doc editor "screen-font-rc")
    ;; The menu's pick: the requester sets the font and its size
    (setf (fake-editor-font-answer editor) '("XCourier.font" 15))
    (menu-pick editor (menu-find 'clamacs-editor-font))
    (is-equal *editor-font* "XCourier.font")
    (is-equal *font-size* 15)
    (is-equal (rest (fake-editor-asked editor)) '(nil 14 t))
    (is (rc-has "(editor-font \"XCourier.font\")"))
    (is (rc-has "(font-size 15)"))
    (setf (fake-editor-font-answer editor) '(nil))
    (menu-pick editor (menu-find 'clamacs-editor-font))
    (is-equal *editor-font* "XCourier.font")
    ;; No requester here: the prompt, holding the name; empty = default
    (setf (fake-editor-font-answer editor) '(:none))
    (menu-pick editor (menu-find 'clamacs-editor-font))
    (is-equal (fake-prompt doc) "Editor font: XCourier.font")
    (is-equal (fake-mini-text doc) "XCourier.font")
    (type-keys doc "C-g")
    (editor-font nil)
    (run-command doc 'clamacs-editor-font 4)
    (type-text doc "topaz")
    (type-keys doc "RET")
    (is-equal *editor-font* "topaz")
    (is-equal (fake-last-message doc) "Editor font: topaz (this session)")
    (is (rc-has "(editor-font nil)"))
    (run-command doc 'clamacs-default-editor-font)
    (is (null *editor-font*))
    (is (null *font-size*))))

(deftest screen-commands-say-so-where-there-are-no-screens
  (with-screen-state (doc editor "screen-none-rc")
    (setf (fake-editor-screens editor) nil)
    (dolist (command '(clamacs-own-screen clamacs-default-screen clamacs-public-screen
                       clamacs-screen-mode clamacs-screen-font clamacs-screen-like-workbench))
      (run-command doc command)
      (is (search "Screens are the Amiga" (fake-last-message doc)))
      (is (null (fake-prompt doc))))
    (is-equal (fake-editor-screen-applied editor) 0)
    (is (null (read-file-text *init-file*)))))

(deftest font-file-names-and-window-places
  (is-equal (font-file-name "topaz") "topaz.font")
  (is-equal (font-file-name "Topaz.FONT") "Topaz.FONT")
  (is-equal (font-file-name ".font") ".font.font")
  (is-equal (multiple-value-list (fit-window 10 20 300 200 640 256)) '(10 20 300 200))
  (is-equal (multiple-value-list (fit-window 900 700 300 200 640 256)) '(340 56 300 200))
  (is-equal (multiple-value-list (fit-window 5 11 1200 900 640 256)) '(0 0 640 256))
  (is-equal (multiple-value-list (fit-window -4 -9 100 100 640 256)) '(0 0 100 100)))
