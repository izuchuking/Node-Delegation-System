;; Decentralized Oracle Network Stake Manager
;; A comprehensive staking protocol for oracle node operators supporting operator registration,
;; delegation mechanisms, reward distribution, slashing for misconduct, and reputation tracking.
;; Enables decentralized oracle networks to maintain security through economic incentives.

(define-constant contract-deployer tx-sender)

;; Error codes for authorization and validation failures
(define-constant ERR-UNAUTHORIZED-ACCESS u100)
(define-constant ERR-INSUFFICIENT-FUNDS u101)
(define-constant ERR-INVALID-STAKE-AMOUNT u102)
(define-constant ERR-OPERATOR-NOT-REGISTERED u103)
(define-constant ERR-OPERATOR-ALREADY-REGISTERED u104)
(define-constant ERR-NO-ACTIVE-STAKE u105)
(define-constant ERR-UNSTAKE-PERIOD-NOT-ELAPSED u106)
(define-constant ERR-DELEGATION-ALREADY-EXISTS u107)
(define-constant ERR-DELEGATION-NOT-FOUND u108)
(define-constant ERR-CANNOT-DELEGATE-TO-SELF u109)
(define-constant ERR-OPERATOR-CURRENTLY-SUSPENDED u110)
(define-constant ERR-MINIMUM-STAKE-REQUIRED u111)
(define-constant ERR-SLASHING-COOLDOWN-ACTIVE u112)
(define-constant ERR-REWARD-COMPUTATION-FAILED u113)
(define-constant ERR-COMMISSION-RATE-EXCEEDS-LIMIT u114)
(define-constant ERR-COOLDOWN-NOT-COMPLETE u115)
(define-constant ERR-INVALID-INPUT-DATA u116)

;; Protocol configuration parameters
(define-constant min-operator-stake u100000000)
(define-constant min-delegation-amount u1000000)
(define-constant unstaking-period-blocks u2016)
(define-constant reward-cycle-interval u144)
(define-constant post-slash-cooldown-blocks u1008)
(define-constant maximum-commission-basis-points u5000)
(define-constant calculation-precision-factor u1000000)
(define-constant epoch-length-blocks u1008)
(define-constant max-delegators-per-operator u100)

;; Global protocol state tracking
(define-data-var aggregate-staked-balance uint u0)
(define-data-var registered-operator-count uint u0)
(define-data-var active-delegator-count uint u0)
(define-data-var accumulated-reward-pool uint u0)
(define-data-var current-epoch-number uint u1)
(define-data-var blocks-per-epoch uint u1008)
(define-data-var previous-epoch-end-block uint u0)

;; Core operator registry containing all oracle node operator data
(define-map oracle-operators
  principal
  {
    combined-stake-total: uint,
    operator-self-stake: uint,
    delegations-received: uint,
    commission-percentage: uint,
    operator-status-active: bool,
    currently-suspended: bool,
    suspension-expiry-block: (optional uint),
    operator-reputation-score: uint,
    cumulative-rewards-collected: uint,
    total-slashing-incidents: uint,
    registration-block-height: uint,
    most-recent-activity-block: uint
  }
)

;; Separate map for operator metadata to avoid direct storage of untrusted data
(define-map operator-metadata
  principal
  {
    metadata-hash: (buff 32),
    metadata-block-height: uint
  }
)

;; Participant stake tracking for all network participants
(define-map stake-participants
  principal
  {
    total-staked-balance: uint,
    current-delegation-target: (optional principal),
    pending-unstake-amount: uint,
    unstake-completion-block: (optional uint),
    unclaimed-reward-balance: uint,
    total-rewards-claimed: uint,
    last-reward-claim-block: uint,
    initial-stake-block: uint,
    number-of-delegations: uint
  }
)

;; Individual delegation relationship records
(define-map active-delegations
  {delegator: principal, operator: principal}
  {
    delegated-amount: uint,
    delegation-start-block: uint,
    last-reward-withdrawal-block: uint,
    total-accumulated-rewards: uint,
    delegation-is-active: bool
  }
)

