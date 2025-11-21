;; title: test-appropriateness-reviewer
;; version: 1.0.0
;; summary: Review test orders, identify inappropriate use, provide feedback, implement ordering guidelines, and optimize laboratory utilization
;; description: This contract manages the review and approval of clinical laboratory test orders,
;; enforcing evidence-based guidelines and tracking utilization patterns to reduce unnecessary testing.

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_STATUS (err u103))
(define-constant ERR_INVALID_PRIORITY (err u104))
(define-constant ERR_GUIDELINE_NOT_FOUND (err u105))
(define-constant ERR_TEST_NOT_FOUND (err u106))
(define-constant ERR_PROVIDER_NOT_FOUND (err u107))
(define-constant ERR_INVALID_SCORE (err u108))

;; Review Status Constants
(define-constant STATUS_PENDING u0)
(define-constant STATUS_APPROVED u1)
(define-constant STATUS_DENIED u2)
(define-constant STATUS_NEEDS_REVIEW u3)

;; Priority Levels
(define-constant PRIORITY_ROUTINE u0)
(define-constant PRIORITY_URGENT u1)
(define-constant PRIORITY_STAT u2)

;; Appropriateness Scores
(define-constant SCORE_APPROPRIATE u3)
(define-constant SCORE_MAY_BE_APPROPRIATE u2)
(define-constant SCORE_INAPPROPRIATE u1)

;; Data Variables
(define-data-var test-order-nonce uint u0)
(define-data-var guideline-nonce uint u0)
(define-data-var review-nonce uint u0)
(define-data-var total-orders uint u0)
(define-data-var total-reviews uint u0)
(define-data-var contract-active bool true)

;; Data Maps

;; Test Orders
(define-map test-orders
  uint
  {
    provider: principal,
    patient-id: (string-ascii 64),
    test-code: (string-ascii 32),
    test-name: (string-ascii 128),
    clinical-indication: (string-ascii 256),
    priority: uint,
    order-timestamp: uint,
    status: uint,
    reviewer: (optional principal),
    review-timestamp: (optional uint)
  }
)

;; Guidelines for test appropriateness
(define-map test-guidelines
  (string-ascii 32) ;; test-code
  {
    guideline-id: uint,
    test-name: (string-ascii 128),
    indications: (string-ascii 512),
    contraindications: (string-ascii 512),
    frequency-limit: uint,
    requires-review: bool,
    cost-tier: uint,
    active: bool,
    created-by: principal,
    created-at: uint,
    updated-at: uint
  }
)

;; Review records
(define-map reviews
  uint
  {
    order-id: uint,
    reviewer: principal,
    appropriateness-score: uint,
    review-notes: (string-ascii 512),
    decision: uint,
    review-timestamp: uint,
    follow-up-required: bool
  }
)

;; Provider statistics
(define-map provider-stats
  principal
  {
    total-orders: uint,
    approved-orders: uint,
    denied-orders: uint,
    pending-orders: uint,
    appropriateness-rate: uint,
    last-order-timestamp: uint
  }
)

;; Test utilization tracking
(define-map test-utilization
  (string-ascii 32) ;; test-code
  {
    total-ordered: uint,
    total-approved: uint,
    total-denied: uint,
    last-ordered: uint
  }
)

;; Administrative roles
(define-map administrators principal bool)
(define-map reviewers principal bool)

;; Initialize contract owner as admin and reviewer
(map-set administrators CONTRACT_OWNER true)
(map-set reviewers CONTRACT_OWNER true)

;; Private Functions

(define-private (is-administrator (user principal))
  (default-to false (map-get? administrators user))
)

(define-private (is-reviewer (user principal))
  (default-to false (map-get? reviewers user))
)

(define-private (increment-test-order-nonce)
  (let ((current-nonce (var-get test-order-nonce)))
    (var-set test-order-nonce (+ current-nonce u1))
    current-nonce
  )
)

(define-private (increment-guideline-nonce)
  (let ((current-nonce (var-get guideline-nonce)))
    (var-set guideline-nonce (+ current-nonce u1))
    current-nonce
  )
)

(define-private (increment-review-nonce)
  (let ((current-nonce (var-get review-nonce)))
    (var-set review-nonce (+ current-nonce u1))
    current-nonce
  )
)

(define-private (update-provider-stats-on-order (provider principal))
  (let (
    (current-stats (default-to 
      {total-orders: u0, approved-orders: u0, denied-orders: u0, pending-orders: u1, appropriateness-rate: u100, last-order-timestamp: u0}
      (map-get? provider-stats provider)
    ))
  )
    (map-set provider-stats provider
      (merge current-stats {
        total-orders: (+ (get total-orders current-stats) u1),
        pending-orders: (+ (get pending-orders current-stats) u1),
        last-order-timestamp: block-height
      })
    )
    true
  )
)

