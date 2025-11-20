;; Wend - Educational Grants for Girls
;; A milestone-based scholarship distribution protocol with community verification,
;; impact tracking, and transparent fund management for girls' education worldwide.

;; ========================================
;; Constants
;; ========================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u1001))
(define-constant ERR-INVALID-AMOUNT (err u1002))
(define-constant ERR-SCHOLAR-NOT-FOUND (err u1003))
(define-constant ERR-GRANT-NOT-FOUND (err u1004))
(define-constant ERR-MILESTONE-NOT-FOUND (err u1005))
(define-constant ERR-ALREADY-EXISTS (err u1006))
(define-constant ERR-INVALID-STATE (err u1007))
(define-constant ERR-INSUFFICIENT-FUNDS (err u1008))
(define-constant ERR-VERIFICATION-PENDING (err u1009))
(define-constant ERR-ALREADY-VERIFIED (err u1010))
(define-constant ERR-COOLDOWN-ACTIVE (err u1011))
(define-constant ERR-MAX-MILESTONES (err u1012))
(define-constant ERR-INVALID-PERCENTAGE (err u1013))
(define-constant ERR-GRANT-EXPIRED (err u1014))
(define-constant ERR-WITHDRAWAL-LOCKED (err u1015))
(define-constant ERR-INVALID-REGION (err u1016))
(define-constant ERR-VERIFIER-CONFLICT (err u1017))

;; Protocol parameters
(define-constant MIN-GRANT-AMOUNT u1000000) ;; 1 STX minimum
(define-constant MAX-MILESTONES u10)
(define-constant VERIFICATION-THRESHOLD u3) ;; Minimum verifiers needed
(define-constant VERIFIER-STAKE-AMOUNT u100000000) ;; 100 STX stake
(define-constant DISPUTE-WINDOW u1008) ;; ~7 days in blocks
(define-constant GRANT-EXPIRY-BLOCKS u52560) ;; ~1 year in blocks
(define-constant EMERGENCY-DELAY u144) ;; ~24 hours for emergency actions

;; ========================================
;; Data Variables
;; ========================================

(define-data-var total-grants-created uint u0)
(define-data-var total-funds-distributed uint u0)
(define-data-var total-scholars-funded uint u0)
(define-data-var protocol-fee-basis-points uint u50) ;; 0.5% fee
(define-data-var treasury-balance uint u0)
(define-data-var emergency-mode bool false)
(define-data-var next-scholar-id uint u1)
(define-data-var next-grant-id uint u1)
(define-data-var next-verifier-id uint u1)

;; ========================================
;; Data Maps
;; ========================================

;; Scholar profiles
(define-map scholars
  uint ;; scholar-id
  {
    wallet: principal,
    name-hash: (buff 32), ;; Privacy-preserving name hash
    region: (string-ascii 64),
    education-level: (string-ascii 32),
    registered-at: uint,
    total-received: uint,
    grants-completed: uint,
    reputation-score: uint,
    is-active: bool
  }
)

(define-map scholar-by-wallet principal uint)

;; Grant definitions
(define-map grants
  uint ;; grant-id
  {
    scholar-id: uint,
    donor: principal,
    total-amount: uint,
    released-amount: uint,
    created-at: uint,
    expires-at: uint,
    milestone-count: uint,
    current-milestone: uint,
    status: (string-ascii 20), ;; "active", "completed", "cancelled", "expired"
    metadata-hash: (buff 32) ;; IPFS hash for grant details
  }
)

;; Milestone tracking
(define-map milestones
  { grant-id: uint, milestone-index: uint }
  {
    description-hash: (buff 32),
    amount: uint,
    deadline: uint,
    verification-count: uint,
    is-released: bool,
    submitted-at: uint,
    evidence-hash: (buff 32)
  }
)

;; Verifier registry
(define-map verifiers
  uint ;; verifier-id
  {
    wallet: principal,
    stake-amount: uint,
    verifications-completed: uint,
    successful-verifications: uint,
    region-specialty: (string-ascii 64),
    registered-at: uint,
    is-active: bool,
    reputation: uint
  }
)

(define-map verifier-by-wallet principal uint)

