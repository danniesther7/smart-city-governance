;; Smart City Governance Portal
;; A blockchain-based system for transparent municipal governance
;; Enables citizens to propose, vote on, and track city projects

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-registered (err u101))
(define-constant err-already-registered (err u102))
(define-constant err-invalid-proposal (err u103))
(define-constant err-voting-not-active (err u104))
(define-constant err-already-voted (err u105))
(define-constant err-insufficient-funds (err u106))
(define-constant err-proposal-not-approved (err u107))
(define-constant err-invalid-status-transition (err u108))
(define-constant err-unauthorized (err u109))
(define-constant err-quorum-not-met (err u110))
(define-constant err-invalid-category (err u111))
(define-constant err-budget-exceeded (err u112))

;; Proposal status codes
(define-constant status-draft u0)
(define-constant status-active u1)
(define-constant status-approved u2)
(define-constant status-rejected u3)
(define-constant status-funded u4)
(define-constant status-in-progress u5)
(define-constant status-completed u6)
(define-constant status-cancelled u7)

;; Category codes
(define-constant category-infrastructure u1)
(define-constant category-parks u2)
(define-constant category-transportation u3)
(define-constant category-public-safety u4)
(define-constant category-education u5)
(define-constant category-environment u6)
(define-constant category-technology u7)
(define-constant category-health u8)

;; Configuration
(define-constant min-quorum-percentage u20)
(define-constant voting-period-blocks u1440) ;; Approximately 10 days
(define-constant min-reputation-to-propose u10)

;; Data Variables
(define-data-var total-citizens uint u0)
(define-data-var total-proposals uint u0)
(define-data-var treasury-balance uint u0)
(define-data-var emergency-mode bool false)
(define-data-var proposal-submission-fee uint u100)

;; Data Maps

;; Citizen registry with verification status and reputation
(define-map citizens
  principal
  {
    registered-at: uint,
    verified: bool,
    reputation: uint,
    proposals-submitted: uint,
    votes-cast: uint,
    active: bool
  }
)

;; Municipal proposals submitted by citizens
(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    category: uint,
    budget-required: uint,
    estimated-duration: uint,
    status: uint,
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    created-at: uint,
    voting-starts: uint,
    voting-ends: uint,
    funded-amount: uint,
    progress-percentage: uint
  }
)

;; Track individual votes to prevent double voting
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote-value: bool, voted-at: uint }
)

;; Project milestones for tracking implementation progress
(define-map project-milestones
  { proposal-id: uint, milestone-id: uint }
  {
    description: (string-ascii 200),
    completed: bool,
    completed-at: uint,
    verified-by: (optional principal)
  }
)

;; Track proposal funding allocations
(define-map funding-allocations
  uint
  {
    allocated-amount: uint,
    disbursed-amount: uint,
    allocation-date: uint,
    completion-bonus: uint
  }
)

;; Citizen delegation for voting power
(define-map delegations
  { delegator: principal, proposal-id: uint }
  { delegate: principal, active: bool }
)

;; Read-only functions

;; Check if a principal is a registered citizen
(define-read-only (is-registered (citizen principal))
  (is-some (map-get? citizens citizen))
)

;; Get citizen details
(define-read-only (get-citizen-info (citizen principal))
  (map-get? citizens citizen)
)

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Get vote record for a specific proposal and voter
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Check if voting is currently active for a proposal
(define-read-only (is-voting-active (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal
    (and
      (is-eq (get status proposal) status-active)
      (>= stacks-block-height (get voting-starts proposal))
      (<= stacks-block-height (get voting-ends proposal))
    )
    false
  )
)

;; Calculate if quorum is met for a proposal
(define-read-only (is-quorum-met (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) false))
      (required-votes (/ (* (var-get total-citizens) min-quorum-percentage) u100))
    )
    (>= (get total-votes proposal) required-votes)
  )
)

;; Get total number of citizens
(define-read-only (get-total-citizens)
  (var-get total-citizens)
)

;; Get total number of proposals
(define-read-only (get-total-proposals)
  (var-get total-proposals)
)

;; Get treasury balance
(define-read-only (get-treasury-balance)
  (var-get treasury-balance)
)

;; Get project milestone
(define-read-only (get-milestone (proposal-id uint) (milestone-id uint))
  (map-get? project-milestones { proposal-id: proposal-id, milestone-id: milestone-id })
)

;; Get funding allocation details
(define-read-only (get-funding-allocation (proposal-id uint))
  (map-get? funding-allocations proposal-id)
)

;; Check if citizen has sufficient reputation
(define-read-only (has-sufficient-reputation (citizen principal) (required uint))
  (match (map-get? citizens citizen)
    citizen-data
    (>= (get reputation citizen-data) required)
    false
  )
)

;; Public functions

