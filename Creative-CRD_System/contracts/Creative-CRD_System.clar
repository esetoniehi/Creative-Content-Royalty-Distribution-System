;; Creative Content Royalty Distribution System
;; A smart contract for managing and distributing royalties to content creators and stakeholders

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_PERCENTAGE (err u102))
(define-constant ERR_ALREADY_EXISTS (err u103))
(define-constant ERR_INSUFFICIENT_FUNDS (err u104))
(define-constant ERR_INVALID_STAKEHOLDER (err u105))
(define-constant ERR_CONTENT_NOT_ACTIVE (err u106))

;; Data Variables
(define-data-var contract-owner principal CONTRACT_OWNER)
(define-data-var next-content-id uint u1)
(define-data-var current-timestamp uint u0)
(define-data-var next-tx-id uint u1)

;; Data Maps
;; Content registry with metadata
(define-map content-registry
    { content-id: uint }
    {
        creator: principal,
        title: (string-ascii 256),
        description: (string-ascii 512),
        content-hash: (string-ascii 64),
        total-royalty-percentage: uint,
        is-active: bool,
        created-at: uint
    }
)
;; Stakeholder royalties for each content
(define-map content-stakeholders
    { content-id: uint, stakeholder: principal }
    {
        role: (string-ascii 32),
        royalty-percentage: uint,
        total-earned: uint
    }
)

;; Content earnings tracking
(define-map content-earnings
    { content-id: uint }
    {
        total-revenue: uint,
        total-distributed: uint,
        pending-distribution: uint
    }
)

;; User balances for withdrawal
(define-map user-balances
    { user: principal }
    { balance: uint }
)

;; Revenue transactions log
(define-map revenue-transactions
    { content-id: uint, tx-id: uint }
    {
        amount: uint,
        payer: principal,
        timestamp: uint,
        distributed: bool
    }
)

;; Private functions (defined before use)
(define-private (is-contract-owner (user principal))
    (is-eq user (var-get contract-owner))
)

(define-private (is-content-creator (content-id uint) (user principal))
    (match (map-get? content-registry { content-id: content-id })
        content-data (is-eq (get creator content-data) user)
        false
    )
)

(define-private (calculate-royalty-amount (amount uint) (percentage uint))
    (/ (* amount percentage) u10000) ;; Using basis points (10000 = 100%)
)

(define-private (add-to-user-balance (user principal) (amount uint))
    (let ((current-balance (get-user-balance user)))
        (map-set user-balances
            { user: user }
            { balance: (+ current-balance amount) }
        )
    )
)

(define-private (get-next-timestamp)
    (let ((current (var-get current-timestamp)))
        (var-set current-timestamp (+ current u1))
        (+ current u1)
    )
)

(define-private (distribute-to-stakeholders (content-id uint) (total-amount uint))
    (let ((content-data (unwrap! (map-get? content-registry { content-id: content-id }) ERR_NOT_FOUND)))
        ;; This is a simplified version - in a full implementation, you'd iterate through all stakeholders
        ;; For now, let's assume the creator gets any undistributed amount
        (add-to-user-balance (get creator content-data) total-amount)
        (ok true)
    )
)

;; Read-only functions
(define-read-only (get-contract-owner)
    (var-get contract-owner)
)

(define-read-only (get-content-info (content-id uint))
    (map-get? content-registry { content-id: content-id })
)

(define-read-only (get-content-stakeholder (content-id uint) (stakeholder principal))
    (map-get? content-stakeholders { content-id: content-id, stakeholder: stakeholder })
)

(define-read-only (get-content-earnings (content-id uint))
    (map-get? content-earnings { content-id: content-id })
)

(define-read-only (get-user-balance (user principal))
    (default-to u0 (get balance (map-get? user-balances { user: user })))
)

(define-read-only (get-revenue-transaction (content-id uint) (tx-id uint))
    (map-get? revenue-transactions { content-id: content-id, tx-id: tx-id })
)

(define-read-only (get-current-timestamp)
    (var-get current-timestamp)
)