;; Milestone verifications
(define-map milestone-verifications
  { grant-id: uint, milestone-index: uint, verifier-id: uint }
  {
    approved: bool,
    verified-at: uint,
    comments-hash: (buff 32)
  }
)

;; Donor profiles
(define-map donors
  principal
  {
    total-donated: uint,
    grants-funded: uint,
    scholars-supported: uint,
    first-donation: uint,
    impact-score: uint
  }
)

;; Regional funding pools
(define-map regional-pools
  (string-ascii 64)
  {
    total-allocated: uint,
    total-distributed: uint,
    scholars-count: uint,
    avg-grant-size: uint
  }
)

;; Dispute records
(define-map disputes
  { grant-id: uint, milestone-index: uint }
  {
    raised-by: principal,
    raised-at: uint,
    reason-hash: (buff 32),
    resolution: (string-ascii 20), ;; "pending", "approved", "rejected"
    resolved-at: uint
  }
)

;; Protocol administrators
(define-map administrators principal bool)

;; ========================================
;; Authorization Functions
;; ========================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-admin (account principal))
  (default-to false (map-get? administrators account))
)

(define-private (is-authorized-admin)
  (or (is-contract-owner) (is-admin tx-sender))
)

(define-read-only (get-scholar-id-by-wallet (wallet principal))
  (map-get? scholar-by-wallet wallet)
)

(define-read-only (get-verifier-id-by-wallet (wallet principal))
  (map-get? verifier-by-wallet wallet)
)

;; ========================================
;; Scholar Management
;; ========================================

(define-public (register-scholar 
  (name-hash (buff 32))
  (region (string-ascii 64))
  (education-level (string-ascii 32)))
  (let
    (
      (scholar-id (var-get next-scholar-id))
      (existing-id (map-get? scholar-by-wallet tx-sender))
    )
    ;; Check not already registered
    (asserts! (is-none existing-id) ERR-ALREADY-EXISTS)
    
    ;; Create scholar profile
    (map-set scholars scholar-id
      {
        wallet: tx-sender,
        name-hash: name-hash,
        region: region,
        education-level: education-level,
        registered-at: stacks-block-height,
        total-received: u0,
        grants-completed: u0,
        reputation-score: u100,
        is-active: true
      }
    )
    
    ;; Map wallet to ID
    (map-set scholar-by-wallet tx-sender scholar-id)
    
    ;; Update regional stats
    (update-regional-scholar-count region)
    
    ;; Increment counter
    (var-set next-scholar-id (+ scholar-id u1))
    (var-set total-scholars-funded (+ (var-get total-scholars-funded) u1))
    
    (ok scholar-id)
  )
)

(define-private (update-regional-scholar-count (region (string-ascii 64)))
  (let
    (
      (current-pool (default-to
        { total-allocated: u0, total-distributed: u0, scholars-count: u0, avg-grant-size: u0 }
        (map-get? regional-pools region)))
    )
    (map-set regional-pools region
      (merge current-pool { scholars-count: (+ (get scholars-count current-pool) u1) })
    )
  )
)

;; ========================================
;; Grant Helper Functions (must be defined before create-grant)
;; ========================================

;; Helper to create a single milestone
(define-private (create-single-milestone 
  (milestone-data { grant-id: uint, index: uint, amount: uint, deadline: uint, description: (buff 32) }))
  (begin
    (map-set milestones
      { grant-id: (get grant-id milestone-data), milestone-index: (get index milestone-data) }
      {
        description-hash: (get description milestone-data),
        amount: (get amount milestone-data),
        deadline: (get deadline milestone-data),
        verification-count: u0,
        is-released: false,
        submitted-at: u0,
        evidence-hash: 0x0000000000000000000000000000000000000000000000000000000000000000
      }
    )
    true
  )
)

(define-private (update-donor-stats (donor principal) (amount uint))
  (let
    (
      (current-stats (default-to
        { total-donated: u0, grants-funded: u0, scholars-supported: u0, first-donation: stacks-block-height, impact-score: u0 }
        (map-get? donors donor)))
    )
    (map-set donors donor
      {
        total-donated: (+ (get total-donated current-stats) amount),
        grants-funded: (+ (get grants-funded current-stats) u1),
        scholars-supported: (get scholars-supported current-stats),
        first-donation: (get first-donation current-stats),
        impact-score: (+ (get impact-score current-stats) (/ amount u1000000))
      }
    )
  )
)

