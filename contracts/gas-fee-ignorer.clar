;; Gas Fee Ignorer Contract
;; Makes users pay premium fees for simple operations like updating profile pictures

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-insufficient-funds (err u201))
(define-constant err-not-found (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-invalid-amount (err u204))
(define-constant err-feature-disabled (err u205))

;; Fee constants (in micro-STX)
(define-constant profile-picture-fee u50000000)
(define-constant username-change-fee u25000000)
(define-constant premium-feature-fee u100000000)
(define-constant basic-operation-fee u10000000)
(define-constant verification-badge-fee u75000000)

;; Data Variables
(define-data-var total-fees-collected uint u0)
(define-data-var total-transactions uint u0)
(define-data-var contract-enabled bool true)
(define-data-var fee-multiplier uint u100)

;; Data Maps
(define-map user-profiles
  { user: principal }
  {
    profile-picture-hash: (string-ascii 64),
    username: (string-ascii 50),
    bio: (string-utf8 256),
    is-verified: bool,
    total-spent: uint,
    last-update-stacks-block-height: uint,
    premium-until: uint
  }
)

(define-map premium-features
  { feature-id: uint }
  {
    name: (string-ascii 64),
    description: (string-utf8 256),
    base-fee: uint,
    is-active: bool,
    total-purchases: uint
  }
)

(define-map user-feature-access
  { user: principal, feature-id: uint }
  {
    purchased-at: uint,
    expires-at: uint,
    is-active: bool
  }
)

(define-map transaction-history
  { transaction-id: uint }
  {
    user: principal,
    operation: (string-ascii 32),
    fee-paid: uint,
    stacks-block-height: uint,
    success: bool
  }
)

(define-map fee-discounts
  { user: principal }
  {
    discount-percentage: uint,
    granted-by: principal,
    expires-at: uint
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (calculate-fee (base-fee uint))
  (/ (* base-fee (var-get fee-multiplier)) u100)
)

(define-private (apply-discount (fee uint) (user principal))
  (let (
    (discount-data (map-get? fee-discounts { user: user }))
  )
    (match discount-data
      discount
        (if (> (get expires-at discount) stacks-block-height)
          (- fee (/ (* fee (get discount-percentage discount)) u100))
          fee
        )
      fee
    )
  )
)

(define-private (record-transaction (operation (string-ascii 32)) (fee uint) (success bool))
  (let (
    (tx-id (+ (var-get total-transactions) u1))
  )
    (map-set transaction-history
      { transaction-id: tx-id }
      {
        user: tx-sender,
        operation: operation,
        fee-paid: fee,
        stacks-block-height: stacks-block-height,
        success: success
      }
    )
    (var-set total-transactions tx-id)
  )
)

(define-private (collect-fee (amount uint))
  (begin
    (try! (stx-transfer? amount tx-sender contract-owner))
    (var-set total-fees-collected (+ (var-get total-fees-collected) amount))
    (ok true)
  )
)

;; Public Functions - User Profile Operations
(define-public (create-profile
  (username (string-ascii 50))
  (bio (string-utf8 256))
)
  (let (
    (fee (apply-discount (calculate-fee basic-operation-fee) tx-sender))
  )
    (asserts! (var-get contract-enabled) err-feature-disabled)
    (asserts! (is-none (map-get? user-profiles { user: tx-sender })) (err u206))
    
    (try! (collect-fee fee))
    
    (map-set user-profiles
      { user: tx-sender }
      {
        profile-picture-hash: "",
        username: username,
        bio: bio,
        is-verified: false,
        total-spent: fee,
        last-update-stacks-block-height: stacks-block-height,
        premium-until: u0
      }
    )
    
    (record-transaction "create-profile" fee true)
    (ok true)
  )
)

(define-public (update-profile-picture (picture-hash (string-ascii 64)))
  (let (
    (base-fee (calculate-fee profile-picture-fee))
    (final-fee (apply-discount base-fee tx-sender))
    (profile (unwrap! (map-get? user-profiles { user: tx-sender }) err-not-found))
  )
    (asserts! (var-get contract-enabled) err-feature-disabled)
    (asserts! (> (len picture-hash) u0) err-invalid-amount)
    
    (try! (collect-fee final-fee))
    
    (map-set user-profiles
      { user: tx-sender }
      (merge profile {
        profile-picture-hash: picture-hash,
        total-spent: (+ (get total-spent profile) final-fee),
        last-update-stacks-block-height: stacks-block-height
      })
    )
    
    (record-transaction "update-picture" final-fee true)
    (ok final-fee)
  )
)

(define-public (change-username (new-username (string-ascii 50)))
  (let (
    (base-fee (calculate-fee username-change-fee))
    (final-fee (apply-discount base-fee tx-sender))
    (profile (unwrap! (map-get? user-profiles { user: tx-sender }) err-not-found))
  )
    (asserts! (var-get contract-enabled) err-feature-disabled)
    (asserts! (> (len new-username) u0) err-invalid-amount)
    
    (try! (collect-fee final-fee))
    
    (map-set user-profiles
      { user: tx-sender }
      (merge profile {
        username: new-username,
        total-spent: (+ (get total-spent profile) final-fee),
        last-update-stacks-block-height: stacks-block-height
      })
    )
    
    (record-transaction "change-username" final-fee true)
    (ok final-fee)
  )
)

(define-public (update-bio (new-bio (string-utf8 256)))
  (let (
    (base-fee (calculate-fee basic-operation-fee))
    (final-fee (apply-discount base-fee tx-sender))
    (profile (unwrap! (map-get? user-profiles { user: tx-sender }) err-not-found))
  )
    (asserts! (var-get contract-enabled) err-feature-disabled)
    
    (try! (collect-fee final-fee))
    
    (map-set user-profiles
      { user: tx-sender }
      (merge profile {
        bio: new-bio,
        total-spent: (+ (get total-spent profile) final-fee),
        last-update-stacks-block-height: stacks-block-height
      })
    )
    
    (record-transaction "update-bio" final-fee true)
    (ok final-fee)
  )
)

;; Premium Features
(define-public (purchase-verification-badge)
  (let (
    (base-fee (calculate-fee verification-badge-fee))
    (final-fee (apply-discount base-fee tx-sender))
    (profile (unwrap! (map-get? user-profiles { user: tx-sender }) err-not-found))
  )
    (asserts! (var-get contract-enabled) err-feature-disabled)
    (asserts! (not (get is-verified profile)) (err u207))
    
    (try! (collect-fee final-fee))
    
    (map-set user-profiles
      { user: tx-sender }
      (merge profile {
        is-verified: true,
        total-spent: (+ (get total-spent profile) final-fee),
        last-update-stacks-block-height: stacks-block-height
      })
    )
    
    (record-transaction "verification-badge" final-fee true)
    (ok true)
  )
)

(define-public (purchase-premium (duration-blocks uint))
  (let (
    (base-fee (calculate-fee premium-feature-fee))
    (total-fee (* base-fee duration-blocks))
    (final-fee (apply-discount total-fee tx-sender))
    (profile (unwrap! (map-get? user-profiles { user: tx-sender }) err-not-found))
    (expiry-stacks-block-height (+ stacks-block-height duration-blocks))
  )
    (asserts! (var-get contract-enabled) err-feature-disabled)
    (asserts! (> duration-blocks u0) err-invalid-amount)
    
    (try! (collect-fee final-fee))
    
    (map-set user-profiles
      { user: tx-sender }
      (merge profile {
        premium-until: expiry-stacks-block-height,
        total-spent: (+ (get total-spent profile) final-fee),
        last-update-stacks-block-height: stacks-block-height
      })
    )
    
    (record-transaction "purchase-premium" final-fee true)
    (ok expiry-stacks-block-height)
  )
)

(define-public (purchase-feature-access (feature-id uint) (duration-blocks uint))
  (let (
    (feature (unwrap! (map-get? premium-features { feature-id: feature-id }) err-not-found))
    (base-fee (get base-fee feature))
    (total-fee (* base-fee duration-blocks))
    (final-fee (apply-discount total-fee tx-sender))
    (expiry-stacks-block-height (+ stacks-block-height duration-blocks))
  )
    (asserts! (var-get contract-enabled) err-feature-disabled)
    (asserts! (get is-active feature) err-feature-disabled)
    (asserts! (> duration-blocks u0) err-invalid-amount)
    
    (try! (collect-fee final-fee))
    
    (map-set user-feature-access
      { user: tx-sender, feature-id: feature-id }
      {
        purchased-at: stacks-block-height,
        expires-at: expiry-stacks-block-height,
        is-active: true
      }
    )
    
    (map-set premium-features
      { feature-id: feature-id }
      (merge feature { total-purchases: (+ (get total-purchases feature) u1) })
    )
    
    (record-transaction "purchase-feature" final-fee true)
    (ok expiry-stacks-block-height)
  )
)

;; Admin Functions
(define-public (create-premium-feature
  (feature-id uint)
  (name (string-ascii 64))
  (description (string-utf8 256))
  (base-fee uint)
)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (is-none (map-get? premium-features { feature-id: feature-id })) (err u208))
    
    (map-set premium-features
      { feature-id: feature-id }
      {
        name: name,
        description: description,
        base-fee: base-fee,
        is-active: true,
        total-purchases: u0
      }
    )
    (ok true)
  )
)