(define-read-only (get-next-content-id)
    (var-get next-content-id)
)

;; Public functions

;; Manual timestamp increment (for testing/demo purposes)
(define-public (increment-timestamp)
    (begin
        (var-set current-timestamp (+ (var-get current-timestamp) u1))
        (ok (var-get current-timestamp))
    )
)

;; Register new content
(define-public (register-content 
    (title (string-ascii 256))
    (description (string-ascii 512))
    (content-hash (string-ascii 64)))
    (let ((content-id (var-get next-content-id)))
        (asserts! (is-none (map-get? content-registry { content-id: content-id })) ERR_ALREADY_EXISTS)
        
        ;; Register content
        (map-set content-registry
            { content-id: content-id }
            {
                creator: tx-sender,
                title: title,
                description: description,
                content-hash: content-hash,
                total-royalty-percentage: u0,
                is-active: true,
                created-at: (get-next-timestamp)
            }
        )
        
        ;; Initialize earnings tracking
        (map-set content-earnings
            { content-id: content-id }
            {
                total-revenue: u0,
                total-distributed: u0,
                pending-distribution: u0
            }
        )
        
        ;; Increment content ID counter
        (var-set next-content-id (+ content-id u1))
        
        (ok content-id)
    )
)

;; Add stakeholder to content
(define-public (add-stakeholder 
    (content-id uint)
    (stakeholder principal)
    (role (string-ascii 32))
    (royalty-percentage uint))
    (let ((content-data (unwrap! (map-get? content-registry { content-id: content-id }) ERR_NOT_FOUND))
          (current-total (get total-royalty-percentage content-data)))
        
        ;; Check authorization (only content creator or contract owner)
        (asserts! (or (is-content-creator content-id tx-sender) 
                     (is-contract-owner tx-sender)) ERR_UNAUTHORIZED)
        
        ;; Check if content is active
        (asserts! (get is-active content-data) ERR_CONTENT_NOT_ACTIVE)
        
        ;; Check percentage validity (max 100% = 10000 basis points)
        (asserts! (<= (+ current-total royalty-percentage) u10000) ERR_INVALID_PERCENTAGE)
        
        ;; Check if stakeholder doesn't already exist
        (asserts! (is-none (map-get? content-stakeholders { content-id: content-id, stakeholder: stakeholder })) 
                  ERR_ALREADY_EXISTS)
        
        ;; Add stakeholder
        (map-set content-stakeholders
            { content-id: content-id, stakeholder: stakeholder }
            {
                role: role,
                royalty-percentage: royalty-percentage,
                total-earned: u0
            }
        )
        
        ;; Update total royalty percentage
        (map-set content-registry
            { content-id: content-id }
            (merge content-data { total-royalty-percentage: (+ current-total royalty-percentage) })
        )
        
        (ok true)
    )
)

;; Add revenue to content
(define-public (add-revenue (content-id uint) (amount uint))
    (let ((content-data (unwrap! (map-get? content-registry { content-id: content-id }) ERR_NOT_FOUND))
          (earnings-data (unwrap! (map-get? content-earnings { content-id: content-id }) ERR_NOT_FOUND))
          (tx-id (var-get next-tx-id)))
        
        ;; Check if content is active
        (asserts! (get is-active content-data) ERR_CONTENT_NOT_ACTIVE)
        
        ;; Record revenue transaction
        (map-set revenue-transactions
            { content-id: content-id, tx-id: tx-id }
            {
                amount: amount,
                payer: tx-sender,
                timestamp: (get-next-timestamp),
                distributed: false
            }
        )
        
        ;; Update content earnings
        (map-set content-earnings
            { content-id: content-id }
            {
                total-revenue: (+ (get total-revenue earnings-data) amount),
                total-distributed: (get total-distributed earnings-data),
                pending-distribution: (+ (get pending-distribution earnings-data) amount)
            }
        )
        
        ;; Increment transaction ID
        (var-set next-tx-id (+ tx-id u1))
        
        (ok tx-id)
    )
)