(define-private (update-regional-allocation (region (string-ascii 64)) (amount uint))
  (let
    (
      (current-pool (default-to
        { total-allocated: u0, total-distributed: u0, scholars-count: u0, avg-grant-size: u0 }
        (map-get? regional-pools region)))
      (new-total (+ (get total-allocated current-pool) amount))
      (grant-count (+ (get scholars-count current-pool) u1))
    )
    (map-set regional-pools region
      {
        total-allocated: new-total,
        total-distributed: (get total-distributed current-pool),
        scholars-count: (get scholars-count current-pool),
        avg-grant-size: (/ new-total grant-count)
      }
    )
  )
)

(define-public (update-scholar-profile
  (scholar-id uint)
  (education-level (string-ascii 32)))
  (let
    (
      (scholar (unwrap! (map-get? scholars scholar-id) ERR-SCHOLAR-NOT-FOUND))
    )
    ;; Only scholar can update their profile
    (asserts! (is-eq tx-sender (get wallet scholar)) ERR-NOT-AUTHORIZED)
    
    (map-set scholars scholar-id
      (merge scholar { education-level: education-level })
    )
    
    (ok true)
  )
)

;; ========================================
;; Grant Creation and Management
;; ========================================

(define-public (create-grant
  (scholar-id uint)
  (total-amount uint)
  (milestone-amounts (list 10 uint))
  (milestone-deadlines (list 10 uint))
  (milestone-descriptions (list 10 (buff 32)))
  (metadata-hash (buff 32)))
  (let
    (
      (grant-id (var-get next-grant-id))
      (scholar (unwrap! (map-get? scholars scholar-id) ERR-SCHOLAR-NOT-FOUND))
      (milestone-count (len milestone-amounts))
      (calculated-total (fold + milestone-amounts u0))
    )
    ;; Validations
    (asserts! (>= total-amount MIN-GRANT-AMOUNT) ERR-INVALID-AMOUNT)
    (asserts! (<= milestone-count MAX-MILESTONES) ERR-MAX-MILESTONES)
    (asserts! (> milestone-count u0) ERR-MAX-MILESTONES)
    (asserts! (is-eq calculated-total total-amount) ERR-INVALID-AMOUNT)
    (asserts! (get is-active scholar) ERR-INVALID-STATE)
    
    ;; Transfer funds to contract
    (try! (stx-transfer? total-amount tx-sender (as-contract tx-sender)))
    
    ;; Create grant record
    (map-set grants grant-id
      {
        scholar-id: scholar-id,
        donor: tx-sender,
        total-amount: total-amount,
        released-amount: u0,
        created-at: stacks-block-height,
        expires-at: (+ stacks-block-height GRANT-EXPIRY-BLOCKS),
        milestone-count: milestone-count,
        current-milestone: u0,
        status: "active",
        metadata-hash: metadata-hash
      }
    )
    
    ;; Create milestones (up to 10)
    (match (element-at? milestone-amounts u0)
      amt0 (create-single-milestone { grant-id: grant-id, index: u0, amount: amt0, deadline: (unwrap-panic (element-at? milestone-deadlines u0)), description: (unwrap-panic (element-at? milestone-descriptions u0)) })
      true
    )
    (match (element-at? milestone-amounts u1)
      amt1 (create-single-milestone { grant-id: grant-id, index: u1, amount: amt1, deadline: (unwrap-panic (element-at? milestone-deadlines u1)), description: (unwrap-panic (element-at? milestone-descriptions u1)) })
      true
    )
    (match (element-at? milestone-amounts u2)
      amt2 (create-single-milestone { grant-id: grant-id, index: u2, amount: amt2, deadline: (unwrap-panic (element-at? milestone-deadlines u2)), description: (unwrap-panic (element-at? milestone-descriptions u2)) })
      true
    )
    (match (element-at? milestone-amounts u3)
      amt3 (create-single-milestone { grant-id: grant-id, index: u3, amount: amt3, deadline: (unwrap-panic (element-at? milestone-deadlines u3)), description: (unwrap-panic (element-at? milestone-descriptions u3)) })
      true
    )
    (match (element-at? milestone-amounts u4)
      amt4 (create-single-milestone { grant-id: grant-id, index: u4, amount: amt4, deadline: (unwrap-panic (element-at? milestone-deadlines u4)), description: (unwrap-panic (element-at? milestone-descriptions u4)) })
      true
    )
    (match (element-at? milestone-amounts u5)
      amt5 (create-single-milestone { grant-id: grant-id, index: u5, amount: amt5, deadline: (unwrap-panic (element-at? milestone-deadlines u5)), description: (unwrap-panic (element-at? milestone-descriptions u5)) })
      true
    )
    (match (element-at? milestone-amounts u6)
      amt6 (create-single-milestone { grant-id: grant-id, index: u6, amount: amt6, deadline: (unwrap-panic (element-at? milestone-deadlines u6)), description: (unwrap-panic (element-at? milestone-descriptions u6)) })
      true
    )
    (match (element-at? milestone-amounts u7)
      amt7 (create-single-milestone { grant-id: grant-id, index: u7, amount: amt7, deadline: (unwrap-panic (element-at? milestone-deadlines u7)), description: (unwrap-panic (element-at? milestone-descriptions u7)) })
      true
    )
    (match (element-at? milestone-amounts u8)
      amt8 (create-single-milestone { grant-id: grant-id, index: u8, amount: amt8, deadline: (unwrap-panic (element-at? milestone-deadlines u8)), description: (unwrap-panic (element-at? milestone-descriptions u8)) })
      true
    )
    (match (element-at? milestone-amounts u9)
      amt9 (create-single-milestone { grant-id: grant-id, index: u9, amount: amt9, deadline: (unwrap-panic (element-at? milestone-deadlines u9)), description: (unwrap-panic (element-at? milestone-descriptions u9)) })
      true
    )
    
    ;; Update donor stats
    (update-donor-stats tx-sender total-amount)
    
    ;; Update regional pool
    (update-regional-allocation (get region scholar) total-amount)
    
    ;; Increment counters
    (var-set next-grant-id (+ grant-id u1))
    (var-set total-grants-created (+ (var-get total-grants-created) u1))
    
    (ok grant-id)
  )
)

