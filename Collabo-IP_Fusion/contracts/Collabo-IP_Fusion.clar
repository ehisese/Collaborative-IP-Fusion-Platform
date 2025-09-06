;; Collaborative IP Fusion Platform Smart Contract
;; Enables creators to collaborate, fuse IP assets, and share revenues

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_AMOUNT (err u400))
(define-constant ERR_INSUFFICIENT_FUNDS (err u402))
(define-constant ERR_INVALID_PERCENTAGE (err u403))
(define-constant ERR_INVALID_INPUT (err u405))
(define-constant ERR_CONTRACT_PAUSED (err u406))
(define-constant ERR_EXPIRED (err u407))

;; Data Variables
(define-data-var next-ip-id uint u1)
(define-data-var next-fusion-id uint u1)
(define-data-var next-license-id uint u1)
(define-data-var global-counter uint u1)
(define-data-var platform-fee-percentage uint u250) ;; 2.5%
(define-data-var contract-paused bool false)

;; Data Maps
(define-map ip-assets
  { ip-id: uint }
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    ip-type: (string-ascii 50),
    value: uint,
    is-fusable: bool,
    creation-time: uint,
    is-active: bool
  }
)

(define-map fusion-projects
  { fusion-id: uint }
  {
    initiator: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    total-value: uint,
    revenue-pool: uint,
    status: (string-ascii 20),
    creation-time: uint,
    participant-count: uint
  }
)

(define-map fusion-participants
  { fusion-id: uint, participant: principal }
  {
    ip-id: uint,
    revenue-share: uint,
    joined-time: uint,
    is-active: bool
  }
)

(define-map ip-fusion-mapping
  { ip-id: uint }
  { 
    fusion-id: uint,
    is-active: bool 
  }
)

(define-map user-balances
  { user: principal }
  { balance: uint }
)

(define-map ip-licenses
  { license-id: uint }
  {
    ip-id: uint,
    licensor: principal,
    licensee: principal,
    license-fee: uint,
    royalty-percentage: uint,
    duration: uint,
    start-time: uint,
    is-active: bool
  }
)

(define-map license-payments
  { license-id: uint, payment-id: uint }
  {
    amount: uint,
    payment-time: uint,
    payment-type: (string-ascii 20)
  }
)

;; Read-only functions
(define-read-only (get-ip-asset (ip-id uint))
  (map-get? ip-assets { ip-id: ip-id })
)

(define-read-only (get-fusion-project (fusion-id uint))
  (map-get? fusion-projects { fusion-id: fusion-id })
)

(define-read-only (get-fusion-participant (fusion-id uint) (participant principal))
  (map-get? fusion-participants { fusion-id: fusion-id, participant: participant })
)

(define-read-only (get-user-balance (user principal))
  (default-to u0 (get balance (map-get? user-balances { user: user })))
)

(define-read-only (get-ip-license (license-id uint))
  (map-get? ip-licenses { license-id: license-id })
)

(define-read-only (get-platform-fee-percentage)
  (var-get platform-fee-percentage)
)

(define-read-only (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-percentage)) u10000)
)

(define-read-only (get-next-ip-id)
  (var-get next-ip-id)
)

(define-read-only (get-next-fusion-id)
  (var-get next-fusion-id)
)

(define-read-only (get-global-counter)
  (var-get global-counter)
)

