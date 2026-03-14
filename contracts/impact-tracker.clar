;; Philanthropic Impact Tracker Contract
;; Measures verified results for aid projects before releasing funding

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-state (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-params (err u106))
(define-constant err-not-validator (err u107))
(define-constant err-already-validated (err u108))
(define-constant err-milestone-incomplete (err u109))
(define-constant err-validation-pending (err u110))
(define-constant err-project-inactive (err u111))

;; Data Variables
(define-data-var contract-paused bool false)
(define-data-var validation-threshold uint u3)
(define-data-var project-counter uint u0)
(define-data-var milestone-counter uint u0)
(define-data-var total-projects-funded uint u0)
(define-data-var total-milestones-completed uint u0)
(define-data-var total-funds-distributed uint u0)

;; Data Maps
(define-map validators principal bool)

(define-map projects
  uint
  {
    organization: principal,
    name: (string-ascii 100),
    description: (string-ascii 500),
    funding-goal: uint,
    funds-raised: uint,
    funds-released: uint,
    created-at: uint,
    status: (string-ascii 20),
    total-milestones: uint,
    completed-milestones: uint
  }
)

(define-map milestones
  uint
  {
    project-id: uint,
    title: (string-ascii 100),
    description: (string-ascii 500),
    funding-amount: uint,
    target-metric: uint,
    achieved-metric: uint,
    evidence-hash: (optional (buff 32)),
    submitted-at: (optional uint),
    status: (string-ascii 20),
    validations-received: uint,
    validations-required: uint
  }
)

(define-map milestone-validations
  { milestone-id: uint, validator: principal }
  { approved: bool, validated-at: uint, notes: (string-ascii 200) }
)

(define-map project-funders
  { project-id: uint, funder: principal }
  { amount: uint, contributed-at: uint }
)

(define-map organization-stats
  principal
  {
    total-projects: uint,
    successful-projects: uint,
    total-raised: uint,
    total-released: uint,
    reputation-score: uint
  }
)

(define-map validator-stats
  principal
  {
    total-validations: uint,
    approved-count: uint,
    rejected-count: uint,
    joined-at: uint
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-validator (address principal))
  (default-to false (map-get? validators address))
)

(define-private (calculate-reputation (total uint) (successful uint))
  (if (is-eq total u0)
    u100
    (/ (* successful u100) total)
  )
)

;; Read-Only Functions
(define-read-only (get-project-details (project-id uint))
  (map-get? projects project-id)
)

(define-read-only (get-milestone-status (milestone-id uint))
  (map-get? milestones milestone-id)
)

(define-read-only (get-organization-history (org principal))
  (map-get? organization-stats org)
)

(define-read-only (get-validator-info (validator principal))
  (map-get? validator-stats validator)
)

(define-read-only (get-validation-details (milestone-id uint) (validator principal))
  (map-get? milestone-validations { milestone-id: milestone-id, validator: validator })
)

(define-read-only (get-funder-contribution (project-id uint) (funder principal))
  (map-get? project-funders { project-id: project-id, funder: funder })
)

(define-read-only (is-validator-registered (address principal))
  (is-validator address)
)

(define-read-only (get-contract-stats)
  {
    total-projects: (var-get total-projects-funded),
    total-milestones: (var-get total-milestones-completed),
    total-distributed: (var-get total-funds-distributed),
    validation-threshold: (var-get validation-threshold),
    paused: (var-get contract-paused)
  }
)

(define-read-only (get-validation-progress (milestone-id uint))
  (match (map-get? milestones milestone-id)
    milestone (ok {
      received: (get validations-received milestone),
      required: (get validations-required milestone),
      status: (get status milestone)
    })
    err-not-found
  )
)

(define-read-only (get-project-funding-status (project-id uint))
  (match (map-get? projects project-id)
    project (ok {
      goal: (get funding-goal project),
      raised: (get funds-raised project),
      released: (get funds-released project),
      remaining: (- (get funds-raised project) (get funds-released project))
    })
    err-not-found
  )
)

;; Public Functions - Administrative
(define-public (register-validator (validator principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (not (is-validator validator)) err-already-exists)
    (map-set validators validator true)
    (map-set validator-stats validator {
      total-validations: u0,
      approved-count: u0,
      rejected-count: u0,
      joined-at: burn-block-height
    })
    (ok true)
  )
)