;; ========================================
;; Milestone Submission and Verification
;; ========================================

(define-public (submit-milestone-evidence
  (grant-id uint)
  (milestone-index uint)
  (evidence-hash (buff 32)))
  (let
    (
      (grant (unwrap! (map-get? grants grant-id) ERR-GRANT-NOT-FOUND))
      (scholar (unwrap! (map-get? scholars (get scholar-id grant)) ERR-SCHOLAR-NOT-FOUND))
      (milestone (unwrap! (map-get? milestones { grant-id: grant-id, milestone-index: milestone-index }) ERR-MILESTONE-NOT-FOUND))
    )
    ;; Only scholar can submit evidence
    (asserts! (is-eq tx-sender (get wallet scholar)) ERR-NOT-AUTHORIZED)
    ;; Grant must be active
    (asserts! (is-eq (get status grant) "active") ERR-INVALID-STATE)
    ;; Must be current milestone
    (asserts! (is-eq milestone-index (get current-milestone grant)) ERR-INVALID-STATE)
    ;; Not already released
    (asserts! (not (get is-released milestone)) ERR-ALREADY-VERIFIED)
    ;; Not expired
    (asserts! (< stacks-block-height (get expires-at grant)) ERR-GRANT-EXPIRED)
    
    ;; Update milestone with evidence
    (map-set milestones
      { grant-id: grant-id, milestone-index: milestone-index }
      (merge milestone
        {
          submitted-at: stacks-block-height,
          evidence-hash: evidence-hash
        }
      )
    )
    
    (ok true)
  )
)