(define-private (update-test-utilization (test-code (string-ascii 32)))
  (let (
    (current-util (default-to
      {total-ordered: u0, total-approved: u0, total-denied: u0, last-ordered: u0}
      (map-get? test-utilization test-code)
    ))
  )
    (map-set test-utilization test-code
      (merge current-util {
        total-ordered: (+ (get total-ordered current-util) u1),
        last-ordered: block-height
      })
    )
    true
  )
)

;; Public Functions

;; Administrative Functions

(define-public (add-administrator (new-admin principal))
  (begin
    (asserts! (is-administrator tx-sender) ERR_UNAUTHORIZED)
    (ok (map-set administrators new-admin true))
  )
)

(define-public (remove-administrator (admin principal))
  (begin
    (asserts! (is-administrator tx-sender) ERR_UNAUTHORIZED)
    (asserts! (not (is-eq admin CONTRACT_OWNER)) ERR_UNAUTHORIZED)
    (ok (map-delete administrators admin))
  )
)

(define-public (add-reviewer (new-reviewer principal))
  (begin
    (asserts! (is-administrator tx-sender) ERR_UNAUTHORIZED)
    (ok (map-set reviewers new-reviewer true))
  )
)

(define-public (remove-reviewer (reviewer principal))
  (begin
    (asserts! (is-administrator tx-sender) ERR_UNAUTHORIZED)
    (ok (map-delete reviewers reviewer))
  )
)

(define-public (toggle-contract-status)
  (begin
    (asserts! (is-administrator tx-sender) ERR_UNAUTHORIZED)
    (ok (var-set contract-active (not (var-get contract-active))))
  )
)

;; Guideline Management

(define-public (create-test-guideline
  (test-code (string-ascii 32))
  (test-name (string-ascii 128))
  (indications (string-ascii 512))
  (contraindications (string-ascii 512))
  (frequency-limit uint)
  (requires-review bool)
  (cost-tier uint)
)
  (let (
    (guideline-id (increment-guideline-nonce))
  )
    (asserts! (is-administrator tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? test-guidelines test-code)) ERR_ALREADY_EXISTS)
    (ok (map-set test-guidelines test-code {
      guideline-id: guideline-id,
      test-name: test-name,
      indications: indications,
      contraindications: contraindications,
      frequency-limit: frequency-limit,
      requires-review: requires-review,
      cost-tier: cost-tier,
      active: true,
      created-by: tx-sender,
      created-at: block-height,
      updated-at: block-height
    }))
  )
)

(define-public (update-test-guideline
  (test-code (string-ascii 32))
  (indications (string-ascii 512))
  (contraindications (string-ascii 512))
  (frequency-limit uint)
  (requires-review bool)
  (cost-tier uint)
)
  (let (
    (existing-guideline (unwrap! (map-get? test-guidelines test-code) ERR_GUIDELINE_NOT_FOUND))
  )
    (asserts! (is-administrator tx-sender) ERR_UNAUTHORIZED)
    (ok (map-set test-guidelines test-code
      (merge existing-guideline {
        indications: indications,
        contraindications: contraindications,
        frequency-limit: frequency-limit,
        requires-review: requires-review,
        cost-tier: cost-tier,
        updated-at: block-height
      })
    ))
  )
)

(define-public (deactivate-guideline (test-code (string-ascii 32)))
  (let (
    (existing-guideline (unwrap! (map-get? test-guidelines test-code) ERR_GUIDELINE_NOT_FOUND))
  )
    (asserts! (is-administrator tx-sender) ERR_UNAUTHORIZED)
    (ok (map-set test-guidelines test-code
      (merge existing-guideline {
        active: false,
        updated-at: block-height
      })
    ))
  )
)

;; Test Order Management

(define-public (submit-test-order
  (patient-id (string-ascii 64))
  (test-code (string-ascii 32))
  (test-name (string-ascii 128))
  (clinical-indication (string-ascii 256))
  (priority uint)
)
  (let (
    (order-id (increment-test-order-nonce))
    (guideline (map-get? test-guidelines test-code))
  )
    (asserts! (var-get contract-active) ERR_UNAUTHORIZED)
    (asserts! (<= priority PRIORITY_STAT) ERR_INVALID_PRIORITY)
    
    ;; Create order
    (map-set test-orders order-id {
      provider: tx-sender,
      patient-id: patient-id,
      test-code: test-code,
      test-name: test-name,
      clinical-indication: clinical-indication,
      priority: priority,
      order-timestamp: block-height,
      status: (if (and (is-some guideline) (get requires-review (unwrap-panic guideline)))
        STATUS_NEEDS_REVIEW
        STATUS_PENDING
      ),
      reviewer: none,
      review-timestamp: none
    })
    
    ;; Update statistics
    (update-provider-stats-on-order tx-sender)
    (update-test-utilization test-code)
    (var-set total-orders (+ (var-get total-orders) u1))
    
    (ok order-id)
  )
)