;; Operator-specific delegator lists for efficient lookups
(define-map operator-delegator-registry
  principal
  (list 100 principal)
)

;; Epoch-based reward distribution tracking
(define-map epoch-reward-records
  uint
  {
    epoch-total-rewards: uint,
    rewards-already-distributed: uint,
    participating-operator-count: uint,
    stake-snapshot-at-epoch: uint,
    calculated-reward-per-stake-unit: uint,
    distribution-finalized: bool
  }
)

;; Historical slashing event records
(define-map operator-slashing-history
  {operator: principal, epoch: uint}
  {
    tokens-slashed: uint,
    slashing-justification: (string-ascii 100),
    slash-execution-block: uint,
    impacted-delegator-count: uint,
    supporting-evidence-hash: (buff 32)
  }
)

;; Pending unstake operations queue
(define-map pending-unstake-operations
  {staker: principal, unlock-time: uint}
  {
    unstake-token-amount: uint,
    unstake-operation-type: (string-ascii 20),
    related-operator: (optional principal)
  }
)

;; Operator performance metrics per epoch
(define-map operator-epoch-performance
  {operator: principal, epoch: uint}
  {
    data-submissions-count: uint,
    calculated-uptime-percentage: uint,
    oracle-accuracy-rating: uint,
    average-response-latency: uint,
    submitted-disputes: uint,
    resolved-disputes: uint
  }
)

;; Operator suspension requests queue (admin-only)
(define-map suspension-requests
  principal
  {
    should-suspend: bool,
    duration-blocks: uint,
    request-block-height: uint,
    processed: bool
  }
)

;; Helper function to validate buffer is not all zeros
(define-private (validate-buffer-not-empty (buffer (buff 32)))
  (not (is-eq buffer 0x0000000000000000000000000000000000000000000000000000000000000000))
)

;; Helper function to validate slashing reason
(define-private (validate-slashing-reason (reason (string-ascii 100)))
  (> (len reason) u0)
)

;; Calculate proportional delegation rewards after commission
(define-private (compute-delegator-share (delegator-address principal) (operator-address principal))
  (match (map-get? active-delegations {delegator: delegator-address, operator: operator-address})
    delegation-record 
      (match (map-get? oracle-operators operator-address)
        operator-data
          (let (
            (delegator-stake (get delegated-amount delegation-record))
            (operator-total-stake (get combined-stake-total operator-data))
            (operator-commission (get commission-percentage operator-data))
            (active-epoch (var-get current-epoch-number))
          )
            (let (
              (proportional-rewards (/ (* delegator-stake u1000) operator-total-stake))
              (commission-deduction (/ (* proportional-rewards operator-commission) u10000))
              (final-delegator-rewards (- proportional-rewards commission-deduction))
            )
              final-delegator-rewards
            )
          )
        u0
      )
    u0
  )
)

;; Adjust operator reputation based on performance metrics
(define-private (adjust-operator-reputation (operator-address principal) (performance-rating uint))
  (match (map-get? oracle-operators operator-address)
    operator-data
      (let (
        (existing-reputation (get operator-reputation-score operator-data))
        (updated-reputation (/ (+ (* existing-reputation u9) performance-rating) u10))
      )
        (map-set oracle-operators operator-address 
          (merge operator-data {operator-reputation-score: updated-reputation}))
        (ok updated-reputation)
      )
    (err ERR-OPERATOR-NOT-REGISTERED)
  )
)

;; Verify operator meets minimum operational requirements
(define-private (check-operator-eligibility (operator-address principal))
  (match (map-get? oracle-operators operator-address)
    operator-data
      (and 
        (>= (get combined-stake-total operator-data) min-operator-stake)
        (get operator-status-active operator-data)
        (not (get currently-suspended operator-data))
      )
    false
  )
)

;; Query operator registration details
(define-read-only (fetch-operator-details (operator-address principal))
  (map-get? oracle-operators operator-address)
)

;; Query operator metadata
(define-read-only (fetch-operator-metadata (operator-address principal))
  (map-get? operator-metadata operator-address)
)