(define-public (remove-validator (validator principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (is-validator validator) err-not-found)
    (map-delete validators validator)
    (ok true)
  )
)

(define-public (update-validation-threshold (new-threshold uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (> new-threshold u0) err-invalid-params)
    (var-set validation-threshold new-threshold)
    (ok true)
  )
)

(define-public (toggle-contract-pause)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set contract-paused (not (var-get contract-paused)))
    (ok (var-get contract-paused))
  )
)

;; Public Functions - Project Management
(define-public (create-project (name (string-ascii 100)) (description (string-ascii 500)) (funding-goal uint))
  (let
    (
      (project-id (+ (var-get project-counter) u1))
      (org tx-sender)
    )
    (asserts! (not (var-get contract-paused)) err-invalid-state)
    (asserts! (> funding-goal u0) err-invalid-params)
    (asserts! (> (len name) u0) err-invalid-params)
    
    (map-set projects project-id {
      organization: org,
      name: name,
      description: description,
      funding-goal: funding-goal,
      funds-raised: u0,
      funds-released: u0,
      created-at: burn-block-height,
      status: "active",
      total-milestones: u0,
      completed-milestones: u0
    })
    
    (match (map-get? organization-stats org)
      stats (map-set organization-stats org {
        total-projects: (+ (get total-projects stats) u1),
        successful-projects: (get successful-projects stats),
        total-raised: (get total-raised stats),
        total-released: (get total-released stats),
        reputation-score: (get reputation-score stats)
      })
      (map-set organization-stats org {
        total-projects: u1,
        successful-projects: u0,
        total-raised: u0,
        total-released: u0,
        reputation-score: u100
      })
    )
    
    (var-set project-counter project-id)
    (ok project-id)
  )
)

(define-public (add-milestone (project-id uint) (title (string-ascii 100)) (description (string-ascii 500)) 
                               (funding-amount uint) (target-metric uint))
  (let
    (
      (milestone-id (+ (var-get milestone-counter) u1))
      (project (unwrap! (map-get? projects project-id) err-not-found))
    )
    (asserts! (is-eq (get organization project) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status project) "active") err-project-inactive)
    (asserts! (> funding-amount u0) err-invalid-params)
    (asserts! (> target-metric u0) err-invalid-params)
    
    (map-set milestones milestone-id {
      project-id: project-id,
      title: title,
      description: description,
      funding-amount: funding-amount,
      target-metric: target-metric,
      achieved-metric: u0,
      evidence-hash: none,
      submitted-at: none,
      status: "pending",
      validations-received: u0,
      validations-required: (var-get validation-threshold)
    })
    
    (map-set projects project-id
      (merge project { total-milestones: (+ (get total-milestones project) u1) })
    )
    
    (var-set milestone-counter milestone-id)
    (ok milestone-id)
  )
)

(define-public (fund-project (project-id uint) (amount uint))
  (let
    (
      (project (unwrap! (map-get? projects project-id) err-not-found))
      (funder tx-sender)
    )
    (asserts! (not (var-get contract-paused)) err-invalid-state)
    (asserts! (is-eq (get status project) "active") err-project-inactive)
    (asserts! (> amount u0) err-invalid-params)
    
    (try! (stx-transfer? amount funder (as-contract tx-sender)))
    
    (match (map-get? project-funders { project-id: project-id, funder: funder })
      existing (map-set project-funders { project-id: project-id, funder: funder } {
        amount: (+ (get amount existing) amount),
        contributed-at: (get contributed-at existing)
      })
      (map-set project-funders { project-id: project-id, funder: funder } {
        amount: amount,
        contributed-at: burn-block-height
      })
    )
    
    (map-set projects project-id
      (merge project { funds-raised: (+ (get funds-raised project) amount) })
    )
    
    (match (map-get? organization-stats (get organization project))
      stats (map-set organization-stats (get organization project)
        (merge stats { total-raised: (+ (get total-raised stats) amount) })
      )
      true
    )
    
    (ok true)
  )
)

