;; Decentralization Evangelist Contract
;; Replaces working databases with smart contracts for maximum decentralization

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-data (err u104))
(define-constant err-storage-full (err u105))

;; Data Variables
(define-data-var total-records uint u0)
(define-data-var total-users uint u0)
(define-data-var contract-paused bool false)
(define-data-var max-storage-limit uint u10000)

;; Data Maps
(define-map users
  { user-address: principal }
  {
    username: (string-ascii 50),
    registration-block: uint,
    total-records: uint,
    is-active: bool,
    reputation-score: uint
  }
)

(define-map decentralized-records
  { record-id: uint }
  {
    owner: principal,
    data-hash: (string-ascii 64),
    metadata: (string-utf8 256),
    created-at: uint,
    updated-at: uint,
    is-public: bool,
    category: (string-ascii 32)
  }
)

(define-map user-records
  { user: principal, index: uint }
  { record-id: uint }
)

(define-map access-permissions
  { record-id: uint, user: principal }
  { can-read: bool, can-write: bool }
)

(define-map categories
  { category-name: (string-ascii 32) }
  { total-records: uint, is-active: bool }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (increment-total-records)
  (begin
    (var-set total-records (+ (var-get total-records) u1))
    (var-get total-records)
  )
)

(define-private (validate-string-length (str (string-ascii 256)) (max-len uint))
  (>= max-len (len str))
)

(define-private (user-exists (user principal))
  (is-some (map-get? users { user-address: user }))
)

(define-private (record-exists (id uint))
  (is-some (map-get? decentralized-records { record-id: id }))
)

(define-private (has-write-permission (id uint) (user principal))
  (let (
    (record (unwrap! (map-get? decentralized-records { record-id: id }) false))
    (permission (map-get? access-permissions { record-id: id, user: user }))
  )
    (or
      (is-eq (get owner record) user)
      (match permission
        perm (get can-write perm)
        false
      )
    )
  )
)

;; Public Functions - User Management
(define-public (register-user (username (string-ascii 50)))
  (let (
    (caller tx-sender)
  )
    (asserts! (not (var-get contract-paused)) (err u106))
    (asserts! (not (user-exists caller)) err-already-exists)
    (asserts! (validate-string-length username u50) err-invalid-data)
    
    (map-set users
      { user-address: caller }
      {
        username: username,
        registration-block: stacks-block-height,
        total-records: u0,
        is-active: true,
        reputation-score: u100
      }
    )
    (var-set total-users (+ (var-get total-users) u1))
    (ok true)
  )
)

(define-public (update-username (new-username (string-ascii 50)))
  (let (
    (caller tx-sender)
    (user-data (unwrap! (map-get? users { user-address: caller }) err-not-found))
  )
    (asserts! (validate-string-length new-username u50) err-invalid-data)
    (asserts! (get is-active user-data) err-unauthorized)
    
    (map-set users
      { user-address: caller }
      (merge user-data { username: new-username })
    )
    (ok true)
  )
)

(define-public (deactivate-user)
  (let (
    (caller tx-sender)
    (user-data (unwrap! (map-get? users { user-address: caller }) err-not-found))
  )
    (map-set users
      { user-address: caller }
      (merge user-data { is-active: false })
    )
    (ok true)
  )
)

;; Public Functions - Record Management
(define-public (create-record 
  (data-hash (string-ascii 64))
  (metadata (string-utf8 256))
  (is-public bool)
  (category (string-ascii 32))
)
  (let (
    (caller tx-sender)
    (new-record-id (increment-total-records))
    (user-data (unwrap! (map-get? users { user-address: caller }) err-not-found))
  )
    (asserts! (not (var-get contract-paused)) (err u106))
    (asserts! (get is-active user-data) err-unauthorized)
    (asserts! (< (var-get total-records) (var-get max-storage-limit)) err-storage-full)
    (asserts! (validate-string-length data-hash u64) err-invalid-data)
    
    (map-set decentralized-records
      { record-id: new-record-id }
      {
        owner: caller,
        data-hash: data-hash,
        metadata: metadata,
        created-at: stacks-block-height,
        updated-at: stacks-block-height,
        is-public: is-public,
        category: category
      }
    )
    
    (map-set user-records
      { user: caller, index: (get total-records user-data) }
      { record-id: new-record-id }
    )
    
    (map-set users
      { user-address: caller }
      (merge user-data { total-records: (+ (get total-records user-data) u1) })
    )
    
    (update-category-count category)
    (ok new-record-id)
  )
)