(define-public (verify-milestone
  (grant-id uint)
  (milestone-index uint)
  (approved bool)
  (comments-hash (buff 32)))
  (let
    (
      (verifier-id (unwrap! (get-verifier-id-by-wallet tx-sender) ERR-NOT-AUTHORIZED))
      (verifier (unwrap! (map-get? verifiers verifier-id) ERR-NOT-AUTHORIZED))
      (grant (unwrap! (map-get? grants grant-id) ERR-GRANT-NOT-FOUND))
      (milestone (unwrap! (map-get? milestones { grant-id: grant-id, milestone-index: milestone-index }) ERR-MILESTONE-NOT-FOUND))
      (existing-verification (map-get? milestone-verifications { grant-id: grant-id, milestone-index: milestone-index, verifier-id: verifier-id }))
    )
    ;; Verifier must be active
    (asserts! (get is-active verifier) ERR-NOT-AUTHORIZED)
    ;; Evidence must be submitted
    (asserts! (> (get submitted-at milestone) u0) ERR-VERIFICATION-PENDING)
    ;; Not already verified by this verifier
    (asserts! (is-none existing-verification) ERR-ALREADY-VERIFIED)
    ;; Grant must be active
    (asserts! (is-eq (get status grant) "active") ERR-INVALID-STATE)
    ;; Verifier cannot be the donor (conflict of interest)
    (asserts! (not (is-eq (get wallet verifier) (get donor grant))) ERR-VERIFIER-CONFLICT)
    
    ;; Record verification
    (map-set milestone-verifications
      { grant-id: grant-id, milestone-index: milestone-index, verifier-id: verifier-id }
      {
        approved: approved,
        verified-at: stacks-block-height,
        comments-hash: comments-hash
      }
    )
    
    ;; Update milestone verification count if approved
    (if approved
      (let
        (
          (new-count (+ (get verification-count milestone) u1))
        )
        (map-set milestones
          { grant-id: grant-id, milestone-index: milestone-index }
          (merge milestone { verification-count: new-count })
        )
        ;; Check if threshold reached for auto-release
        (if (>= new-count VERIFICATION-THRESHOLD)
          (release-milestone-funds grant-id milestone-index)
          (ok true)
        )
      )
      (ok true)
    )
  )
)

(define-private (release-milestone-funds (grant-id uint) (milestone-index uint))
  (let
    (
      (grant (unwrap! (map-get? grants grant-id) ERR-GRANT-NOT-FOUND))
      (milestone (unwrap! (map-get? milestones { grant-id: grant-id, milestone-index: milestone-index }) ERR-MILESTONE-NOT-FOUND))
      (scholar (unwrap! (map-get? scholars (get scholar-id grant)) ERR-SCHOLAR-NOT-FOUND))
      (amount (get amount milestone))
      (fee (/ (* amount (var-get protocol-fee-basis-points)) u10000))
      (net-amount (- amount fee))
    )
    ;; Transfer funds to scholar
    (try! (as-contract (stx-transfer? net-amount tx-sender (get wallet scholar))))
    
    ;; Update treasury
    (var-set treasury-balance (+ (var-get treasury-balance) fee))
    
    ;; Mark milestone as released
    (map-set milestones
      { grant-id: grant-id, milestone-index: milestone-index }
      (merge milestone { is-released: true })
    )
    
    ;; Update grant
    (let
      (
        (new-released (+ (get released-amount grant) amount))
        (next-milestone (+ milestone-index u1))
        (is-completed (is-eq next-milestone (get milestone-count grant)))
      )
      (map-set grants grant-id
        (merge grant
          {
            released-amount: new-released,
            current-milestone: next-milestone,
            status: (if is-completed "completed" "active")
          }
        )
      )
      
      ;; Update scholar stats
      (map-set scholars (get scholar-id grant)
        (merge scholar
          {
            total-received: (+ (get total-received scholar) net-amount),
            grants-completed: (if is-completed
              (+ (get grants-completed scholar) u1)
              (get grants-completed scholar))
          }
        )
      )
      
      ;; Update global stats
      (var-set total-funds-distributed (+ (var-get total-funds-distributed) net-amount))
    )
    
    (ok true)
  )
)

;; ========================================
;; Verifier Management
;; ========================================