;; Query participant stake information
(define-read-only (fetch-participant-info (participant-address principal))
  (map-get? stake-participants participant-address)
)

;; Query specific delegation relationship
(define-read-only (fetch-delegation-details (delegator-address principal) (operator-address principal))
  (map-get? active-delegations {delegator: delegator-address, operator: operator-address})
)

;; Retrieve all delegators for a specific operator
(define-read-only (fetch-operator-delegator-list (operator-address principal))
  (default-to (list) (map-get? operator-delegator-registry operator-address))
)

;; Calculate pending unclaimed rewards for participant
(define-read-only (calculate-pending-rewards (participant-address principal))
  (match (fetch-participant-info participant-address)
    participant-data
      (match (get current-delegation-target participant-data)
        target-operator (compute-delegator-share participant-address target-operator)
        u0
      )
    u0
  )
)

;; Query operator performance for specific epoch
(define-read-only (fetch-performance-metrics (operator-address principal) (epoch-id uint))
  (map-get? operator-epoch-performance {operator: operator-address, epoch: epoch-id})
)

;; Retrieve comprehensive protocol statistics
(define-read-only (fetch-protocol-statistics)
  {
    aggregate-staked-balance: (var-get aggregate-staked-balance),
    registered-operator-count: (var-get registered-operator-count),
    active-delegator-count: (var-get active-delegator-count),
    accumulated-reward-pool: (var-get accumulated-reward-pool),
    current-epoch-number: (var-get current-epoch-number),
    blocks-per-epoch: (var-get blocks-per-epoch)
  }
)

;; Initialize new oracle operator registration
(define-public (register-as-oracle-operator 
    (initial-stake-amount uint)
    (operator-commission uint)
    (metadata-hash (optional (buff 32))))
  (let (
    (registration-block stacks-block-height)
  )
    (begin
      (asserts! (>= initial-stake-amount min-operator-stake) (err ERR-MINIMUM-STAKE-REQUIRED))
      (asserts! (<= operator-commission maximum-commission-basis-points) (err ERR-COMMISSION-RATE-EXCEEDS-LIMIT))
      (asserts! (is-none (fetch-operator-details tx-sender)) (err ERR-OPERATOR-ALREADY-REGISTERED))
      
      ;; Validate and store metadata separately if provided
      (match metadata-hash
        hash (begin
          (asserts! (validate-buffer-not-empty hash) (err ERR-INVALID-INPUT-DATA))
          (map-set operator-metadata tx-sender {
            metadata-hash: hash,
            metadata-block-height: registration-block
          })
        )
        true
      )
      
      (try! (stx-transfer? initial-stake-amount tx-sender (as-contract tx-sender)))
      
      (map-set oracle-operators tx-sender {
        combined-stake-total: initial-stake-amount,
        operator-self-stake: initial-stake-amount,
        delegations-received: u0,
        commission-percentage: operator-commission,
        operator-status-active: true,
        currently-suspended: false,
        suspension-expiry-block: none,
        operator-reputation-score: u100,
        cumulative-rewards-collected: u0,
        total-slashing-incidents: u0,
        registration-block-height: registration-block,
        most-recent-activity-block: registration-block
      })
      
      (var-set aggregate-staked-balance (+ (var-get aggregate-staked-balance) initial-stake-amount))
      (var-set registered-operator-count (+ (var-get registered-operator-count) u1))
      
      (ok tx-sender)
    )
  )
)

;; Increase operator's self-staked balance
(define-public (increase-operator-stake (additional-stake uint))
  (let (
    (operator-record (unwrap! (fetch-operator-details tx-sender) (err ERR-OPERATOR-NOT-REGISTERED)))
  )
    (begin
      (asserts! (> additional-stake u0) (err ERR-INVALID-STAKE-AMOUNT))
      (asserts! (not (get currently-suspended operator-record)) (err ERR-OPERATOR-CURRENTLY-SUSPENDED))
      
      (try! (stx-transfer? additional-stake tx-sender (as-contract tx-sender)))
      
      (map-set oracle-operators tx-sender 
        (merge operator-record {
          combined-stake-total: (+ (get combined-stake-total operator-record) additional-stake),
          operator-self-stake: (+ (get operator-self-stake operator-record) additional-stake)
        }))
      
      (var-set aggregate-staked-balance (+ (var-get aggregate-staked-balance) additional-stake))
      
      (ok additional-stake)
    )
  )
)