;; Public Functions - Impact Measurement
(define-public (submit-evidence (milestone-id uint) (evidence-hash (buff 32)) (achieved-metric uint))
  (let
    (
      (milestone (unwrap! (map-get? milestones milestone-id) err-not-found))
      (project (unwrap! (map-get? projects (get project-id milestone)) err-not-found))
    )
    (asserts! (is-eq (get organization project) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status milestone) "pending") err-invalid-state)
    (asserts! (>= achieved-metric (get target-metric milestone)) err-invalid-params)
    
    (map-set milestones milestone-id
      (merge milestone {
        evidence-hash: (some evidence-hash),
        achieved-metric: achieved-metric,
        submitted-at: (some burn-block-height),
        status: "under-review"
      })
    )
    
    (ok true)
  )
)

(define-public (validate-milestone (milestone-id uint) (approved bool) (notes (string-ascii 200)))
  (let
    (
      (milestone (unwrap! (map-get? milestones milestone-id) err-not-found))
      (validator tx-sender)
      (validation-key { milestone-id: milestone-id, validator: validator })
    )
    (asserts! (is-validator validator) err-not-validator)
    (asserts! (is-eq (get status milestone) "under-review") err-invalid-state)
    (asserts! (is-none (map-get? milestone-validations validation-key)) err-already-validated)
    
    (map-set milestone-validations validation-key {
      approved: approved,
      validated-at: burn-block-height,
      notes: notes
    })
    
    (let
      (
        (new-validations (+ (get validations-received milestone) u1))
      )
      (map-set milestones milestone-id
        (merge milestone { validations-received: new-validations })
      )
      
      (match (map-get? validator-stats validator)
        stats (map-set validator-stats validator {
          total-validations: (+ (get total-validations stats) u1),
          approved-count: (if approved (+ (get approved-count stats) u1) (get approved-count stats)),
          rejected-count: (if approved (get rejected-count stats) (+ (get rejected-count stats) u1)),
          joined-at: (get joined-at stats)
        })
        true
      )
      
      (if (and approved (>= new-validations (get validations-required milestone)))
        (try! (complete-milestone milestone-id))
        true
      )
    )
    
    (ok true)
  )
)

(define-private (complete-milestone (milestone-id uint))
  (let
    (
      (milestone (unwrap! (map-get? milestones milestone-id) err-not-found))
      (project (unwrap! (map-get? projects (get project-id milestone)) err-not-found))
    )
    (map-set milestones milestone-id
      (merge milestone { status: "completed" })
    )
    
    (map-set projects (get project-id milestone)
      (merge project { completed-milestones: (+ (get completed-milestones project) u1) })
    )
    
    (var-set total-milestones-completed (+ (var-get total-milestones-completed) u1))
    
    (ok true)
  )
)

(define-public (release-funds (milestone-id uint))
  (let
    (
      (milestone (unwrap! (map-get? milestones milestone-id) err-not-found))
      (project (unwrap! (map-get? projects (get project-id milestone)) err-not-found))
      (org (get organization project))
      (amount (get funding-amount milestone))
      (available-funds (- (get funds-raised project) (get funds-released project)))
    )
    (asserts! (is-eq (get status milestone) "completed") err-milestone-incomplete)
    (asserts! (>= available-funds amount) err-insufficient-funds)
    
    (try! (as-contract (stx-transfer? amount tx-sender org)))
    
    (map-set projects (get project-id milestone)
      (merge project { funds-released: (+ (get funds-released project) amount) })
    )
    
    (match (map-get? organization-stats org)
      stats (map-set organization-stats org
        (merge stats { 
          total-released: (+ (get total-released stats) amount),
          reputation-score: (calculate-reputation 
            (get total-projects stats) 
            (+ (get successful-projects stats) u1)
          )
        })
      )
      true
    )
    
    (var-set total-funds-distributed (+ (var-get total-funds-distributed) amount))
    
    (ok amount)
  )
)

(define-public (cancel-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects project-id) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-eq (get organization project) tx-sender)) err-unauthorized)
    (asserts! (is-eq (get status project) "active") err-invalid-state)
    
    (map-set projects project-id
      (merge project { status: "cancelled" })
    )
    
    (ok true)
  )
)

;; title: impact-tracker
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