(define-public (register-verifier (region-specialty (string-ascii 64)))
  (let
    (
      (verifier-id (var-get next-verifier-id))
      (existing-id (map-get? verifier-by-wallet tx-sender))
    )
    ;; Check not already registered
    (asserts! (is-none existing-id) ERR-ALREADY-EXISTS)
    
    ;; Transfer stake
    (try! (stx-transfer? VERIFIER-STAKE-AMOUNT tx-sender (as-contract tx-sender)))
    
    ;; Create verifier profile
    (map-set verifiers verifier-id
      {
        wallet: tx-sender,
        stake-amount: VERIFIER-STAKE-AMOUNT,
        verifications-completed: u0,
        successful-verifications: u0,
        region-specialty: region-specialty,
        registered-at: stacks-block-height,
        is-active: true,
        reputation: u100
      }
    )
    
    ;; Map wallet to ID
    (map-set verifier-by-wallet tx-sender verifier-id)
    
    ;; Increment counter
    (var-set next-verifier-id (+ verifier-id u1))
    
    (ok verifier-id)
  )
)

(define-public (withdraw-verifier-stake)
  (let
    (
      (verifier-id (unwrap! (get-verifier-id-by-wallet tx-sender) ERR-NOT-AUTHORIZED))
      (verifier (unwrap! (map-get? verifiers verifier-id) ERR-NOT-AUTHORIZED))
    )
    ;; Must be active to withdraw
    (asserts! (get is-active verifier) ERR-INVALID-STATE)
    
    ;; Deactivate verifier
    (map-set verifiers verifier-id
      (merge verifier { is-active: false })
    )
    
    ;; Return stake
    (try! (as-contract (stx-transfer? (get stake-amount verifier) tx-sender (get wallet verifier))))
    
    (ok true)
  )
)

;; ========================================
;; Dispute Resolution
;; ========================================

(define-public (raise-dispute
  (grant-id uint)
  (milestone-index uint)
  (reason-hash (buff 32)))
  (let
    (
      (grant (unwrap! (map-get? grants grant-id) ERR-GRANT-NOT-FOUND))
      (milestone (unwrap! (map-get? milestones { grant-id: grant-id, milestone-index: milestone-index }) ERR-MILESTONE-NOT-FOUND))
      (existing-dispute (map-get? disputes { grant-id: grant-id, milestone-index: milestone-index }))
    )
    ;; Only donor can raise dispute
    (asserts! (is-eq tx-sender (get donor grant)) ERR-NOT-AUTHORIZED)
    ;; No existing dispute
    (asserts! (is-none existing-dispute) ERR-ALREADY-EXISTS)
    ;; Milestone not yet released
    (asserts! (not (get is-released milestone)) ERR-INVALID-STATE)
    ;; Within dispute window
    (asserts! (< (- stacks-block-height (get submitted-at milestone)) DISPUTE-WINDOW) ERR-INVALID-STATE)
    
    ;; Create dispute record
    (map-set disputes
      { grant-id: grant-id, milestone-index: milestone-index }
      {
        raised-by: tx-sender,
        raised-at: stacks-block-height,
        reason-hash: reason-hash,
        resolution: "pending",
        resolved-at: u0
      }
    )
    
    (ok true)
  )
)

(define-public (resolve-dispute
  (grant-id uint)
  (milestone-index uint)
  (approved bool))
  (let
    (
      (dispute (unwrap! (map-get? disputes { grant-id: grant-id, milestone-index: milestone-index }) ERR-MILESTONE-NOT-FOUND))
    )
    ;; Only admin can resolve
    (asserts! (is-authorized-admin) ERR-NOT-AUTHORIZED)
    ;; Must be pending
    (asserts! (is-eq (get resolution dispute) "pending") ERR-INVALID-STATE)
    
    ;; Update dispute
    (map-set disputes
      { grant-id: grant-id, milestone-index: milestone-index }
      (merge dispute
        {
          resolution: (if approved "approved" "rejected"),
          resolved-at: stacks-block-height
        }
      )
    )
    
    ;; If approved, release funds
    (if approved
      (release-milestone-funds grant-id milestone-index)
      (ok true)
    )
  )
)

;; ========================================
;; Emergency and Admin Functions
;; ========================================