;; Create or increase delegation to operator
(define-public (delegate-to-operator (target-operator principal) (delegation-amount uint))
  (let (
    (operator-record (unwrap! (fetch-operator-details target-operator) (err ERR-OPERATOR-NOT-REGISTERED)))
    (existing-delegation (map-get? active-delegations {delegator: tx-sender, operator: target-operator}))
    (participant-record (default-to 
      {total-staked-balance: u0, current-delegation-target: none, pending-unstake-amount: u0, unstake-completion-block: none,
       unclaimed-reward-balance: u0, total-rewards-claimed: u0, last-reward-claim-block: u0, initial-stake-block: u0, number-of-delegations: u0}
      (fetch-participant-info tx-sender)))
    (delegation-block stacks-block-height)
    (current-delegator-list (default-to (list) (map-get? operator-delegator-registry target-operator)))
  )
    (begin
      (asserts! (not (is-eq tx-sender target-operator)) (err ERR-CANNOT-DELEGATE-TO-SELF))
      (asserts! (>= delegation-amount min-delegation-amount) (err ERR-INVALID-STAKE-AMOUNT))
      (asserts! (check-operator-eligibility target-operator) (err ERR-OPERATOR-CURRENTLY-SUSPENDED))
      
      (try! (stx-transfer? delegation-amount tx-sender (as-contract tx-sender)))
      
      (match existing-delegation
        delegation-data 
          (map-set active-delegations {delegator: tx-sender, operator: target-operator}
            (merge delegation-data {
              delegated-amount: (+ (get delegated-amount delegation-data) delegation-amount),
              last-reward-withdrawal-block: delegation-block
            }))
        (begin
          (map-set active-delegations {delegator: tx-sender, operator: target-operator} {
            delegated-amount: delegation-amount,
            delegation-start-block: delegation-block,
            last-reward-withdrawal-block: delegation-block,
            total-accumulated-rewards: u0,
            delegation-is-active: true
          })
          
          (map-set operator-delegator-registry target-operator 
            (unwrap! (as-max-len? (append current-delegator-list tx-sender) u100) (err ERR-INVALID-STAKE-AMOUNT)))
        )
      )
      
      (map-set stake-participants tx-sender 
        (merge participant-record {
          total-staked-balance: (+ (get total-staked-balance participant-record) delegation-amount),
          current-delegation-target: (some target-operator),
          initial-stake-block: delegation-block,
          number-of-delegations: (+ (get number-of-delegations participant-record) u1)
        }))
      
      (map-set oracle-operators target-operator 
        (merge operator-record {
          combined-stake-total: (+ (get combined-stake-total operator-record) delegation-amount),
          delegations-received: (+ (get delegations-received operator-record) delegation-amount)
        }))
      
      (var-set aggregate-staked-balance (+ (var-get aggregate-staked-balance) delegation-amount))
      (if (is-eq (get number-of-delegations participant-record) u0)
        (var-set active-delegator-count (+ (var-get active-delegator-count) u1))
        true
      )
      
      (ok delegation-amount)
    )
  )
)