;; Distribute royalties for specific content
(define-public (distribute-royalties (content-id uint))
    (let ((content-data (unwrap! (map-get? content-registry { content-id: content-id }) ERR_NOT_FOUND))
          (earnings-data (unwrap! (map-get? content-earnings { content-id: content-id }) ERR_NOT_FOUND))
          (pending-amount (get pending-distribution earnings-data)))
        
        ;; Check authorization (only content creator or contract owner)
        (asserts! (or (is-content-creator content-id tx-sender) 
                     (is-contract-owner tx-sender)) ERR_UNAUTHORIZED)
        
        ;; Check if there's pending distribution
        (asserts! (> pending-amount u0) ERR_INSUFFICIENT_FUNDS)
        
        ;; Distribute to all stakeholders
        (try! (distribute-to-stakeholders content-id pending-amount))
        
        ;; Update earnings tracking
        (map-set content-earnings
            { content-id: content-id }
            {
                total-revenue: (get total-revenue earnings-data),
                total-distributed: (+ (get total-distributed earnings-data) pending-amount),
                pending-distribution: u0
            }
        )
        
        (ok pending-amount)
    )
)

;; Distribute specific amount to a stakeholder
(define-public (distribute-to-stakeholder 
    (content-id uint) 
    (stakeholder principal) 
    (amount uint))
    (let ((content-data (unwrap! (map-get? content-registry { content-id: content-id }) ERR_NOT_FOUND))
          (stakeholder-data (unwrap! (map-get? content-stakeholders { content-id: content-id, stakeholder: stakeholder }) ERR_NOT_FOUND))
          (earnings-data (unwrap! (map-get? content-earnings { content-id: content-id }) ERR_NOT_FOUND)))
        
        ;; Check authorization
        (asserts! (or (is-content-creator content-id tx-sender) 
                     (is-contract-owner tx-sender)) ERR_UNAUTHORIZED)
        
        ;; Check if sufficient pending funds
        (asserts! (<= amount (get pending-distribution earnings-data)) ERR_INSUFFICIENT_FUNDS)
        
        ;; Add to stakeholder's balance
        (add-to-user-balance stakeholder amount)
        
        ;; Update stakeholder's total earned
        (map-set content-stakeholders
            { content-id: content-id, stakeholder: stakeholder }
            (merge stakeholder-data { total-earned: (+ (get total-earned stakeholder-data) amount) })
        )
        
        ;; Update earnings tracking
        (map-set content-earnings
            { content-id: content-id }
            {
                total-revenue: (get total-revenue earnings-data),
                total-distributed: (+ (get total-distributed earnings-data) amount),
                pending-distribution: (- (get pending-distribution earnings-data) amount)
            }
        )
        
        (ok true)
    )
)

;; Withdraw user balance
(define-public (withdraw-balance (amount uint))
    (let ((user-balance (get-user-balance tx-sender)))
        (asserts! (>= user-balance amount) ERR_INSUFFICIENT_FUNDS)
        
        ;; Update user balance
        (map-set user-balances
            { user: tx-sender }
            { balance: (- user-balance amount) }
        )
        
        ;; In a real implementation, this would transfer STX tokens
        ;; (try! (stx-transfer? amount tx-sender tx-sender))
        
        (ok amount)
    )
)

;; Update content status
(define-public (update-content-status (content-id uint) (is-active bool))
    (let ((content-data (unwrap! (map-get? content-registry { content-id: content-id }) ERR_NOT_FOUND)))
        (asserts! (or (is-content-creator content-id tx-sender) 
                     (is-contract-owner tx-sender)) ERR_UNAUTHORIZED)
        
        (map-set content-registry
            { content-id: content-id }
            (merge content-data { is-active: is-active })
        )
        
        (ok true)
    )
)

;; Transfer contract ownership
(define-public (transfer-ownership (new-owner principal))
    (begin
        (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
        (var-set contract-owner new-owner)
        (ok true)
    )
)