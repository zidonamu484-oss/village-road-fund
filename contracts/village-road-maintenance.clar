;; title: village-road-maintenance
;; version:
;; summary:
;; description:
;; Village Road Maintenance Fund Smart Contract
;; A decentralized system for rural communities to pool funds and vote on road repairs

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-contributor (err u101))
(define-constant err-insufficient-funds (err u102))
(define-constant err-proposal-not-found (err u103))
(define-constant err-already-voted (err u104))
(define-constant err-proposal-closed (err u105))
(define-constant err-proposal-not-approved (err u106))
(define-constant err-proposal-already-executed (err u107))
(define-constant err-invalid-amount (err u108))
(define-constant err-proposal-exists (err u109))
(define-constant err-voting-period-active (err u110))
(define-constant err-no-shares (err u111))
(define-constant err-transfer-failed (err u112))
(define-constant err-proposal-not-executable (err u113))

;; Minimum contribution amount (0.1 STX)
(define-constant min-contribution u100000)

;; Voting period in blocks (approximately 1 week)
(define-constant voting-period u1008)

;; Approval threshold percentage (60%)
(define-constant approval-threshold u60)

;; Maximum active proposals
(define-constant max-active-proposals u50)

;; Data Variables
(define-data-var total-fund-balance uint u0)
(define-data-var total-shares uint u0)
(define-data-var proposal-counter uint u0)
(define-data-var active-proposal-count uint u0)
(define-data-var total-contributors uint u0)
(define-data-var fund-administrator principal contract-owner)

;; Data Maps

;; Track contributor information
(define-map contributors
  principal
  {
    shares: uint,
    total-contributed: uint,
    contribution-count: uint,
    last-contribution-block: uint,
    is-active: bool
  }
)

;; Track repair proposals
(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    location: (string-ascii 200),
    estimated-cost: uint,
    contractor: (optional principal),
    submission-block: uint,
    voting-end-block: uint,
    votes-for: uint,
    votes-against: uint,
    total-voting-shares: uint,
    status: (string-ascii 20),
    executed: bool,
    execution-block: uint
  }
)

;; Track individual votes on proposals
(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote-type: bool,
    voting-shares: uint,
    vote-block: uint
  }
)

;; Track proposal execution details
(define-map execution-records
  uint
  {
    executed-by: principal,
    amount-disbursed: uint,
    recipient: principal,
    execution-timestamp: uint,
    notes: (string-ascii 200)
  }
)

;; Track contribution history
(define-map contribution-history
  { contributor: principal, contribution-id: uint }
  {
    amount: uint,
    shares-received: uint,
    block-height: uint,
    timestamp: uint
  }
)

;; Read-only functions

(define-read-only (get-fund-balance)
  (var-get total-fund-balance)
)

(define-read-only (get-total-shares)
  (var-get total-shares)
)

(define-read-only (get-contributor-info (contributor principal))
  (map-get? contributors contributor)
)

(define-read-only (get-contributor-shares (contributor principal))
  (default-to u0
    (get shares (map-get? contributors contributor))
  )
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-proposal-count)
  (var-get proposal-counter)
)