(define-public (update-record
  (record-id uint)
  (new-data-hash (string-ascii 64))
  (new-metadata (string-utf8 256))
)
  (let (
    (caller tx-sender)
    (record (unwrap! (map-get? decentralized-records { record-id: record-id }) err-not-found))
  )
    (asserts! (has-write-permission record-id caller) err-unauthorized)
    (asserts! (validate-string-length new-data-hash u64) err-invalid-data)
    
    (map-set decentralized-records
      { record-id: record-id }
      (merge record {
        data-hash: new-data-hash,
        metadata: new-metadata,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (grant-access
  (record-id uint)
  (user principal)
  (can-read bool)
  (can-write bool)
)
  (let (
    (caller tx-sender)
    (record (unwrap! (map-get? decentralized-records { record-id: record-id }) err-not-found))
  )
    (asserts! (is-eq (get owner record) caller) err-unauthorized)
    
    (map-set access-permissions
      { record-id: record-id, user: user }
      { can-read: can-read, can-write: can-write }
    )
    (ok true)
  )
)

(define-public (revoke-access
  (record-id uint)
  (user principal)
)
  (let (
    (caller tx-sender)
    (record (unwrap! (map-get? decentralized-records { record-id: record-id }) err-not-found))
  )
    (asserts! (is-eq (get owner record) caller) err-unauthorized)
    
    (map-delete access-permissions { record-id: record-id, user: user })
    (ok true)
  )
)

;; Public Functions - Category Management
(define-public (create-category (category-name (string-ascii 32)))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (is-none (map-get? categories { category-name: category-name })) err-already-exists)
    
    (map-set categories
      { category-name: category-name }
      { total-records: u0, is-active: true }
    )
    (ok true)
  )
)

(define-private (update-category-count (category-name (string-ascii 32)))
  (let (
    (category-data (map-get? categories { category-name: category-name }))
  )
    (match category-data
      existing-category
        (map-set categories
          { category-name: category-name }
          (merge existing-category { total-records: (+ (get total-records existing-category) u1) })
        )
      (map-set categories
        { category-name: category-name }
        { total-records: u1, is-active: true }
      )
    )
  )
)

;; Admin Functions
(define-public (toggle-pause)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set contract-paused (not (var-get contract-paused)))
    (ok (var-get contract-paused))
  )
)

(define-public (update-storage-limit (new-limit uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set max-storage-limit new-limit)
    (ok true)
  )
)

;; Read-Only Functions
(define-read-only (get-user-info (user principal))
  (map-get? users { user-address: user })
)

(define-read-only (get-record (record-id uint))
  (map-get? decentralized-records { record-id: record-id })
)

(define-read-only (get-user-record (user principal) (index uint))
  (map-get? user-records { user: user, index: index })
)

(define-read-only (get-access-permission (record-id uint) (user principal))
  (map-get? access-permissions { record-id: record-id, user: user })
)

(define-read-only (get-category-info (category-name (string-ascii 32)))
  (map-get? categories { category-name: category-name })
)

(define-read-only (get-total-records)
  (ok (var-get total-records))
)

(define-read-only (get-total-users)
  (ok (var-get total-users))
)

(define-read-only (is-paused)
  (ok (var-get contract-paused))
)

(define-read-only (get-storage-limit)
  (ok (var-get max-storage-limit))
)

(define-read-only (can-user-read-record (record-id uint) (user principal))
  (let (
    (record (map-get? decentralized-records { record-id: record-id }))
  )
    (match record
      rec
        (if (get is-public rec)
          (ok true)
          (let (
            (permission (map-get? access-permissions { record-id: record-id, user: user }))
          )
            (match permission
              perm (ok (or (get can-read perm) (is-eq (get owner rec) user)))
              (ok (is-eq (get owner rec) user))
            )
          )
        )
      err-not-found
    )
  )
)
