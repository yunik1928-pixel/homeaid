;; HomeAid - Blockchain Housing Assistance Platform
;; A transparent and fair housing allocation system

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-APPLICATION-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-STATUS (err u103))
(define-constant ERR-INVALID-INPUT (err u104))
(define-constant ERR-INSUFFICIENT-RESOURCES (err u105))
(define-constant ERR-NOT-ADMIN (err u106))
(define-constant ERR-ALREADY-ALLOCATED (err u107))
(define-constant ERR-CANNOT-MODIFY (err u108))
(define-constant ERR-INVALID-HOUSING-TYPE (err u109))

;; Application status codes
(define-constant STATUS-PENDING u1)
(define-constant STATUS-UNDER-REVIEW u2)
(define-constant STATUS-APPROVED u3)
(define-constant STATUS-REJECTED u4)
(define-constant STATUS-ALLOCATED u5)
(define-constant STATUS-WITHDRAWN u6)

;; Housing unit types
(define-constant HOUSING-STUDIO u1)
(define-constant HOUSING-ONE-BR u2)
(define-constant HOUSING-TWO-BR u3)
(define-constant HOUSING-THREE-BR u4)
(define-constant HOUSING-FOUR-BR u5)

;; Data Variables
(define-data-var application-counter uint u0)
(define-data-var total-allocated uint u0)
(define-data-var total-rejected uint u0)
(define-data-var admin-counter uint u0)

;; Data Maps
;; Store housing assistance applications
(define-map applications
  { application-id: uint }
  {
    applicant: principal,
    household-size: uint,
    annual-income: uint,
    housing-type-requested: uint,
    status: uint,
    priority-score: uint,
    applied-at: uint,
    reviewed-at: uint,
    reviewed-by: (optional principal),
    reason: (string-ascii 256),
    document-hash: (string-ascii 64),
    emergency-status: bool,
    previous-housing: bool,
    employment-status: bool,
    dependents-count: uint,
    special-needs: bool
  }
)

;; Store allocated housing information
(define-map allocations
  { application-id: uint }
  {
    unit-id: (string-ascii 32),
    allocated-at: uint,
    allocated-by: principal,
    location: (string-ascii 128),
    move-in-date: uint
  }
)

;; Map applicants to their application IDs
(define-map applicant-applications
  { applicant: principal }
  { application-ids: (list 50 uint) }
)

;; Store administrator privileges
(define-map administrators
  { admin: principal }
  { 
    active: bool,
    added-at: uint,
    added-by: principal,
    permissions-level: uint
  }
)

;; Track available housing resources
(define-map housing-inventory
  { housing-type: uint }
  {
    total-units: uint,
    available-units: uint,
    allocated-units: uint,
    reserved-units: uint
  }
)

;; Store application statistics by applicant
(define-map applicant-stats
  { applicant: principal }
  {
    total-applications: uint,
    approved-count: uint,
    rejected-count: uint,
    pending-count: uint,
    last-application-date: uint
  }
)

;; Read-only functions

;; Get application details
(define-read-only (get-application (application-id uint))
  (map-get? applications { application-id: application-id })
)

;; Get allocation details
(define-read-only (get-allocation (application-id uint))
  (map-get? allocations { application-id: application-id })
)

;; Get applicant's application list
(define-read-only (get-applicant-applications (applicant principal))
  (default-to 
    { application-ids: (list) }
    (map-get? applicant-applications { applicant: applicant })
  )
)

;; Check if address is administrator
(define-read-only (is-administrator (address principal))
  (match (map-get? administrators { admin: address })
    admin-data (get active admin-data)
    false
  )
)

;; Get housing inventory status
(define-read-only (get-housing-inventory (housing-type uint))
  (map-get? housing-inventory { housing-type: housing-type })
)

;; Get total applications count
(define-read-only (get-application-counter)
  (var-get application-counter)
)

;; Get total allocated count
(define-read-only (get-total-allocated)
  (var-get total-allocated)
)

;; Get total rejected count
(define-read-only (get-total-rejected)
  (var-get total-rejected)
)