;; Begin unstaking process with mandatory waiting period
(define-public (begin-unstake-withdrawal (withdrawal-amount uint) (from-operator-delegation (optional principal)))
  (let (
    (participant-record (unwrap! (fetch-participant-info tx-sender) (err ERR-NO-ACTIVE-STAKE)))
    (withdrawal-initiation-block stacks-block-height)
    (completion-block (+ withdrawal-initiation-block unstaking-period-blocks))
  )
    (begin
      (asserts! (> withdrawal-amount u0) (err ERR-INVALID-STAKE-AMOUNT))
      (asserts! (<= withdrawal-amount (get total-staked-balance participant-record)) (err ERR-INSUFFICIENT-FUNDS))
      
      (match from-operator-delegation
        target-operator 
          (let (
            (delegation-data (unwrap! (fetch-delegation-details tx-sender target-operator) (err ERR-DELEGATION-NOT-FOUND)))
            (operator-record (unwrap! (fetch-operator-details target-operator) (err ERR-OPERATOR-NOT-REGISTERED)))
          )
            (begin
              (asserts! (<= withdrawal-amount (get delegated-amount delegation-data)) (err ERR-INSUFFICIENT-FUNDS))
              
              (let ((remaining-delegation (- (get delegated-amount delegation-data) withdrawal-amount)))
                (if (is-eq remaining-delegation u0)
                  (map-set active-delegations {delegator: tx-sender, operator: target-operator}
                    (merge delegation-data {delegation-is-active: false}))
                  (map-set active-delegations {delegator: tx-sender, operator: target-operator}
                    (merge delegation-data {delegated-amount: remaining-delegation}))
                )
              )
              
              (map-set oracle-operators target-operator 
                (merge operator-record {
                  combined-stake-total: (- (get combined-stake-total operator-record) withdrawal-amount),
                  delegations-received: (- (get delegations-received operator-record) withdrawal-amount)
                }))
            )
          )
        (let (
          (operator-record (unwrap! (fetch-operator-details tx-sender) (err ERR-OPERATOR-NOT-REGISTERED)))
        )
          (begin
            (asserts! (<= withdrawal-amount (get operator-self-stake operator-record)) (err ERR-INSUFFICIENT-FUNDS))
            
            (asserts! (>= (- (get operator-self-stake operator-record) withdrawal-amount) min-operator-stake) 
                     (err ERR-MINIMUM-STAKE-REQUIRED))
            
            (map-set oracle-operators tx-sender 
              (merge operator-record {
                combined-stake-total: (- (get combined-stake-total operator-record) withdrawal-amount),
                operator-self-stake: (- (get operator-self-stake operator-record) withdrawal-amount)
              }))
          )
        )
      )
      
      (map-set stake-participants tx-sender 
        (merge participant-record {
          total-staked-balance: (- (get total-staked-balance participant-record) withdrawal-amount),
          pending-unstake-amount: (+ (get pending-unstake-amount participant-record) withdrawal-amount),
          unstake-completion-block: (some completion-block)
        }))
      
      (map-set pending-unstake-operations {staker: tx-sender, unlock-time: completion-block} {
        unstake-token-amount: withdrawal-amount,
        unstake-operation-type: (if (is-some from-operator-delegation) "delegation" "stake"),
        related-operator: from-operator-delegation
      })
      
      (var-set aggregate-staked-balance (- (var-get aggregate-staked-balance) withdrawal-amount))
      
      (ok completion-block)
    )
  )
)

;; Finalize unstaking and withdraw tokens
(define-public (finalize-unstake-withdrawal)
  (let (
    (participant-record (unwrap! (fetch-participant-info tx-sender) (err ERR-NO-ACTIVE-STAKE)))
    (finalization-block stacks-block-height)
    (required-completion-block (unwrap! (get unstake-completion-block participant-record) (err ERR-UNSTAKE-PERIOD-NOT-ELAPSED)))
  )
    (begin
      (asserts! (>= finalization-block required-completion-block) (err ERR-UNSTAKE-PERIOD-NOT-ELAPSED))
      
      (let ((withdrawal-amount (get pending-unstake-amount participant-record)))
        (try! (as-contract (stx-transfer? withdrawal-amount tx-sender tx-sender)))
        
        (map-set stake-participants tx-sender 
          (merge participant-record {
            pending-unstake-amount: u0,
            unstake-completion-block: none
          }))
        
        (map-delete pending-unstake-operations {staker: tx-sender, unlock-time: required-completion-block})
        
        (ok withdrawal-amount)
      )
    )
  )
)