(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

(define-read-only (get-ip-fusion-status (ip-id uint))
  (map-get? ip-fusion-mapping { ip-id: ip-id })
)

;; Private functions
(define-private (increment-counter)
  (let ((current-counter (var-get global-counter)))
    (var-set global-counter (+ current-counter u1))
    current-counter
  )
)

(define-private (is-ip-owner (ip-id uint) (user principal))
  (match (get-ip-asset ip-id)
    ip-data (is-eq (get creator ip-data) user)
    false
  )
)

(define-private (is-fusion-participant (fusion-id uint) (user principal))
  (is-some (get-fusion-participant fusion-id user))
)

(define-private (check-not-paused)
  (ok (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED))
)

;; Public functions

;; Register new IP asset
(define-public (register-ip-asset 
  (title (string-ascii 100))
  (description (string-ascii 500))
  (ip-type (string-ascii 50))
  (value uint)
  (is-fusable bool)
)
  (let
    (
      (ip-id (var-get next-ip-id))
      (current-time (increment-counter))
    )
    (try! (check-not-paused))
    (asserts! (> value u0) ERR_INVALID_AMOUNT)
    (asserts! (> (len title) u0) ERR_INVALID_INPUT)
    
    (map-set ip-assets
      { ip-id: ip-id }
      {
        creator: tx-sender,
        title: title,
        description: description,
        ip-type: ip-type,
        value: value,
        is-fusable: is-fusable,
        creation-time: current-time,
        is-active: true
      }
    )
    (var-set next-ip-id (+ ip-id u1))
    (ok ip-id)
  )
)

;; Create fusion project
(define-public (create-fusion-project
  (title (string-ascii 100))
  (description (string-ascii 500))
  (initial-ip-id uint)
  (revenue-share uint)
)
  (let
    (
      (fusion-id (var-get next-fusion-id))
      (ip-data (unwrap! (get-ip-asset initial-ip-id) ERR_NOT_FOUND))
      (current-time (increment-counter))
    )
    (try! (check-not-paused))
    (asserts! (> (len title) u0) ERR_INVALID_INPUT)
    (asserts! (is-eq (get creator ip-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (get is-fusable ip-data) ERR_UNAUTHORIZED)
    (asserts! (get is-active ip-data) ERR_UNAUTHORIZED)
    (asserts! (and (> revenue-share u0) (<= revenue-share u10000)) ERR_INVALID_PERCENTAGE)
    
    ;; Check if IP is already in a fusion
    (asserts! (is-none (get-ip-fusion-status initial-ip-id)) ERR_ALREADY_EXISTS)
    
    (map-set fusion-projects
      { fusion-id: fusion-id }
      {
        initiator: tx-sender,
        title: title,
        description: description,
        total-value: (get value ip-data),
        revenue-pool: u0,
        status: "active",
        creation-time: current-time,
        participant-count: u1
      }
    )
    
    (map-set fusion-participants
      { fusion-id: fusion-id, participant: tx-sender }
      {
        ip-id: initial-ip-id,
        revenue-share: revenue-share,
        joined-time: current-time,
        is-active: true
      }
    )
    
    (map-set ip-fusion-mapping
      { ip-id: initial-ip-id }
      { 
        fusion-id: fusion-id,
        is-active: true 
      }
    )
    
    (var-set next-fusion-id (+ fusion-id u1))
    (ok fusion-id)
  )
)

;; Join fusion project
(define-public (join-fusion-project
  (fusion-id uint)
  (ip-id uint)
  (requested-share uint)
)
  (let
    (
      (fusion-data (unwrap! (get-fusion-project fusion-id) ERR_NOT_FOUND))
      (ip-data (unwrap! (get-ip-asset ip-id) ERR_NOT_FOUND))
      (current-time (increment-counter))
    )
    (try! (check-not-paused))
    (asserts! (is-eq (get status fusion-data) "active") ERR_UNAUTHORIZED)
    (asserts! (is-eq (get creator ip-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (get is-fusable ip-data) ERR_UNAUTHORIZED)
    (asserts! (get is-active ip-data) ERR_UNAUTHORIZED)
    (asserts! (not (is-fusion-participant fusion-id tx-sender)) ERR_ALREADY_EXISTS)
    (asserts! (and (> requested-share u0) (<= requested-share u2000)) ERR_INVALID_PERCENTAGE)
    
    ;; Check if IP is already in a fusion
    (asserts! (is-none (get-ip-fusion-status ip-id)) ERR_ALREADY_EXISTS)
    
    (map-set fusion-participants
      { fusion-id: fusion-id, participant: tx-sender }
      {
        ip-id: ip-id,
        revenue-share: requested-share,
        joined-time: current-time,
        is-active: true
      }
    )
    
    (map-set ip-fusion-mapping
      { ip-id: ip-id }
      { 
        fusion-id: fusion-id,
        is-active: true 
      }
    )
    
    ;; Update fusion project
    (map-set fusion-projects
      { fusion-id: fusion-id }
      (merge fusion-data { 
        total-value: (+ (get total-value fusion-data) (get value ip-data)),
        participant-count: (+ (get participant-count fusion-data) u1)
      })
    )
    
    (ok true)
  )
)

;; Create IP license
(define-public (create-ip-license
  (ip-id uint)
  (licensee principal)
  (license-fee uint)
  (royalty-percentage uint)
  (duration uint)
)
  (let
    (
      (license-id (var-get next-license-id))
      (ip-data (unwrap! (get-ip-asset ip-id) ERR_NOT_FOUND))
      (current-time (increment-counter))
    )
    (try! (check-not-paused))
    (asserts! (is-eq (get creator ip-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (get is-active ip-data) ERR_UNAUTHORIZED)
    (asserts! (> license-fee u0) ERR_INVALID_AMOUNT)
    (asserts! (<= royalty-percentage u1000) ERR_INVALID_PERCENTAGE)
    (asserts! (> duration u0) ERR_INVALID_INPUT)
    (asserts! (not (is-eq licensee tx-sender)) ERR_INVALID_INPUT)
    
    (map-set ip-licenses
      { license-id: license-id }
      {
        ip-id: ip-id,
        licensor: tx-sender,
        licensee: licensee,
        license-fee: license-fee,
        royalty-percentage: royalty-percentage,
        duration: duration,
        start-time: current-time,
        is-active: true
      }
    )
    
    (var-set next-license-id (+ license-id u1))
    (ok license-id)
  )
)

;; Pay license fee
(define-public (pay-license-fee (license-id uint))
  (let
    (
      (license-data (unwrap! (get-ip-license license-id) ERR_NOT_FOUND))
      (license-fee (get license-fee license-data))
      (platform-fee (calculate-platform-fee license-fee))
      (licensor-amount (- license-fee platform-fee))
      (current-time (increment-counter))
    )
    (try! (check-not-paused))
    (asserts! (is-eq (get licensee license-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (get is-active license-data) ERR_UNAUTHORIZED)
    (asserts! (>= (get-user-balance tx-sender) license-fee) ERR_INSUFFICIENT_FUNDS)
    
    ;; Check if license is still valid (simplified duration check)
    (asserts! (< (- current-time (get start-time license-data)) (get duration license-data)) ERR_EXPIRED)
    
    ;; Transfer license fee to licensor
    (try! (transfer-balance tx-sender (get licensor license-data) licensor-amount))
    
    ;; Transfer platform fee to contract owner
    (try! (transfer-balance tx-sender CONTRACT_OWNER platform-fee))
    
    (ok true)
  )
)

;; Add revenue to fusion project
(define-public (add-fusion-revenue (fusion-id uint) (amount uint))
  (let
    (
      (fusion-data (unwrap! (get-fusion-project fusion-id) ERR_NOT_FOUND))
      (current-pool (get revenue-pool fusion-data))
    )
    (try! (check-not-paused))
    (asserts! (is-fusion-participant fusion-id tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (>= (get-user-balance tx-sender) amount) ERR_INSUFFICIENT_FUNDS)
    
    ;; Update revenue pool
    (map-set fusion-projects
      { fusion-id: fusion-id }
      (merge fusion-data { revenue-pool: (+ current-pool amount) })
    )
    
    ;; Transfer amount from user balance to contract
    (try! (transfer-balance tx-sender CONTRACT_OWNER amount))
    (ok true)
  )
)

;; Distribute fusion revenue (simplified - to initiator)
(define-public (distribute-fusion-revenue (fusion-id uint))
  (let
    (
      (fusion-data (unwrap! (get-fusion-project fusion-id) ERR_NOT_FOUND))
      (revenue-pool (get revenue-pool fusion-data))
      (platform-fee (calculate-platform-fee revenue-pool))
      (distributable-amount (- revenue-pool platform-fee))
    )
    (try! (check-not-paused))
    (asserts! (is-eq (get initiator fusion-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> revenue-pool u0) ERR_INVALID_AMOUNT)
    
    ;; Reset revenue pool
    (map-set fusion-projects
      { fusion-id: fusion-id }
      (merge fusion-data { revenue-pool: u0 })
    )
    
    ;; Distribute to initiator (simplified distribution)
    (try! (transfer-balance CONTRACT_OWNER (get initiator fusion-data) distributable-amount))
    
    (ok distributable-amount)
  )
)

;; Deposit funds to user balance
(define-public (deposit-funds (amount uint))
  (let
    (
      (current-balance (get-user-balance tx-sender))
    )
    (try! (check-not-paused))
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (map-set user-balances
      { user: tx-sender }
      { balance: (+ current-balance amount) }
    )
    (ok true)
  )
)

;; Withdraw funds from user balance
(define-public (withdraw-funds (amount uint))
  (let
    (
      (current-balance (get-user-balance tx-sender))
    )
    (try! (check-not-paused))
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (>= current-balance amount) ERR_INSUFFICIENT_FUNDS)
    
    (map-set user-balances
      { user: tx-sender }
      { balance: (- current-balance amount) }
    )
    (ok true)
  )
)

;; Transfer balance between users
(define-private (transfer-balance (from principal) (to principal) (amount uint))
  (let
    (
      (from-balance (get-user-balance from))
      (to-balance (get-user-balance to))
    )
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (>= from-balance amount) ERR_INSUFFICIENT_FUNDS)
    (asserts! (not (is-eq from to)) ERR_INVALID_INPUT)
    
    (map-set user-balances { user: from } { balance: (- from-balance amount) })
    (map-set user-balances { user: to } { balance: (+ to-balance amount) })
    (ok true)
  )
)

;; Update IP asset value
(define-public (update-ip-value (ip-id uint) (new-value uint))
  (let
    (
      (ip-data (unwrap! (get-ip-asset ip-id) ERR_NOT_FOUND))
    )
    (try! (check-not-paused))
    (asserts! (is-eq (get creator ip-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> new-value u0) ERR_INVALID_AMOUNT)
    
    (map-set ip-assets
      { ip-id: ip-id }
      (merge ip-data { value: new-value })
    )
    (ok true)
  )
)

;; Deactivate IP asset
(define-public (deactivate-ip-asset (ip-id uint))
  (let
    (
      (ip-data (unwrap! (get-ip-asset ip-id) ERR_NOT_FOUND))
    )
    (try! (check-not-paused))
    (asserts! (is-eq (get creator ip-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (get is-active ip-data) ERR_UNAUTHORIZED)
    
    (map-set ip-assets
      { ip-id: ip-id }
      (merge ip-data { is-active: false })
    )
    (ok true)
  )
)

;; Cancel fusion project (only initiator)
(define-public (cancel-fusion-project (fusion-id uint))
  (let
    (
      (fusion-data (unwrap! (get-fusion-project fusion-id) ERR_NOT_FOUND))
    )
    (try! (check-not-paused))
    (asserts! (is-eq (get initiator fusion-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status fusion-data) "active") ERR_UNAUTHORIZED)
    
    (map-set fusion-projects
      { fusion-id: fusion-id }
      (merge fusion-data { status: "cancelled" })
    )
    (ok true)
  )
)

;; Complete fusion project (only initiator)
(define-public (complete-fusion-project (fusion-id uint))
  (let
    (
      (fusion-data (unwrap! (get-fusion-project fusion-id) ERR_NOT_FOUND))
    )
    (try! (check-not-paused))
    (asserts! (is-eq (get initiator fusion-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status fusion-data) "active") ERR_UNAUTHORIZED)
    
    (map-set fusion-projects
      { fusion-id: fusion-id }
      (merge fusion-data { status: "completed" })
    )
    (ok true)
  )
)

;; Revoke IP license
(define-public (revoke-ip-license (license-id uint))
  (let
    (
      (license-data (unwrap! (get-ip-license license-id) ERR_NOT_FOUND))
    )
    (try! (check-not-paused))
    (asserts! (is-eq (get licensor license-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (get is-active license-data) ERR_UNAUTHORIZED)
    
    (map-set ip-licenses
      { license-id: license-id }
      (merge license-data { is-active: false })
    )
    (ok true)
  )
)

;; Admin functions

;; Set platform fee percentage (only contract owner)
(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= new-fee u1000) ERR_INVALID_PERCENTAGE)
    (var-set platform-fee-percentage new-fee)
    (ok true)
  )
)

;; Emergency pause/unpause functionality
(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set contract-paused paused)
    (ok true)
  )
)