;; Register as a new citizen in the governance system
(define-public (register-citizen)
  (let
    (
      (caller tx-sender)
    )
    (asserts! (not (is-registered caller)) err-already-registered)
    (map-set citizens
      caller
      {
        registered-at: stacks-block-height,
        verified: true,
        reputation: u50,
        proposals-submitted: u0,
        votes-cast: u0,
        active: true
      }
    )
    (var-set total-citizens (+ (var-get total-citizens) u1))
    (ok true)
  )
)

;; Submit a new municipal proposal
(define-public (submit-proposal
    (title (string-ascii 100))
    (description (string-ascii 500))
    (category uint)
    (budget-required uint)
    (estimated-duration uint)
  )
  (let
    (
      (caller tx-sender)
      (proposal-id (+ (var-get total-proposals) u1))
      (citizen-data (unwrap! (map-get? citizens caller) err-not-registered))
    )
    (asserts! (get active citizen-data) err-unauthorized)
    (asserts! (>= (get reputation citizen-data) min-reputation-to-propose) err-unauthorized)
    (asserts! (and (>= category u1) (<= category u8)) err-invalid-category)
    (asserts! (> budget-required u0) err-invalid-proposal)
    
    ;; Create the proposal
    (map-set proposals
      proposal-id
      {
        proposer: caller,
        title: title,
        description: description,
        category: category,
        budget-required: budget-required,
        estimated-duration: estimated-duration,
        status: status-draft,
        votes-for: u0,
        votes-against: u0,
        total-votes: u0,
        created-at: stacks-block-height,
        voting-starts: u0,
        voting-ends: u0,
        funded-amount: u0,
        progress-percentage: u0
      }
    )
    
    ;; Update citizen statistics
    (map-set citizens
      caller
      (merge citizen-data { 
        proposals-submitted: (+ (get proposals-submitted citizen-data) u1),
        reputation: (+ (get reputation citizen-data) u5)
      })
    )
    
    (var-set total-proposals proposal-id)
    (ok proposal-id)
  )
)

;; Activate a proposal for voting
(define-public (activate-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-invalid-proposal))
      (caller tx-sender)
    )
    (asserts! (or (is-eq caller contract-owner) (is-eq caller (get proposer proposal))) err-unauthorized)
    (asserts! (is-eq (get status proposal) status-draft) err-invalid-status-transition)
    
    (map-set proposals
      proposal-id
      (merge proposal {
        status: status-active,
        voting-starts: stacks-block-height,
        voting-ends: (+ stacks-block-height voting-period-blocks)
      })
    )
    (ok true)
  )
)

;; Cast a vote on an active proposal
(define-public (cast-vote (proposal-id uint) (vote-for bool))
  (let
    (
      (caller tx-sender)
      (proposal (unwrap! (map-get? proposals proposal-id) err-invalid-proposal))
      (citizen-data (unwrap! (map-get? citizens caller) err-not-registered))
    )
    (asserts! (get active citizen-data) err-unauthorized)
    (asserts! (get verified citizen-data) err-unauthorized)
    (asserts! (is-voting-active proposal-id) err-voting-not-active)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: caller })) err-already-voted)
    
    ;; Record the vote
    (map-set votes
      { proposal-id: proposal-id, voter: caller }
      { vote-value: vote-for, voted-at: stacks-block-height }
    )
    
    ;; Update proposal vote counts
    (map-set proposals
      proposal-id
      (merge proposal {
        votes-for: (if vote-for (+ (get votes-for proposal) u1) (get votes-for proposal)),
        votes-against: (if vote-for (get votes-against proposal) (+ (get votes-against proposal) u1)),
        total-votes: (+ (get total-votes proposal) u1)
      })
    )
    
    ;; Update citizen reputation and statistics
    (map-set citizens
      caller
      (merge citizen-data {
        votes-cast: (+ (get votes-cast citizen-data) u1),
        reputation: (+ (get reputation citizen-data) u2)
      })
    )
    
    (ok true)
  )
)

;; Finalize voting and determine proposal outcome
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-invalid-proposal))
      (caller tx-sender)
    )
    (asserts! (is-eq (get status proposal) status-active) err-invalid-status-transition)
    (asserts! (> stacks-block-height (get voting-ends proposal)) err-voting-not-active)
    (asserts! (is-quorum-met proposal-id) err-quorum-not-met)
    
    (let
      (
        (approved (> (get votes-for proposal) (get votes-against proposal)))
        (new-status (if approved status-approved status-rejected))
      )
      (map-set proposals
        proposal-id
        (merge proposal { status: new-status })
      )
      
      ;; Award reputation to proposer if approved
      (if approved
        (let
          (
            (proposer-data (unwrap! (map-get? citizens (get proposer proposal)) err-not-registered))
          )
          (map-set citizens
            (get proposer proposal)
            (merge proposer-data { reputation: (+ (get reputation proposer-data) u20) })
          )
          (ok true)
        )
        (ok true)
      )
    )
  )
)