(define-read-only (get-active-proposal-count)
  (var-get active-proposal-count)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (has-voted (proposal-id uint) (voter principal))
  (is-some (map-get? votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-execution-record (proposal-id uint))
  (map-get? execution-records proposal-id)
)

(define-read-only (get-total-contributors)
  (var-get total-contributors)
)

(define-read-only (get-fund-administrator)
  (var-get fund-administrator)
)

(define-read-only (calculate-voting-result (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal
    (let
      (
        (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
        (votes-for (get votes-for proposal))
      )
      (if (> total-votes u0)
        (ok {
          votes-for: votes-for,
          votes-against: (get votes-against proposal),
          total-votes: total-votes,
          approval-percentage: (/ (* votes-for u100) total-votes),
          is-approved: (>= (/ (* votes-for u100) total-votes) approval-threshold)
        })
        (ok {
          votes-for: u0,
          votes-against: u0,
          total-votes: u0,
          approval-percentage: u0,
          is-approved: false
        })
      )
    )
    err-proposal-not-found
  )
)

(define-read-only (is-proposal-approved (proposal-id uint))
  (match (calculate-voting-result proposal-id)
    result (ok (get is-approved result))
    error (err error)
  )
)

(define-read-only (get-contribution-history (contributor principal) (contribution-id uint))
  (map-get? contribution-history { contributor: contributor, contribution-id: contribution-id })
)

;; Public functions

;; Contribute funds to the road maintenance pool
(define-public (contribute-funds (amount uint))
  (let
    (
      (contributor tx-sender)
      (existing-info (default-to
        { shares: u0, total-contributed: u0, contribution-count: u0, last-contribution-block: u0, is-active: false }
        (map-get? contributors contributor)
      ))
      (new-shares amount)
      (contribution-id (get contribution-count existing-info))
    )
    (asserts! (>= amount min-contribution) err-invalid-amount)
    
    ;; Transfer STX to contract
    (try! (stx-transfer? amount contributor (as-contract tx-sender)))
    
    ;; Update contributor info
    (map-set contributors
      contributor
      {
        shares: (+ (get shares existing-info) new-shares),
        total-contributed: (+ (get total-contributed existing-info) amount),
        contribution-count: (+ contribution-id u1),
        last-contribution-block: stacks-block-height,
        is-active: true
      }
    )
    
    ;; Record contribution history
    (map-set contribution-history
      { contributor: contributor, contribution-id: contribution-id }
      {
        amount: amount,
        shares-received: new-shares,
        block-height: stacks-block-height,
        timestamp: stacks-block-height
      }
    )
    
    ;; Update totals
    (var-set total-fund-balance (+ (var-get total-fund-balance) amount))
    (var-set total-shares (+ (var-get total-shares) new-shares))
    
    ;; Increment contributor count if new
    (if (not (get is-active existing-info))
      (var-set total-contributors (+ (var-get total-contributors) u1))
      true
    )
    
    (ok { shares: new-shares, total-shares: (+ (get shares existing-info) new-shares) })
  )
)

;; Submit a new road repair proposal
(define-public (submit-proposal
  (title (string-ascii 100))
  (description (string-ascii 500))
  (location (string-ascii 200))
  (estimated-cost uint)
  (contractor (optional principal))
)
  (let
    (
      (proposer tx-sender)
      (contributor-info (map-get? contributors proposer))
      (new-proposal-id (+ (var-get proposal-counter) u1))
    )
    ;; Check if proposer is a contributor
    (asserts! (is-some contributor-info) err-not-contributor)
    
    ;; Check if contributor has shares
    (asserts! (> (get shares (unwrap! contributor-info err-not-contributor)) u0) err-no-shares)
    
    ;; Check estimated cost doesn't exceed fund balance
    (asserts! (<= estimated-cost (var-get total-fund-balance)) err-insufficient-funds)
    
    ;; Check active proposals limit
    (asserts! (< (var-get active-proposal-count) max-active-proposals) err-proposal-exists)
    
    ;; Create proposal
    (map-set proposals
      new-proposal-id
      {
        proposer: proposer,
        title: title,
        description: description,
        location: location,
        estimated-cost: estimated-cost,
        contractor: contractor,
        submission-block: stacks-block-height,
        voting-end-block: (+ stacks-block-height voting-period),
        votes-for: u0,
        votes-against: u0,
        total-voting-shares: u0,
        status: "active",
        executed: false,
        execution-block: u0
      }
    )
    
    ;; Update counters
    (var-set proposal-counter new-proposal-id)
    (var-set active-proposal-count (+ (var-get active-proposal-count) u1))
    
    (ok new-proposal-id)
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let
    (
      (voter tx-sender)
      (contributor-info (unwrap! (map-get? contributors voter) err-not-contributor))
      (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
      (voter-shares (get shares contributor-info))
    )
    ;; Check if voter is a contributor with shares
    (asserts! (> voter-shares u0) err-no-shares)
    
    ;; Check if proposal is still in voting period
    (asserts! (<= stacks-block-height (get voting-end-block proposal)) err-proposal-closed)
    
    ;; Check if voter hasn't voted yet
    (asserts! (not (has-voted proposal-id voter)) err-already-voted)
    
    ;; Record vote
    (map-set votes
      { proposal-id: proposal-id, voter: voter }
      {
        vote-type: vote-for,
        voting-shares: voter-shares,
        vote-block: stacks-block-height
      }
    )
    
    ;; Update proposal vote counts
    (map-set proposals
      proposal-id
      (merge proposal
        {
          votes-for: (if vote-for (+ (get votes-for proposal) voter-shares) (get votes-for proposal)),
          votes-against: (if vote-for (get votes-against proposal) (+ (get votes-against proposal) voter-shares)),
          total-voting-shares: (+ (get total-voting-shares proposal) voter-shares)
        }
      )
    )
    
    (ok true)
  )
)

;; Close voting and finalize proposal status
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
      (voting-result (unwrap! (calculate-voting-result proposal-id) err-proposal-not-found))
    )
    ;; Check if voting period has ended
    (asserts! (> stacks-block-height (get voting-end-block proposal)) err-voting-period-active)
    
    ;; Update proposal status
    (map-set proposals
      proposal-id
      (merge proposal
        {
          status: (if (get is-approved voting-result) "approved" "rejected")
        }
      )
    )
    
    ;; Decrease active proposal count
    (var-set active-proposal-count (- (var-get active-proposal-count) u1))
    
    (ok (get is-approved voting-result))
  )
)

;; Execute approved proposal and disburse funds
(define-public (execute-proposal (proposal-id uint) (recipient principal) (notes (string-ascii 200)))
  (let
    (
      (executor tx-sender)
      (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
      (disbursement-amount (get estimated-cost proposal))
    )
    ;; Only fund administrator can execute
    (asserts! (is-eq executor (var-get fund-administrator)) err-owner-only)
    
    ;; Check proposal is approved
    (asserts! (is-eq (get status proposal) "approved") err-proposal-not-approved)
    
    ;; Check not already executed
    (asserts! (not (get executed proposal)) err-proposal-already-executed)
    
    ;; Check sufficient funds
    (asserts! (<= disbursement-amount (var-get total-fund-balance)) err-insufficient-funds)
    
    ;; Transfer funds from contract to recipient
    (try! (as-contract (stx-transfer? disbursement-amount tx-sender recipient)))
    
    ;; Update proposal as executed
    (map-set proposals
      proposal-id
      (merge proposal
        {
          executed: true,
          execution-block: stacks-block-height,
          status: "executed"
        }
      )
    )
    
    ;; Record execution details
    (map-set execution-records
      proposal-id
      {
        executed-by: executor,
        amount-disbursed: disbursement-amount,
        recipient: recipient,
        execution-timestamp: stacks-block-height,
        notes: notes
      }
    )
    
    ;; Update fund balance
    (var-set total-fund-balance (- (var-get total-fund-balance) disbursement-amount))
    
    (ok disbursement-amount)
  )
)

;; Change fund administrator
(define-public (set-fund-administrator (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set fund-administrator new-admin)
    (ok true)
  )
)

;; Emergency withdrawal (only contract owner)
(define-public (emergency-withdraw (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount (var-get total-fund-balance)) err-insufficient-funds)
    
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set total-fund-balance (- (var-get total-fund-balance) amount))
    
    (ok amount)
  )
)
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

