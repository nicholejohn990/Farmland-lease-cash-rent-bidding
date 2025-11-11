;; Farmland Lease Manager
;; Manages farmland rental bidding, lease contracts, payment tracking, and land stewardship

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-invalid-input (err u105))
(define-constant err-property-unavailable (err u106))
(define-constant err-bid-too-low (err u107))
(define-constant err-lease-active (err u108))

;; Data Variables
(define-data-var property-nonce uint u0)
(define-data-var bid-nonce uint u0)
(define-data-var lease-nonce uint u0)
(define-data-var payment-nonce uint u0)
(define-data-var stewardship-nonce uint u0)

;; Property Status
(define-constant status-available u1)
(define-constant status-bidding-open u2)
(define-constant status-leased u3)
(define-constant status-unavailable u4)

;; Bid Status
(define-constant bid-pending u1)
(define-constant bid-accepted u2)
(define-constant bid-rejected u3)
(define-constant bid-withdrawn u4)

;; Lease Status
(define-constant lease-active u1)
(define-constant lease-completed u2)
(define-constant lease-terminated u3)
(define-constant lease-renewed u4)

;; Data Maps
(define-map properties
  uint
  {
    owner: principal,
    location: (string-ascii 100),
    acreage: uint,
    soil-quality: (string-ascii 30),
    productivity-rating: uint,
    asking-rent: uint,
    lease-duration-years: uint,
    status: uint,
    listed-date: uint
  }
)

(define-map bids
  uint
  {
    property-id: uint,
    bidder: principal,
    bid-amount: uint,
    lease-years: uint,
    farming-experience: uint,
    conservation-plan: bool,
    references: (string-ascii 150),
    bid-status: uint,
    submission-date: uint
  }
)

(define-map lease-contracts
  uint
  {
    property-id: uint,
    landlord: principal,
    tenant: principal,
    annual-rent: uint,
    lease-duration: uint,
    start-date: uint,
    end-date: uint,
    payment-schedule: (string-ascii 50),
    lease-status: uint,
    total-paid: uint
  }
)

(define-map payments
  uint
  {
    lease-id: uint,
    payer: principal,
    amount: uint,
    payment-date: uint,
    payment-period: (string-ascii 30),
    verified: bool,
    verifier: (optional principal)
  }
)

(define-map stewardship-records
  uint
  {
    property-id: uint,
    tenant: principal,
    conservation-practices: (string-ascii 200),
    soil-health-metrics: (string-ascii 100),
    sustainable-activities: (string-ascii 150),
    compliance-status: bool,
    recorded-date: uint,
    inspector: (optional principal)
  }
)

(define-map tenant-profiles
  principal
  {
    name: (string-ascii 50),
    years-experience: uint,
    properties-leased: uint,
    payment-history-score: uint,
    active: bool,
    registered-date: uint
  }
)

(define-map property-metrics
  uint
  {
    total-bids: uint,
    highest-bid: uint,
    total-leases: uint,
    total-revenue: uint,
    stewardship-reports: uint
  }
)

