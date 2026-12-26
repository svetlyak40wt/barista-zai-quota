(ql:quickload '(:dexador :yason :alexandria :local-time
                :local-time-duration :humanize-duration)
              :silent t)


(defpackage #:barista-plugins/zai-quota
  (:use #:cl)
  (:import-from #:barista/plugin
                #:defplugin
                #:get-image
                #:get-status-item)
  (:import-from #:barista/vars
                #:*plugin*)
  (:import-from #:barista/menu
                #:build-menu
                #:add-item
                #:add-separator)
  (:import-from #:barista/classes
                #:join-attributed-string
                #:get-menu-thunk)
  (:import-from #:barista/bar-icon
                #:render-bars-icon))
(in-package #:barista-plugins/zai-quota)


;;; ---- Z.AI quota API -------------------------------------------------------

(defun get-token ()
  (alexandria:when-let ((filename (probe-file "~/.config/zai")))
    (string-trim '(#\Space #\Newline)
                 (uiop:read-file-string filename))))


(defun get-limits ()
  "Fetch quota limits from Z.AI API.
  Returns a plist: (:5hour (:percentage N :reset-at ts) :week (:percentage N :reset-at ts)),
  or NIL on failure."
  (handler-case
      (let ((token (get-token)))
        (when token
          (let* ((headers (list (cons "Authorization"
                                      (format nil "Bearer ~A" token))))
                 (data (dex:get "https://api.z.ai/api/monitor/usage/quota/limit"
                                :headers headers))
                 (parsed (yason:parse data
                                      :json-arrays-as-vectors t
                                      :json-booleans-as-symbols t
                                      :json-nulls-as-keyword t))
                 (code (gethash "code" parsed))
                 (data (gethash "data" parsed))
                 (result nil))
            (when (= code 200)
              (let ((limits (gethash "limits" data)))
                (loop for limit across limits
                      for type = (gethash "type" limit)
                      for unit = (gethash "unit" limit)
                      for percentage = (gethash "percentage" limit)
                      for reset-time = (alexandria:when-let ((time
                                                              (gethash "nextResetTime" limit)))
                                         (local-time:unix-to-timestamp
                                          (floor (/ time 1000))))
                      do (when (and (string-equal type "TOKENS_LIMIT")
                                    (= unit 3))
                           (alexandria:appendf result
                                               (list :5hour
                                                     (list :percentage percentage
                                                           :reset-at reset-time))))
                         (when (and (string-equal type "TOKENS_LIMIT")
                                    (= unit 6))
                           (alexandria:appendf result
                                               (list :week
                                                     (list :percentage percentage
                                                           :reset-at reset-time))))))
              result))))
    (error (e)
      (log:warn "Z.AI quota fetch failed: ~A" e)
      nil)))


;;; ---- icon -----------------------------------------------------------------

(defun icon-path ()
  "Return the pathname used for the rendered status-bar PNG icon."
  (merge-pathnames #p"barista-zai-quota.png"
                   (uiop:temporary-directory)))


;;; ---- display helpers ------------------------------------------------------

(defun metric-color (ratio)
  "Return the keyword colour for RATIO: :GREEN4, :DARKORANGE, or :RED."
  (cond ((< ratio 0.5) :GREEN4)
        ((< ratio 0.8) :DARKORANGE)
        (t             :RED)))


(defun percentage->ratio (p)
  "Convert a percentage (0–100) to a float ratio in [0.0, 1.0]."
  (max 0.0 (min 1.0 (/ (float (or p 0)) 100.0))))


(defun format-reset (timestamp now)
  "Describe the reset at TIMESTAMP relative to NOW, or return a placeholder for NIL."
  (if timestamp
      (let ((seconds (- (local-time:timestamp-to-unix timestamp)
                        (local-time:timestamp-to-unix now))))
        (if (plusp seconds)
            (format nil "in ~A"
                    (humanize-duration:humanize-duration
                     (local-time-duration:duration :sec seconds)))
            "now"))
      "--"))


(defun make-metric-row (label value-string ratio)
  "Build an NSAttributedString for one menu row."
  (join-attributed-string
   (list label :color :GRAY50)
   (list value-string :color (metric-color ratio))))


(defun refresh-quota (plugin)
  "Fetch quota data from Z.AI and update PLUGIN's slots and icon."
  (let ((limits (get-limits)))
    (when limits
      (let ((5h  (getf limits :5hour))
            (wk  (getf limits :week)))
        (when 5h
          (setf (get-5h-percent plugin)   (getf 5h :percentage)
                (get-5h-reset plugin)     (getf 5h :reset-at)))
        (when wk
          (setf (get-week-percent plugin) (getf wk :percentage)
                (get-week-reset plugin)   (getf wk :reset-at)))))
    (let ((5h-ratio (percentage->ratio (get-5h-percent plugin)))
          (wk-ratio (percentage->ratio (get-week-percent plugin))))
      (setf (get-image plugin)
            (render-bars-icon (list 5h-ratio wk-ratio)
                              (icon-path))))))


;;; ---- menu builder ---------------------------------------------------------

(defun build-quota-menu (plugin)
  "Build the dropdown NSMenu from PLUGIN's current quota data."
  (let* ((now      (local-time:now))
         (5h-pct   (or (get-5h-percent plugin)   0))
         (wk-pct   (or (get-week-percent plugin) 0))
         (5h-ratio (percentage->ratio 5h-pct))
         (wk-ratio (percentage->ratio wk-pct)))
    (build-menu
      (add-item (make-metric-row "5h quota   "
                                 (format nil "~D%   reset ~A"
                                         (round 5h-pct)
                                         (format-reset (get-5h-reset plugin) now))
                                 5h-ratio))
      (add-item (make-metric-row "Week quota "
                                 (format nil "~D%   reset ~A"
                                         (round wk-pct)
                                         (format-reset (get-week-reset plugin) now))
                                 wk-ratio))
      (add-separator)
      (add-item "Refresh now"
                :callback (lambda () (refresh-quota plugin))))))


;;; ---- plugin ---------------------------------------------------------------

(defplugin zai-quota
    ((5h-percent   :initform nil :accessor get-5h-percent)
     (week-percent :initform nil :accessor get-week-percent)
     (5h-reset     :initform nil :accessor get-5h-reset)
     (week-reset   :initform nil :accessor get-week-reset)
     (menu-ready   :initform nil :accessor get-menu-ready))
  (:title "ZAI")
  (:every (5 :minutes)
          ;; Wire up dynamic menu on first tick.
          (unless (get-menu-ready *plugin*)
            (setf (get-menu-thunk
                   (get-status-item *plugin*))
                  (let ((p *plugin*))
                    (lambda () (build-quota-menu p))))
            (setf (get-menu-ready *plugin*) t))
          (refresh-quota *plugin*)))
