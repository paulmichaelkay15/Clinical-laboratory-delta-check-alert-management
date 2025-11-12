;; title: delta-check-coordinator
;; version: 1.0.0
;; summary: Clinical laboratory delta check alert management and quality assurance system
;; description: Monitor result changes, identify implausible values, investigate discrepancies,
;;              verify accuracy, and prevent reporting errors

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-status (err u105))

;; Alert status codes
(define-constant status-pending u1)
(define-constant status-under-investigation u2)
(define-constant status-verified u3)
(define-constant status-corrected u4)
(define-constant status-confirmed u5)

;; Alert severity levels
(define-constant severity-low u1)
(define-constant severity-medium u2)
(define-constant severity-high u3)
(define-constant severity-critical u4)

;; Data Variables
(define-data-var alert-counter uint u0)
(define-data-var test-result-counter uint u0)
(define-data-var staff-counter uint u0)
(define-data-var rule-counter uint u0)

;; Data Maps

;; Laboratory staff
(define-map laboratory-staff
  { staff-id: uint }
  {
    staff-principal: principal,
    full-name: (string-ascii 100),
    role: (string-ascii 50),
    credentials: (string-ascii 100),
    registered-at: uint,
    active: bool
  }
)

(define-map staff-principals
  { staff-principal: principal }
  { staff-id: uint }
)

;; Delta check rules for different test types
(define-map delta-check-rules
  { rule-id: uint }
  {
    test-type: (string-ascii 100),
    threshold-percentage: uint,
    threshold-absolute: uint,
    timeframe-hours: uint,
    severity-level: uint,
    created-by: principal,
    created-at: uint,
    active: bool
  }
)

;; Test results
(define-map test-results
  { result-id: uint }
  {
    patient-id: (string-ascii 50),
    test-type: (string-ascii 100),
    result-value: uint,
    test-date: uint,
    performed-by: uint,
    verified: bool,
    released: bool
  }
)

;; Delta check alerts
(define-map delta-check-alerts
  { alert-id: uint }
  {
    previous-result-id: uint,
    current-result-id: uint,
    rule-id: uint,
    patient-id: (string-ascii 50),
    test-type: (string-ascii 100),
    previous-value: uint,
    current-value: uint,
    delta-percentage: uint,
    delta-absolute: uint,
    severity: uint,
    status: uint,
    generated-at: uint,
    assigned-to: (optional uint),
    notes: (string-utf8 1000)
  }
)

;; Alert investigations
(define-map alert-investigations
  { alert-id: uint }
  {
    investigator-id: uint,
    investigation-started: uint,
    investigation-completed: (optional uint),
    findings: (string-utf8 1000),
    corrective-action: (string-utf8 500),
    verified-result: (optional uint),
    resolution: (string-ascii 100)
  }
)

;; Public Functions

;; Register laboratory staff
(define-public (register-staff (full-name (string-ascii 100))
                               (role (string-ascii 50))
                               (credentials (string-ascii 100)))
  (let
    (
      (staff-id (+ (var-get staff-counter) u1))
    )
    (asserts! (> (len full-name) u0) err-invalid-input)
    (asserts! (is-none (map-get? staff-principals { staff-principal: tx-sender })) err-already-exists)
    
    (map-set laboratory-staff
      { staff-id: staff-id }
      {
        staff-principal: tx-sender,
        full-name: full-name,
        role: role,
        credentials: credentials,
        registered-at: block-height,
        active: true
      }
    )
    
    (map-set staff-principals
      { staff-principal: tx-sender }
      { staff-id: staff-id }
    )
    
    (var-set staff-counter staff-id)
    (ok staff-id)
  )
)

;; Create delta check rule
(define-public (create-delta-check-rule (test-type (string-ascii 100))
                                        (threshold-percentage uint)
                                        (threshold-absolute uint)
                                        (timeframe-hours uint)
                                        (severity-level uint))
  (let
    (
      (rule-id (+ (var-get rule-counter) u1))
    )
    (asserts! (> (len test-type) u0) err-invalid-input)
    (asserts! (or (> threshold-percentage u0) (> threshold-absolute u0)) err-invalid-input)
    (asserts! (> timeframe-hours u0) err-invalid-input)
    
    (map-set delta-check-rules
      { rule-id: rule-id }
      {
        test-type: test-type,
        threshold-percentage: threshold-percentage,
        threshold-absolute: threshold-absolute,
        timeframe-hours: timeframe-hours,
        severity-level: severity-level,
        created-by: tx-sender,
        created-at: block-height,
        active: true
      }
    )
    
    (var-set rule-counter rule-id)
    (ok rule-id)
  )
)

;; Record test result
(define-public (record-test-result (patient-id (string-ascii 50))
                                   (test-type (string-ascii 100))
                                   (result-value uint))
  (let
    (
      (result-id (+ (var-get test-result-counter) u1))
      (staff-data (unwrap! (map-get? staff-principals { staff-principal: tx-sender }) err-unauthorized))
    )
    (asserts! (> (len patient-id) u0) err-invalid-input)
    (asserts! (> (len test-type) u0) err-invalid-input)
    
    (map-set test-results
      { result-id: result-id }
      {
        patient-id: patient-id,
        test-type: test-type,
        result-value: result-value,
        test-date: block-height,
        performed-by: (get staff-id staff-data),
        verified: false,
        released: false
      }
    )
    
    (var-set test-result-counter result-id)
    (ok result-id)
  )
)