;; Authorization Functions
(define-read-only (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-read-only (is-property-owner (property-id uint))
  (match (map-get? properties property-id)
    property (is-eq tx-sender (get owner property))
    false
  )
)

(define-read-only (is-lease-tenant (lease-id uint))
  (match (map-get? lease-contracts lease-id)
    lease (is-eq tx-sender (get tenant lease))
    false
  )
)

;; Property Management
(define-public (register-property
  (location (string-ascii 100))
  (acreage uint)
  (soil-quality (string-ascii 30))
  (productivity-rating uint)
  (asking-rent uint)
  (lease-duration-years uint))
  (let
    (
      (property-id (+ (var-get property-nonce) u1))
    )
    (asserts! (> acreage u0) err-invalid-input)
    (asserts! (> asking-rent u0) err-invalid-input)
    (asserts! (and (>= productivity-rating u1) (<= productivity-rating u10)) err-invalid-input)
    (map-set properties property-id {
      owner: tx-sender,
      location: location,
      acreage: acreage,
      soil-quality: soil-quality,
      productivity-rating: productivity-rating,
      asking-rent: asking-rent,
      lease-duration-years: lease-duration-years,
      status: status-available,
      listed-date: stacks-block-height
    })
    (map-set property-metrics property-id {
      total-bids: u0,
      highest-bid: u0,
      total-leases: u0,
      total-revenue: u0,
      stewardship-reports: u0
    })
    (var-set property-nonce property-id)
    (ok property-id)
  )
)

(define-public (update-property-status (property-id uint) (new-status uint))
  (begin
    (asserts! (is-property-owner property-id) err-unauthorized)
    (asserts! (or (is-eq new-status status-available)
                  (is-eq new-status status-bidding-open)
                  (is-eq new-status status-unavailable)) err-invalid-status)
    (match (map-get? properties property-id)
      property (ok (map-set properties property-id
        (merge property { status: new-status })))
      err-not-found
    )
  )
)

;; Tenant Management
(define-public (register-tenant
  (name (string-ascii 50))
  (years-experience uint))
  (begin
    (asserts! (is-none (map-get? tenant-profiles tx-sender)) err-already-exists)
    (ok (map-set tenant-profiles tx-sender {
      name: name,
      years-experience: years-experience,
      properties-leased: u0,
      payment-history-score: u100,
      active: true,
      registered-date: stacks-block-height
    }))
  )
)

;; Bidding Functions
(define-public (submit-bid
  (property-id uint)
  (bid-amount uint)
  (lease-years uint)
  (farming-experience uint)
  (conservation-plan bool)
  (references (string-ascii 150)))
  (let
    (
      (bid-id (+ (var-get bid-nonce) u1))
      (property (unwrap! (map-get? properties property-id) err-not-found))
      (current-metrics (default-to
        { total-bids: u0, highest-bid: u0, total-leases: u0, total-revenue: u0, stewardship-reports: u0 }
        (map-get? property-metrics property-id)))
    )
    (asserts! (is-some (map-get? tenant-profiles tx-sender)) err-unauthorized)
    (asserts! (or (is-eq (get status property) status-available)
                  (is-eq (get status property) status-bidding-open)) err-property-unavailable)
    (asserts! (> bid-amount u0) err-invalid-input)
    (map-set bids bid-id {
      property-id: property-id,
      bidder: tx-sender,
      bid-amount: bid-amount,
      lease-years: lease-years,
      farming-experience: farming-experience,
      conservation-plan: conservation-plan,
      references: references,
      bid-status: bid-pending,
      submission-date: stacks-block-height
    })
    (map-set property-metrics property-id {
      total-bids: (+ (get total-bids current-metrics) u1),
      highest-bid: (if (> bid-amount (get highest-bid current-metrics))
                     bid-amount
                     (get highest-bid current-metrics)),
      total-leases: (get total-leases current-metrics),
      total-revenue: (get total-revenue current-metrics),
      stewardship-reports: (get stewardship-reports current-metrics)
    })
    (var-set bid-nonce bid-id)
    (ok bid-id)
  )
)

(define-public (accept-bid (bid-id uint))
  (let
    (
      (bid (unwrap! (map-get? bids bid-id) err-not-found))
      (property-id (get property-id bid))
    )
    (asserts! (is-property-owner property-id) err-unauthorized)
    (asserts! (is-eq (get bid-status bid) bid-pending) err-invalid-status)
    (map-set bids bid-id (merge bid { bid-status: bid-accepted }))
    (ok true)
  )
)

(define-public (reject-bid (bid-id uint))
  (let
    (
      (bid (unwrap! (map-get? bids bid-id) err-not-found))
      (property-id (get property-id bid))
    )
    (asserts! (is-property-owner property-id) err-unauthorized)
    (asserts! (is-eq (get bid-status bid) bid-pending) err-invalid-status)
    (map-set bids bid-id (merge bid { bid-status: bid-rejected }))
    (ok true)
  )
)

;; Lease Contract Functions
(define-public (create-lease-contract
  (property-id uint)
  (tenant principal)
  (annual-rent uint)
  (lease-duration uint)
  (start-date uint)
  (payment-schedule (string-ascii 50)))
  (let
    (
      (lease-id (+ (var-get lease-nonce) u1))
      (property (unwrap! (map-get? properties property-id) err-not-found))
      (end-date (+ start-date (* lease-duration u365)))
    )
    (asserts! (is-property-owner property-id) err-unauthorized)
    (asserts! (> annual-rent u0) err-invalid-input)
    (asserts! (> lease-duration u0) err-invalid-input)
    (map-set lease-contracts lease-id {
      property-id: property-id,
      landlord: tx-sender,
      tenant: tenant,
      annual-rent: annual-rent,
      lease-duration: lease-duration,
      start-date: start-date,
      end-date: end-date,
      payment-schedule: payment-schedule,
      lease-status: lease-active,
      total-paid: u0
    })
    (map-set properties property-id
      (merge property { status: status-leased }))
    (var-set lease-nonce lease-id)
    (ok lease-id)
  )
)

(define-public (terminate-lease (lease-id uint))
  (let
    (
      (lease (unwrap! (map-get? lease-contracts lease-id) err-not-found))
      (property-id (get property-id lease))
      (property (unwrap! (map-get? properties property-id) err-not-found))
    )
    (asserts! (is-property-owner property-id) err-unauthorized)
    (asserts! (is-eq (get lease-status lease) lease-active) err-invalid-status)
    (map-set lease-contracts lease-id
      (merge lease { lease-status: lease-terminated }))
    (map-set properties property-id
      (merge property { status: status-available }))
    (ok true)
  )
)

;; Payment Functions
(define-public (record-payment
  (lease-id uint)
  (amount uint)
  (payment-period (string-ascii 30)))
  (let
    (
      (payment-id (+ (var-get payment-nonce) u1))
      (lease (unwrap! (map-get? lease-contracts lease-id) err-not-found))
    )
    (asserts! (is-lease-tenant lease-id) err-unauthorized)
    (asserts! (> amount u0) err-invalid-input)
    (map-set payments payment-id {
      lease-id: lease-id,
      payer: tx-sender,
      amount: amount,
      payment-date: stacks-block-height,
      payment-period: payment-period,
      verified: false,
      verifier: none
    })
    (var-set payment-nonce payment-id)
    (ok payment-id)
  )
)

(define-public (verify-payment (payment-id uint))
  (let
    (
      (payment (unwrap! (map-get? payments payment-id) err-not-found))
      (lease-id (get lease-id payment))
      (lease (unwrap! (map-get? lease-contracts lease-id) err-not-found))
      (property-id (get property-id lease))
    )
    (asserts! (is-property-owner property-id) err-unauthorized)
    (map-set payments payment-id
      (merge payment { verified: true, verifier: (some tx-sender) }))
    (map-set lease-contracts lease-id
      (merge lease { total-paid: (+ (get total-paid lease) (get amount payment)) }))
    (ok true)
  )
)

;; Stewardship Functions
(define-public (record-stewardship
  (property-id uint)
  (conservation-practices (string-ascii 200))
  (soil-health-metrics (string-ascii 100))
  (sustainable-activities (string-ascii 150))
  (compliance-status bool))
  (let
    (
      (record-id (+ (var-get stewardship-nonce) u1))
      (current-metrics (default-to
        { total-bids: u0, highest-bid: u0, total-leases: u0, total-revenue: u0, stewardship-reports: u0 }
        (map-get? property-metrics property-id)))
    )
    (asserts! (is-some (map-get? properties property-id)) err-not-found)
    (map-set stewardship-records record-id {
      property-id: property-id,
      tenant: tx-sender,
      conservation-practices: conservation-practices,
      soil-health-metrics: soil-health-metrics,
      sustainable-activities: sustainable-activities,
      compliance-status: compliance-status,
      recorded-date: stacks-block-height,
      inspector: none
    })
    (map-set property-metrics property-id
      (merge current-metrics { stewardship-reports: (+ (get stewardship-reports current-metrics) u1) }))
    (var-set stewardship-nonce record-id)
    (ok record-id)
  )
)

;; Read-Only Functions
(define-read-only (get-property (property-id uint))
  (ok (map-get? properties property-id))
)

(define-read-only (get-bid (bid-id uint))
  (ok (map-get? bids bid-id))
)

(define-read-only (get-lease (lease-id uint))
  (ok (map-get? lease-contracts lease-id))
)

(define-read-only (get-payment (payment-id uint))
  (ok (map-get? payments payment-id))
)

(define-read-only (get-stewardship-record (record-id uint))
  (ok (map-get? stewardship-records record-id))
)

(define-read-only (get-tenant-profile (tenant principal))
  (ok (map-get? tenant-profiles tenant))
)

(define-read-only (get-property-metrics (property-id uint))
  (ok (map-get? property-metrics property-id))
)

(define-read-only (get-property-count)
  (ok (var-get property-nonce))
)

(define-read-only (get-bid-count)
  (ok (var-get bid-nonce))
)

(define-read-only (get-lease-count)
  (ok (var-get lease-nonce))
)

(define-read-only (get-payment-count)
  (ok (var-get payment-nonce))
)

(define-read-only (get-stewardship-count)
  (ok (var-get stewardship-nonce))
)