(define-public (grant-discount
  (user principal)
  (discount-percentage uint)
  (duration-blocks uint)
)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (<= discount-percentage u100) err-invalid-amount)
    
    (map-set fee-discounts
      { user: user }
      {
        discount-percentage: discount-percentage,
        granted-by: tx-sender,
        expires-at: (+ stacks-block-height duration-blocks)
      }
    )
    (ok true)
  )
)

(define-public (update-fee-multiplier (new-multiplier uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (> new-multiplier u0) err-invalid-amount)
    (var-set fee-multiplier new-multiplier)
    (ok true)
  )
)

(define-public (toggle-contract)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set contract-enabled (not (var-get contract-enabled)))
    (ok (var-get contract-enabled))
  )
)

(define-public (withdraw-fees (amount uint) (recipient principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (<= amount (var-get total-fees-collected)) err-insufficient-funds)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (ok true)
  )
)

;; Read-Only Functions
(define-read-only (get-profile (user principal))
  (map-get? user-profiles { user: user })
)

(define-read-only (get-premium-feature (feature-id uint))
  (map-get? premium-features { feature-id: feature-id })
)

(define-read-only (get-user-feature-access (user principal) (feature-id uint))
  (map-get? user-feature-access { user: user, feature-id: feature-id })
)

(define-read-only (get-transaction (transaction-id uint))
  (map-get? transaction-history { transaction-id: transaction-id })
)

(define-read-only (get-discount (user principal))
  (map-get? fee-discounts { user: user })
)

(define-read-only (get-total-fees-collected)
  (ok (var-get total-fees-collected))
)

(define-read-only (get-total-transactions)
  (ok (var-get total-transactions))
)

(define-read-only (get-fee-multiplier)
  (ok (var-get fee-multiplier))
)

(define-read-only (is-contract-enabled)
  (ok (var-get contract-enabled))
)

(define-read-only (calculate-profile-picture-fee (user principal))
  (ok (apply-discount (calculate-fee profile-picture-fee) user))
)

(define-read-only (calculate-username-change-fee (user principal))
  (ok (apply-discount (calculate-fee username-change-fee) user))
)

(define-read-only (has-active-premium (user principal))
  (let (
    (profile (map-get? user-profiles { user: user }))
  )
    (match profile
      p (ok (> (get premium-until p) stacks-block-height))
      (ok false)
    )
  )
)

(define-read-only (has-feature-access (user principal) (feature-id uint))
  (let (
    (access (map-get? user-feature-access { user: user, feature-id: feature-id }))
  )
    (match access
      acc (ok (and (get is-active acc) (> (get expires-at acc) stacks-block-height)))
      (ok false)
    )
  )
)