(define-public (set-admin (account principal) (is-active bool))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (map-set administrators account is-active)
    (ok true)
  )
)

(define-public (set-emergency-mode (enabled bool))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set emergency-mode enabled)
    (ok true)
  )
)

(define-public (emergency-withdraw-grant (grant-id uint))
  (let
    (
      (grant (unwrap! (map-get? grants grant-id) ERR-GRANT-NOT-FOUND))
      (remaining (- (get total-amount grant) (get released-amount grant)))
    )
    ;; Only in emergency mode
    (asserts! (var-get emergency-mode) ERR-NOT-AUTHORIZED)
    ;; Only donor can withdraw
    (asserts! (is-eq tx-sender (get donor grant)) ERR-NOT-AUTHORIZED)
    ;; Grant must be active
    (asserts! (is-eq (get status grant) "active") ERR-INVALID-STATE)
    
    ;; Return remaining funds
    (try! (as-contract (stx-transfer? remaining tx-sender (get donor grant))))
    
    ;; Mark grant as cancelled
    (map-set grants grant-id
      (merge grant { status: "cancelled" })
    )
    
    (ok remaining)
  )
)

(define-public (withdraw-treasury (amount uint) (recipient principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (<= amount (var-get treasury-balance)) ERR-INSUFFICIENT-FUNDS)
    
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    
    (ok true)
  )
)

(define-public (update-protocol-fee (new-fee uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-fee u500) ERR-INVALID-PERCENTAGE) ;; Max 5%
    (var-set protocol-fee-basis-points new-fee)
    (ok true)
  )
)

;; ========================================
;; Read-Only Functions
;; ========================================

(define-read-only (get-scholar (scholar-id uint))
  (map-get? scholars scholar-id)
)

(define-read-only (get-grant (grant-id uint))
  (map-get? grants grant-id)
)

(define-read-only (get-milestone (grant-id uint) (milestone-index uint))
  (map-get? milestones { grant-id: grant-id, milestone-index: milestone-index })
)

(define-read-only (get-verifier (verifier-id uint))
  (map-get? verifiers verifier-id)
)

(define-read-only (get-donor-stats (donor principal))
  (map-get? donors donor)
)

(define-read-only (get-regional-pool (region (string-ascii 64)))
  (map-get? regional-pools region)
)

(define-read-only (get-dispute (grant-id uint) (milestone-index uint))
  (map-get? disputes { grant-id: grant-id, milestone-index: milestone-index })
)

(define-read-only (get-protocol-stats)
  {
    total-grants: (var-get total-grants-created),
    total-distributed: (var-get total-funds-distributed),
    total-scholars: (var-get total-scholars-funded),
    treasury-balance: (var-get treasury-balance),
    protocol-fee: (var-get protocol-fee-basis-points)
  }
)

(define-read-only (get-milestone-verification (grant-id uint) (milestone-index uint) (verifier-id uint))
  (map-get? milestone-verifications { grant-id: grant-id, milestone-index: milestone-index, verifier-id: verifier-id })
)

(define-read-only (is-grant-active (grant-id uint))
  (let
    (
      (grant (map-get? grants grant-id))
    )
    (if (is-some grant)
      (and
        (is-eq (get status (unwrap-panic grant)) "active")
        (< stacks-block-height (get expires-at (unwrap-panic grant)))
      )
      false
    )
  )
)

(define-read-only (get-scholar-grants-summary (scholar-id uint))
  (let
    (
      (scholar (map-get? scholars scholar-id))
    )
    (if (is-some scholar)
      (some {
        total-received: (get total-received (unwrap-panic scholar)),
        grants-completed: (get grants-completed (unwrap-panic scholar)),
        reputation: (get reputation-score (unwrap-panic scholar))
      })
      none
    )
  )
)

(define-read-only (calculate-grant-progress (grant-id uint))
  (let
    (
      (grant (map-get? grants grant-id))
    )
    (if (is-some grant)
      (let
        (
          (g (unwrap-panic grant))
          (total (get total-amount g))
          (released (get released-amount g))
        )
        (if (> total u0)
          (some (/ (* released u100) total))
          (some u0)
        )
      )
      none
    )
  )
)