;; Review Functions

(define-public (review-test-order
  (order-id uint)
  (appropriateness-score uint)
  (review-notes (string-ascii 512))
  (decision uint)
  (follow-up-required bool)
)
  (let (
    (order (unwrap! (map-get? test-orders order-id) ERR_TEST_NOT_FOUND))
    (review-id (increment-review-nonce))
    (provider (get provider order))
  )
    (asserts! (is-reviewer tx-sender) ERR_UNAUTHORIZED)
    (asserts! (<= appropriateness-score SCORE_APPROPRIATE) ERR_INVALID_SCORE)
    (asserts! (<= decision STATUS_NEEDS_REVIEW) ERR_INVALID_STATUS)
    
    ;; Create review record
    (map-set reviews review-id {
      order-id: order-id,
      reviewer: tx-sender,
      appropriateness-score: appropriateness-score,
      review-notes: review-notes,
      decision: decision,
      review-timestamp: block-height,
      follow-up-required: follow-up-required
    })
    
    ;; Update order with review
    (map-set test-orders order-id
      (merge order {
        status: decision,
        reviewer: (some tx-sender),
        review-timestamp: (some block-height)
      })
    )
    
    ;; Update provider statistics
    (let (
      (current-stats (unwrap! (map-get? provider-stats provider) ERR_PROVIDER_NOT_FOUND))
    )
      (map-set provider-stats provider
        (merge current-stats {
          approved-orders: (if (is-eq decision STATUS_APPROVED) (+ (get approved-orders current-stats) u1) (get approved-orders current-stats)),
          denied-orders: (if (is-eq decision STATUS_DENIED) (+ (get denied-orders current-stats) u1) (get denied-orders current-stats)),
          pending-orders: (if (> (get pending-orders current-stats) u0) (- (get pending-orders current-stats) u1) u0)
        })
      )
    )
    
    ;; Update test utilization
    (let (
      (test-code (get test-code order))
      (current-util (unwrap! (map-get? test-utilization test-code) ERR_TEST_NOT_FOUND))
    )
      (map-set test-utilization test-code
        (merge current-util {
          total-approved: (if (is-eq decision STATUS_APPROVED) (+ (get total-approved current-util) u1) (get total-approved current-util)),
          total-denied: (if (is-eq decision STATUS_DENIED) (+ (get total-denied current-util) u1) (get total-denied current-util))
        })
      )
    )
    
    (var-set total-reviews (+ (var-get total-reviews) u1))
    (ok review-id)
  )
)

(define-public (bulk-approve-orders (order-ids (list 10 uint)))
  (begin
    (asserts! (is-reviewer tx-sender) ERR_UNAUTHORIZED)
    (ok (map approve-single-order order-ids))
  )
)

(define-private (approve-single-order (order-id uint))
  (match (map-get? test-orders order-id)
    order (begin
      (map-set test-orders order-id
        (merge order {
          status: STATUS_APPROVED,
          reviewer: (some tx-sender),
          review-timestamp: (some block-height)
        })
      )
      true
    )
    false
  )
)

;; Read-Only Functions

(define-read-only (get-test-order (order-id uint))
  (ok (map-get? test-orders order-id))
)

(define-read-only (get-test-guideline (test-code (string-ascii 32)))
  (ok (map-get? test-guidelines test-code))
)

(define-read-only (get-review (review-id uint))
  (ok (map-get? reviews review-id))
)

(define-read-only (get-provider-stats (provider principal))
  (ok (map-get? provider-stats provider))
)

(define-read-only (get-test-utilization (test-code (string-ascii 32)))
  (ok (map-get? test-utilization test-code))
)

(define-read-only (is-admin (user principal))
  (ok (is-administrator user))
)

(define-read-only (is-reviewer-active (user principal))
  (ok (is-reviewer user))
)

(define-read-only (get-contract-stats)
  (ok {
    total-orders: (var-get total-orders),
    total-reviews: (var-get total-reviews),
    contract-active: (var-get contract-active),
    current-order-nonce: (var-get test-order-nonce),
    current-review-nonce: (var-get review-nonce),
    current-guideline-nonce: (var-get guideline-nonce)
  })
)

(define-read-only (get-contract-owner)
  (ok CONTRACT_OWNER)
)

(define-read-only (calculate-approval-rate (provider principal))
  (match (map-get? provider-stats provider)
    stats (let (
      (total (get total-orders stats))
      (approved (get approved-orders stats))
    )
      (if (> total u0)
        (ok (/ (* approved u100) total))
        (ok u0)
      )
    )
    ERR_PROVIDER_NOT_FOUND
  )
)