;; Allocate funds to an approved proposal
(define-public (allocate-funds (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-invalid-proposal))
      (caller tx-sender)
    )
    (asserts! (is-eq caller contract-owner) err-owner-only)
    (asserts! (is-eq (get status proposal) status-approved) err-proposal-not-approved)
    (asserts! (>= (var-get treasury-balance) (get budget-required proposal)) err-insufficient-funds)
    
    ;; Update treasury
    (var-set treasury-balance (- (var-get treasury-balance) (get budget-required proposal)))
    
    ;; Record funding allocation
    (map-set funding-allocations
      proposal-id
      {
        allocated-amount: (get budget-required proposal),
        disbursed-amount: u0,
        allocation-date: stacks-block-height,
        completion-bonus: (/ (get budget-required proposal) u10)
      }
    )
    
    ;; Update proposal status
    (map-set proposals
      proposal-id
      (merge proposal {
        status: status-funded,
        funded-amount: (get budget-required proposal)
      })
    )
    
    (ok true)
  )
)

;; Start project implementation
(define-public (start-project (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-invalid-proposal))
      (caller tx-sender)
    )
    (asserts! (or (is-eq caller contract-owner) (is-eq caller (get proposer proposal))) err-unauthorized)
    (asserts! (is-eq (get status proposal) status-funded) err-invalid-status-transition)
    
    (map-set proposals
      proposal-id
      (merge proposal { status: status-in-progress })
    )
    (ok true)
  )
)

;; Update project progress percentage
(define-public (update-progress (proposal-id uint) (progress uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-invalid-proposal))
      (caller tx-sender)
    )
    (asserts! (or (is-eq caller contract-owner) (is-eq caller (get proposer proposal))) err-unauthorized)
    (asserts! (is-eq (get status proposal) status-in-progress) err-invalid-status-transition)
    (asserts! (<= progress u100) err-invalid-proposal)
    
    (map-set proposals
      proposal-id
      (merge proposal { progress-percentage: progress })
    )
    (ok true)
  )
)

;; Mark project as completed
(define-public (complete-project (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-invalid-proposal))
      (caller tx-sender)
    )
    (asserts! (is-eq caller contract-owner) err-owner-only)
    (asserts! (is-eq (get status proposal) status-in-progress) err-invalid-status-transition)
    (asserts! (is-eq (get progress-percentage proposal) u100) err-invalid-status-transition)
    
    (map-set proposals
      proposal-id
      (merge proposal { status: status-completed })
    )
    
    ;; Award completion reputation bonus to proposer
    (let
      (
        (proposer-data (unwrap! (map-get? citizens (get proposer proposal)) err-not-registered))
      )
      (map-set citizens
        (get proposer proposal)
        (merge proposer-data { reputation: (+ (get reputation proposer-data) u50) })
      )
    )
    
    (ok true)
  )
)

;; Add funds to treasury
(define-public (deposit-to-treasury (amount uint))
  (begin
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    (ok true)
  )
)

;; Cancel a proposal (by owner or proposer)
(define-public (cancel-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-invalid-proposal))
      (caller tx-sender)
    )
    (asserts! (or (is-eq caller contract-owner) (is-eq caller (get proposer proposal))) err-unauthorized)
    (asserts! (or 
      (is-eq (get status proposal) status-draft)
      (is-eq (get status proposal) status-active)
    ) err-invalid-status-transition)
    
    (map-set proposals
      proposal-id
      (merge proposal { status: status-cancelled })
    )
    (ok true)
  )
)

;; Update citizen verification status (admin only)
(define-public (verify-citizen (citizen principal) (verified bool))
  (let
    (
      (caller tx-sender)
      (citizen-data (unwrap! (map-get? citizens citizen) err-not-registered))
    )
    (asserts! (is-eq caller contract-owner) err-owner-only)
    
    (map-set citizens
      citizen
      (merge citizen-data { verified: verified })
    )
    (ok true)
  )
)

;; Award reputation points to a citizen (admin function for special contributions)
(define-public (award-reputation (citizen principal) (points uint))
  (let
    (
      (caller tx-sender)
      (citizen-data (unwrap! (map-get? citizens citizen) err-not-registered))
    )
    (asserts! (is-eq caller contract-owner) err-owner-only)
    
    (map-set citizens
      citizen
      (merge citizen-data { reputation: (+ (get reputation citizen-data) points) })
    )
    (ok true)
  )
)

;; Emergency pause functionality
(define-public (toggle-emergency-mode)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set emergency-mode (not (var-get emergency-mode)))
    (ok true)
  )
)

;; title: governance-portal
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