;; Get applicant statistics
(define-read-only (get-applicant-stats (applicant principal))
  (map-get? applicant-stats { applicant: applicant })
)

;; Calculate priority score based on need factors
(define-read-only (calculate-priority-score 
    (household-size uint)
    (annual-income uint)
    (emergency-status bool)
    (dependents-count uint)
    (special-needs bool)
  )
  (let
    (
      (base-score u100)
      (income-score (if (<= annual-income u25000) u50
                    (if (<= annual-income u40000) u30
                    (if (<= annual-income u60000) u15 u5))))
      (household-score (* household-size u10))
      (emergency-score (if emergency-status u100 u0))
      (dependents-score (* dependents-count u15))
      (special-needs-score (if special-needs u40 u0))
    )
    (+ base-score income-score household-score emergency-score dependents-score special-needs-score)
  )
)

;; Check if application can be modified
(define-read-only (can-modify-application (application-id uint))
  (match (get-application application-id)
    application
      (let ((status (get status application)))
        (or (is-eq status STATUS-PENDING) (is-eq status STATUS-UNDER-REVIEW))
      )
    false
  )
)

;; Public functions

;; Initialize contract owner as first administrator
(define-public (initialize)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set administrators
      { admin: CONTRACT-OWNER }
      {
        active: true,
        added-at: stacks-block-height,
        added-by: CONTRACT-OWNER,
        permissions-level: u10
      }
    )
    (ok true)
  )
)

;; Add new administrator
(define-public (add-administrator (new-admin principal) (permissions-level uint))
  (begin
    (asserts! (is-administrator tx-sender) ERR-NOT-ADMIN)
    (asserts! (not (is-administrator new-admin)) ERR-ALREADY-EXISTS)
    (map-set administrators
      { admin: new-admin }
      {
        active: true,
        added-at: stacks-block-height,
        added-by: tx-sender,
        permissions-level: permissions-level
      }
    )
    (var-set admin-counter (+ (var-get admin-counter) u1))
    (ok true)
  )
)