;; Withdraw accumulated rewards
(define-public (withdraw-earned-rewards (from-operator-address (optional principal)))
  (let (
    (reward-claim-block stacks-block-height)
  )
    (match from-operator-address
      operator-addr
        (let (
          (delegation-data (unwrap! (fetch-delegation-details tx-sender operator-addr) (err ERR-DELEGATION-NOT-FOUND)))
          (calculated-rewards (compute-delegator-share tx-sender operator-addr))
        )
          (if (> calculated-rewards u0)
            (begin
              (try! (as-contract (stx-transfer? calculated-rewards tx-sender tx-sender)))
              
              (map-set active-delegations {delegator: tx-sender, operator: operator-addr}
                (merge delegation-data {
                  last-reward-withdrawal-block: reward-claim-block,
                  total-accumulated-rewards: (+ (get total-accumulated-rewards delegation-data) calculated-rewards)
                }))
              
              (ok calculated-rewards)
            )
            (ok u0)
          )
        )
      (let (
        (operator-record (unwrap! (fetch-operator-details tx-sender) (err ERR-OPERATOR-NOT-REGISTERED)))
        (operator-reward-share (/ (get combined-stake-total operator-record) u1000))
      )
        (if (> operator-reward-share u0)
          (begin
            (try! (as-contract (stx-transfer? operator-reward-share tx-sender tx-sender)))
            
            (map-set oracle-operators tx-sender 
              (merge operator-record {
                cumulative-rewards-collected: (+ (get cumulative-rewards-collected operator-record) operator-reward-share),
                most-recent-activity-block: reward-claim-block
              }))
            
            (ok operator-reward-share)
          )
          (ok u0)
        )
      )
    )
  )
)

;; Modify operator commission rate
(define-public (modify-operator-commission (updated-commission-rate uint))
  (let (
    (operator-record (unwrap! (fetch-operator-details tx-sender) (err ERR-OPERATOR-NOT-REGISTERED)))
  )
    (begin
      (asserts! (<= updated-commission-rate maximum-commission-basis-points) (err ERR-COMMISSION-RATE-EXCEEDS-LIMIT))
      (asserts! (not (get currently-suspended operator-record)) (err ERR-OPERATOR-CURRENTLY-SUSPENDED))
      
      (map-set oracle-operators tx-sender 
        (merge operator-record {commission-percentage: updated-commission-rate}))
      
      (ok updated-commission-rate)
    )
  )
)

;; Penalize operator for protocol violations
(define-public (execute-operator-slashing 
    (operator-address principal) 
    (penalty-amount uint) 
    (violation-reason (string-ascii 100))
    (proof-hash (buff 32)))
  (let (
    (operator-record (unwrap! (fetch-operator-details operator-address) (err ERR-OPERATOR-NOT-REGISTERED)))
    (active-epoch (var-get current-epoch-number))
    (slash-execution-block stacks-block-height)
  )
    (begin
      (asserts! (is-eq tx-sender contract-deployer) (err ERR-UNAUTHORIZED-ACCESS))
      (asserts! (<= penalty-amount (get combined-stake-total operator-record)) (err ERR-INVALID-STAKE-AMOUNT))
      
      ;; Validate input parameters
      (asserts! (validate-slashing-reason violation-reason) (err ERR-INVALID-INPUT-DATA))
      (asserts! (validate-buffer-not-empty proof-hash) (err ERR-INVALID-INPUT-DATA))
      
      (map-set operator-slashing-history {operator: operator-address, epoch: active-epoch} {
        tokens-slashed: penalty-amount,
        slashing-justification: violation-reason,
        slash-execution-block: slash-execution-block,
        impacted-delegator-count: (len (fetch-operator-delegator-list operator-address)),
        supporting-evidence-hash: proof-hash
      })
      
      (map-set oracle-operators operator-address 
        (merge operator-record {
          combined-stake-total: (- (get combined-stake-total operator-record) penalty-amount),
          currently-suspended: true,
          suspension-expiry-block: (some (+ slash-execution-block post-slash-cooldown-blocks)),
          total-slashing-incidents: (+ (get total-slashing-incidents operator-record) u1),
          operator-reputation-score: (/ (get operator-reputation-score operator-record) u2)
        }))
      
      (var-set aggregate-staked-balance (- (var-get aggregate-staked-balance) penalty-amount))
      
      (var-set accumulated-reward-pool (+ (var-get accumulated-reward-pool) penalty-amount))
      
      (ok penalty-amount)
    )
  )
)