;; Generate delta check alert
(define-public (generate-delta-alert (previous-result-id uint)
                                     (current-result-id uint)
                                     (rule-id uint))
  (let
    (
      (alert-id (+ (var-get alert-counter) u1))
      (prev-result (unwrap! (map-get? test-results { result-id: previous-result-id }) err-not-found))
      (curr-result (unwrap! (map-get? test-results { result-id: current-result-id }) err-not-found))
      (rule (unwrap! (map-get? delta-check-rules { rule-id: rule-id }) err-not-found))
      (delta-abs (if (> (get result-value curr-result) (get result-value prev-result))
                     (- (get result-value curr-result) (get result-value prev-result))
                     (- (get result-value prev-result) (get result-value curr-result))))
      (delta-pct (if (> (get result-value prev-result) u0)
                     (/ (* delta-abs u100) (get result-value prev-result))
                     u0))
    )
    (asserts! (is-eq (get patient-id prev-result) (get patient-id curr-result)) err-invalid-input)
    (asserts! (is-eq (get test-type prev-result) (get test-type curr-result)) err-invalid-input)
    
    (map-set delta-check-alerts
      { alert-id: alert-id }
      {
        previous-result-id: previous-result-id,
        current-result-id: current-result-id,
        rule-id: rule-id,
        patient-id: (get patient-id curr-result),
        test-type: (get test-type curr-result),
        previous-value: (get result-value prev-result),
        current-value: (get result-value curr-result),
        delta-percentage: delta-pct,
        delta-absolute: delta-abs,
        severity: (get severity-level rule),
        status: status-pending,
        generated-at: block-height,
        assigned-to: none,
        notes: u""
      }
    )
    
    (var-set alert-counter alert-id)
    (ok alert-id)
  )
)

;; Assign alert to staff for investigation
(define-public (assign-alert (alert-id uint) (staff-id uint))
  (let
    (
      (alert (unwrap! (map-get? delta-check-alerts { alert-id: alert-id }) err-not-found))
    )
    (asserts! (is-some (map-get? laboratory-staff { staff-id: staff-id })) err-not-found)
    (asserts! (is-eq (get status alert) status-pending) err-invalid-status)
    
    (map-set delta-check-alerts
      { alert-id: alert-id }
      (merge alert {
        assigned-to: (some staff-id),
        status: status-under-investigation
      })
    )
    (ok true)
  )
)

;; Start investigation
(define-public (start-investigation (alert-id uint))
  (let
    (
      (alert (unwrap! (map-get? delta-check-alerts { alert-id: alert-id }) err-not-found))
      (staff-data (unwrap! (map-get? staff-principals { staff-principal: tx-sender }) err-unauthorized))
    )
    (asserts! (is-eq (get status alert) status-under-investigation) err-invalid-status)
    
    (map-set alert-investigations
      { alert-id: alert-id }
      {
        investigator-id: (get staff-id staff-data),
        investigation-started: block-height,
        investigation-completed: none,
        findings: u"",
        corrective-action: u"",
        verified-result: none,
        resolution: ""
      }
    )
    (ok true)
  )
)

;; Complete investigation
(define-public (complete-investigation (alert-id uint)
                                       (findings (string-utf8 1000))
                                       (corrective-action (string-utf8 500))
                                       (verified-result (optional uint))
                                       (resolution (string-ascii 100)))
  (let
    (
      (investigation (unwrap! (map-get? alert-investigations { alert-id: alert-id }) err-not-found))
      (alert (unwrap! (map-get? delta-check-alerts { alert-id: alert-id }) err-not-found))
      (staff-data (unwrap! (map-get? staff-principals { staff-principal: tx-sender }) err-unauthorized))
    )
    (asserts! (is-eq (get investigator-id investigation) (get staff-id staff-data)) err-unauthorized)
    
    (map-set alert-investigations
      { alert-id: alert-id }
      (merge investigation {
        investigation-completed: (some block-height),
        findings: findings,
        corrective-action: corrective-action,
        verified-result: verified-result,
        resolution: resolution
      })
    )
    
    (map-set delta-check-alerts
      { alert-id: alert-id }
      (merge alert { status: status-verified })
    )
    (ok true)
  )
)

;; Verify result accuracy
(define-public (verify-result (result-id uint))
  (let
    (
      (result (unwrap! (map-get? test-results { result-id: result-id }) err-not-found))
    )
    (map-set test-results
      { result-id: result-id }
      (merge result { verified: true })
    )
    (ok true)
  )
)

;; Release verified result
(define-public (release-result (result-id uint))
  (let
    (
      (result (unwrap! (map-get? test-results { result-id: result-id }) err-not-found))
    )
    (asserts! (get verified result) err-invalid-status)
    
    (map-set test-results
      { result-id: result-id }
      (merge result { released: true })
    )
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-staff (staff-id uint))
  (map-get? laboratory-staff { staff-id: staff-id })
)

(define-read-only (get-delta-check-rule (rule-id uint))
  (map-get? delta-check-rules { rule-id: rule-id })
)

(define-read-only (get-test-result (result-id uint))
  (map-get? test-results { result-id: result-id })
)

(define-read-only (get-alert (alert-id uint))
  (map-get? delta-check-alerts { alert-id: alert-id })
)

(define-read-only (get-investigation (alert-id uint))
  (map-get? alert-investigations { alert-id: alert-id })
)

(define-read-only (get-alert-count)
  (ok (var-get alert-counter))
)

(define-read-only (get-result-count)
  (ok (var-get test-result-counter))
)

(define-read-only (get-staff-count)
  (ok (var-get staff-counter))
)

(define-read-only (get-rule-count)
  (ok (var-get rule-counter))
)