;; Remove administrator
(define-public (remove-administrator (admin principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq admin CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
    (map-set administrators
      { admin: admin }
      {
        active: false,
        added-at: stacks-block-height,
        added-by: tx-sender,
        permissions-level: u0
      }
    )
    (ok true)
  )
)

;; Set housing inventory
(define-public (set-housing-inventory 
    (housing-type uint)
    (total-units uint)
    (reserved-units uint)
  )
  (begin
    (asserts! (is-administrator tx-sender) ERR-NOT-ADMIN)
    (asserts! (and (>= housing-type HOUSING-STUDIO) (<= housing-type HOUSING-FOUR-BR)) ERR-INVALID-HOUSING-TYPE)
    (asserts! (>= total-units reserved-units) ERR-INVALID-INPUT)
    (map-set housing-inventory
      { housing-type: housing-type }
      {
        total-units: total-units,
        available-units: (- total-units reserved-units),
        allocated-units: u0,
        reserved-units: reserved-units
      }
    )
    (ok true)
  )
)

;; Submit housing assistance application
(define-public (submit-application
    (household-size uint)
    (annual-income uint)
    (housing-type-requested uint)
    (document-hash (string-ascii 64))
    (emergency-status bool)
    (previous-housing bool)
    (employment-status bool)
    (dependents-count uint)
    (special-needs bool)
    (reason (string-ascii 256))
  )
  (let
    (
      (application-id (+ (var-get application-counter) u1))
      (priority-score (calculate-priority-score household-size annual-income emergency-status dependents-count special-needs))
      (current-apps (get application-ids (get-applicant-applications tx-sender)))
      (current-stats (default-to
        { total-applications: u0, approved-count: u0, rejected-count: u0, pending-count: u0, last-application-date: u0 }
        (get-applicant-stats tx-sender)
      ))
    )
    (asserts! (> household-size u0) ERR-INVALID-INPUT)
    (asserts! (> annual-income u0) ERR-INVALID-INPUT)
    (asserts! (and (>= housing-type-requested HOUSING-STUDIO) (<= housing-type-requested HOUSING-FOUR-BR)) ERR-INVALID-HOUSING-TYPE)
    (asserts! (>= household-size dependents-count) ERR-INVALID-INPUT)
    
    ;; Create application record
    (map-set applications
      { application-id: application-id }
      {
        applicant: tx-sender,
        household-size: household-size,
        annual-income: annual-income,
        housing-type-requested: housing-type-requested,
        status: STATUS-PENDING,
        priority-score: priority-score,
        applied-at: stacks-block-height,
        reviewed-at: u0,
        reviewed-by: none,
        reason: reason,
        document-hash: document-hash,
        emergency-status: emergency-status,
        previous-housing: previous-housing,
        employment-status: employment-status,
        dependents-count: dependents-count,
        special-needs: special-needs
      }
    )
    
    ;; Update applicant's application list
    (map-set applicant-applications
      { applicant: tx-sender }
      { application-ids: (unwrap-panic (as-max-len? (append current-apps application-id) u50)) }
    )
    
    ;; Update applicant statistics
    (map-set applicant-stats
      { applicant: tx-sender }
      {
        total-applications: (+ (get total-applications current-stats) u1),
        approved-count: (get approved-count current-stats),
        rejected-count: (get rejected-count current-stats),
        pending-count: (+ (get pending-count current-stats) u1),
        last-application-date: stacks-block-height
      }
    )
    
    (var-set application-counter application-id)
    (ok application-id)
  )
)

;; Update application status to under review
(define-public (start-review (application-id uint))
  (let
    (
      (application (unwrap! (get-application application-id) ERR-APPLICATION-NOT-FOUND))
    )
    (asserts! (is-administrator tx-sender) ERR-NOT-ADMIN)
    (asserts! (is-eq (get status application) STATUS-PENDING) ERR-INVALID-STATUS)
    
    (map-set applications
      { application-id: application-id }
      (merge application { status: STATUS-UNDER-REVIEW, reviewed-at: stacks-block-height, reviewed-by: (some tx-sender) })
    )
    (ok true)
  )
)

;; Approve application
(define-public (approve-application (application-id uint))
  (let
    (
      (application (unwrap! (get-application application-id) ERR-APPLICATION-NOT-FOUND))
      (applicant (get applicant application))
      (current-stats (unwrap! (get-applicant-stats applicant) ERR-APPLICATION-NOT-FOUND))
    )
    (asserts! (is-administrator tx-sender) ERR-NOT-ADMIN)
    (asserts! (or (is-eq (get status application) STATUS-PENDING) (is-eq (get status application) STATUS-UNDER-REVIEW)) ERR-INVALID-STATUS)
    
    (map-set applications
      { application-id: application-id }
      (merge application { status: STATUS-APPROVED, reviewed-at: stacks-block-height, reviewed-by: (some tx-sender) })
    )
    
    ;; Update applicant statistics
    (map-set applicant-stats
      { applicant: applicant }
      (merge current-stats {
        approved-count: (+ (get approved-count current-stats) u1),
        pending-count: (- (get pending-count current-stats) u1)
      })
    )
    
    (ok true)
  )
)

;; Reject application
(define-public (reject-application (application-id uint) (rejection-reason (string-ascii 256)))
  (let
    (
      (application (unwrap! (get-application application-id) ERR-APPLICATION-NOT-FOUND))
      (applicant (get applicant application))
      (current-stats (unwrap! (get-applicant-stats applicant) ERR-APPLICATION-NOT-FOUND))
    )
    (asserts! (is-administrator tx-sender) ERR-NOT-ADMIN)
    (asserts! (or (is-eq (get status application) STATUS-PENDING) (is-eq (get status application) STATUS-UNDER-REVIEW)) ERR-INVALID-STATUS)
    
    (map-set applications
      { application-id: application-id }
      (merge application { 
        status: STATUS-REJECTED,
        reviewed-at: stacks-block-height,
        reviewed-by: (some tx-sender),
        reason: rejection-reason
      })
    )
    
    ;; Update applicant statistics
    (map-set applicant-stats
      { applicant: applicant }
      (merge current-stats {
        rejected-count: (+ (get rejected-count current-stats) u1),
        pending-count: (- (get pending-count current-stats) u1)
      })
    )
    
    (var-set total-rejected (+ (var-get total-rejected) u1))
    (ok true)
  )
)

;; Allocate housing to approved application
(define-public (allocate-housing
    (application-id uint)
    (unit-id (string-ascii 32))
    (location (string-ascii 128))
    (move-in-date uint)
  )
  (let
    (
      (application (unwrap! (get-application application-id) ERR-APPLICATION-NOT-FOUND))
      (housing-type (get housing-type-requested application))
      (inventory (unwrap! (get-housing-inventory housing-type) ERR-INVALID-HOUSING-TYPE))
    )
    (asserts! (is-administrator tx-sender) ERR-NOT-ADMIN)
    (asserts! (is-eq (get status application) STATUS-APPROVED) ERR-INVALID-STATUS)
    (asserts! (> (get available-units inventory) u0) ERR-INSUFFICIENT-RESOURCES)
    (asserts! (is-none (get-allocation application-id)) ERR-ALREADY-ALLOCATED)
    
    ;; Update application status
    (map-set applications
      { application-id: application-id }
      (merge application { status: STATUS-ALLOCATED })
    )
    
    ;; Create allocation record
    (map-set allocations
      { application-id: application-id }
      {
        unit-id: unit-id,
        allocated-at: stacks-block-height,
        allocated-by: tx-sender,
        location: location,
        move-in-date: move-in-date
      }
    )
    
    ;; Update housing inventory
    (map-set housing-inventory
      { housing-type: housing-type }
      (merge inventory {
        available-units: (- (get available-units inventory) u1),
        allocated-units: (+ (get allocated-units inventory) u1)
      })
    )
    
    (var-set total-allocated (+ (var-get total-allocated) u1))
    (ok true)
  )
)

;; Withdraw application (applicant only)
(define-public (withdraw-application (application-id uint))
  (let
    (
      (application (unwrap! (get-application application-id) ERR-APPLICATION-NOT-FOUND))
      (current-stats (unwrap! (get-applicant-stats tx-sender) ERR-APPLICATION-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get applicant application)) ERR-NOT-AUTHORIZED)
    (asserts! (can-modify-application application-id) ERR-CANNOT-MODIFY)
    
    (map-set applications
      { application-id: application-id }
      (merge application { status: STATUS-WITHDRAWN })
    )
    
    ;; Update applicant statistics
    (map-set applicant-stats
      { applicant: tx-sender }
      (merge current-stats {
        pending-count: (- (get pending-count current-stats) u1)
      })
    )
    
    (ok true)
  )
)

;; Update application details (before approval only)
(define-public (update-application
    (application-id uint)
    (household-size uint)
    (annual-income uint)
    (document-hash (string-ascii 64))
    (reason (string-ascii 256))
  )
  (let
    (
      (application (unwrap! (get-application application-id) ERR-APPLICATION-NOT-FOUND))
      (new-priority-score (calculate-priority-score 
        household-size 
        annual-income 
        (get emergency-status application)
        (get dependents-count application)
        (get special-needs application)
      ))
    )
    (asserts! (is-eq tx-sender (get applicant application)) ERR-NOT-AUTHORIZED)
    (asserts! (can-modify-application application-id) ERR-CANNOT-MODIFY)
    (asserts! (> household-size u0) ERR-INVALID-INPUT)
    (asserts! (> annual-income u0) ERR-INVALID-INPUT)
    
    (map-set applications
      { application-id: application-id }
      (merge application {
        household-size: household-size,
        annual-income: annual-income,
        priority-score: new-priority-score,
        document-hash: document-hash,
        reason: reason
      })
    )
    (ok true)
  )
)

;; title: housing-assistance
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