;; Allocate rewards for epoch distribution
(define-public (allocate-epoch-rewards (reward-allocation uint))
  (let (
    (active-epoch (var-get current-epoch-number))
    (allocation-block stacks-block-height)
    (current-stake-snapshot (var-get aggregate-staked-balance))
  )
    (begin
      (asserts! (is-eq tx-sender contract-deployer) (err ERR-UNAUTHORIZED-ACCESS))
      (asserts! (> reward-allocation u0) (err ERR-INVALID-STAKE-AMOUNT))
      
      (try! (stx-transfer? reward-allocation tx-sender (as-contract tx-sender)))
      
      (map-set epoch-reward-records active-epoch {
        epoch-total-rewards: reward-allocation,
        rewards-already-distributed: u0,
        participating-operator-count: (var-get registered-operator-count),
        stake-snapshot-at-epoch: current-stake-snapshot,
        calculated-reward-per-stake-unit: (if (> current-stake-snapshot u0) 
                          (/ (* reward-allocation calculation-precision-factor) current-stake-snapshot) 
                          u0),
        distribution-finalized: false
      })
      
      (var-set accumulated-reward-pool (+ (var-get accumulated-reward-pool) reward-allocation))
      
      (var-set current-epoch-number (+ active-epoch u1))
      (var-set previous-epoch-end-block allocation-block)
      
      (ok active-epoch)
    )
  )
)

;; Request operator suspension (admin creates request, separate function processes)
(define-public (request-operator-suspension (operator-address principal) (suspend-operator bool) (suspension-duration-blocks uint))
  (let (
    (validated-duration (if (and (> suspension-duration-blocks u0) (<= suspension-duration-blocks u100000))
                          suspension-duration-blocks
                          post-slash-cooldown-blocks))
  )
    (begin
      (asserts! (is-eq tx-sender contract-deployer) (err ERR-UNAUTHORIZED-ACCESS))
      (asserts! (is-some (fetch-operator-details operator-address)) (err ERR-OPERATOR-NOT-REGISTERED))
      
      (map-set suspension-requests operator-address {
        should-suspend: suspend-operator,
        duration-blocks: validated-duration,
        request-block-height: stacks-block-height,
        processed: false
      })
      
      (ok true)
    )
  )
)

;; Process suspension request (operator calls this on themselves based on admin request)
(define-public (process-suspension-request)
  (let (
    (suspension-data (unwrap! (map-get? suspension-requests tx-sender) (err ERR-UNAUTHORIZED-ACCESS)))
    (operator-record (unwrap! (fetch-operator-details tx-sender) (err ERR-OPERATOR-NOT-REGISTERED)))
  )
    (begin
      (asserts! (not (get processed suspension-data)) (err ERR-UNAUTHORIZED-ACCESS))
      
      (let (
        (should-suspend (get should-suspend suspension-data))
        (duration (get duration-blocks suspension-data))
        (request-block (get request-block-height suspension-data))
        (new-expiry (if should-suspend
                      (some (+ stacks-block-height duration))
                      none))
      )
        (map-set oracle-operators tx-sender 
          (merge operator-record {
            currently-suspended: should-suspend,
            suspension-expiry-block: new-expiry
          }))
        
        (map-set suspension-requests tx-sender 
          (merge suspension-data {processed: true}))
        
        (ok should-suspend)
      )
    )
  )
)

;; Retrieve complete contract state
(define-read-only (fetch-complete-contract-status)
  {
    aggregate-staked-balance: (var-get aggregate-staked-balance),
    registered-operator-count: (var-get registered-operator-count),
    active-delegator-count: (var-get active-delegator-count),
    accumulated-reward-pool: (var-get accumulated-reward-pool),
    current-epoch-number: (var-get current-epoch-number),
    contract-balance: (stx-get-balance (as-contract tx-sender))
  }
)