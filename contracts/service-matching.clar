;; Local Skill Exchange - Service Matching Contract
;; Match skill providers with those seeking services

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-REQUEST-NOT-FOUND (err u201))
(define-constant ERR-BID-NOT-FOUND (err u202))
(define-constant ERR-MATCH-NOT-FOUND (err u203))
(define-constant ERR-INVALID-STATUS (err u204))
(define-constant ERR-ALREADY-MATCHED (err u205))
(define-constant ERR-SELF-BIDDING (err u206))
(define-constant ERR-BID-EXISTS (err u207))
(define-constant MAX-REQUESTS u1000)
(define-constant MAX-BIDS-PER-REQUEST u20)
(define-constant MIN-BUDGET u1)
(define-constant MAX-BUDGET u10000)

;; Data Variables
(define-data-var request-counter uint u0)
(define-data-var bid-counter uint u0)
(define-data-var match-counter uint u0)
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var total-active-requests uint u0)

;; Data Maps
(define-map service-requests
  { request-id: uint }
  {
    requester: principal,
    category-id: uint,
    title: (string-ascii 100),
    description: (string-ascii 300),
    budget-min: uint,
    budget-max: uint,
    timeline: (string-ascii 100),
    location: (string-ascii 100),
    requirements: (string-ascii 200),
    created-date: uint,
    deadline: uint,
    status: (string-ascii 20),
    bid-count: uint,
    matched-bid: (optional uint)
  }
)

(define-map service-bids
  { bid-id: uint }
  {
    bidder: principal,
    request-id: uint,
    proposed-rate: uint,
    timeline-estimate: (string-ascii 100),
    proposal: (string-ascii 300),
    portfolio-reference: (optional uint),
    created-date: uint,
    status: (string-ascii 20),
    selected: bool
  }
)

(define-map service-matches
  { match-id: uint }
  {
    request-id: uint,
    bid-id: uint,
    requester: principal,
    provider: principal,
    agreed-rate: uint,
    agreed-timeline: (string-ascii 100),
    match-date: uint,
    status: (string-ascii 20),
    completion-date: (optional uint),
    payment-released: bool
  }
)

(define-map request-bids
  { request-id: uint, bid-id: uint }
  {
    bid-date: uint,
    active: bool
  }
)

(define-map user-requests
  { user: principal, request-id: uint }
  {
    active: bool,
    created-date: uint
  }
)

(define-map user-bids
  { user: principal, bid-id: uint }
  {
    active: bool,
    created-date: uint
  }
)

(define-map matching-preferences
  { user: principal }
  {
    auto-match: bool,
    preferred-categories: (list 10 uint),
    max-distance: uint,
    min-rating: uint,
    notification-enabled: bool
  }
)

;; Private Functions

(define-private (get-next-request-id)
  (let (
    (current-id (var-get request-counter))
  )
    (var-set request-counter (+ current-id u1))
    current-id
  )
)

(define-private (get-next-bid-id)
  (let (
    (current-id (var-get bid-counter))
  )
    (var-set bid-counter (+ current-id u1))
    current-id
  )
)

(define-private (get-next-match-id)
  (let (
    (current-id (var-get match-counter))
  )
    (var-set match-counter (+ current-id u1))
    current-id
  )
)

(define-private (is-valid-budget (min-budget uint) (max-budget uint))
  (and 
    (>= min-budget MIN-BUDGET)
    (<= max-budget MAX-BUDGET)
    (<= min-budget max-budget)
  )
)

(define-private (calculate-match-score (request-id uint) (bid-id uint))
  ;; Simple scoring algorithm - can be enhanced
  (let (
    (request (unwrap! (map-get? service-requests { request-id: request-id }) u0))
    (bid (unwrap! (map-get? service-bids { bid-id: bid-id }) u0))
    (rate (get proposed-rate bid))
    (budget-min (get budget-min request))
    (budget-max (get budget-max request))
  )
    (if (and (>= rate budget-min) (<= rate budget-max))
      u100  ;; Perfect budget match
      (if (< rate budget-min)
        u80   ;; Below budget (good for requester)
        u60   ;; Above budget (may need negotiation)
      )
    )
  )
)

;; Public Functions

(define-public (create-service-request
    (category-id uint)
    (title (string-ascii 100))
    (description (string-ascii 300))
    (budget-min uint)
    (budget-max uint)
    (timeline (string-ascii 100))
    (location (string-ascii 100))
    (requirements (string-ascii 200))
    (deadline uint)
  )
  (let (
    (request-id (get-next-request-id))
    (requester tx-sender)
  )
    (asserts! (< request-id MAX-REQUESTS) (err u208))
    (asserts! (is-valid-budget budget-min budget-max) (err u209))
    (asserts! (> deadline block-height) (err u210))
    
    ;; Create the service request
    (map-set service-requests
      { request-id: request-id }
      {
        requester: requester,
        category-id: category-id,
        title: title,
        description: description,
        budget-min: budget-min,
        budget-max: budget-max,
        timeline: timeline,
        location: location,
        requirements: requirements,
        created-date: block-height,
        deadline: deadline,
        status: "open",
        bid-count: u0,
        matched-bid: none
      }
    )
    
    ;; Link request to user
    (map-set user-requests
      { user: requester, request-id: request-id }
      {
        active: true,
        created-date: block-height
      }
    )
    
    ;; Update active requests count
    (var-set total-active-requests (+ (var-get total-active-requests) u1))
    
    (ok request-id)
  )
)

(define-public (submit-bid
    (request-id uint)
    (proposed-rate uint)
    (timeline-estimate (string-ascii 100))
    (proposal (string-ascii 300))
    (portfolio-reference (optional uint))
  )
  (let (
    (bid-id (get-next-bid-id))
    (bidder tx-sender)
    (request (unwrap! (map-get? service-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND))
  )
    (asserts! (not (is-eq bidder (get requester request))) ERR-SELF-BIDDING)
    (asserts! (is-eq (get status request) "open") ERR-INVALID-STATUS)
    (asserts! (< (get bid-count request) MAX-BIDS-PER-REQUEST) (err u211))
    (asserts! (> (get deadline request) block-height) (err u212))
    (asserts! (is-none (map-get? request-bids { request-id: request-id, bid-id: bid-id })) ERR-BID-EXISTS)
    
    ;; Create the bid
    (map-set service-bids
      { bid-id: bid-id }
      {
        bidder: bidder,
        request-id: request-id,
        proposed-rate: proposed-rate,
        timeline-estimate: timeline-estimate,
        proposal: proposal,
        portfolio-reference: portfolio-reference,
        created-date: block-height,
        status: "pending",
        selected: false
      }
    )
    
    ;; Link bid to request
    (map-set request-bids
      { request-id: request-id, bid-id: bid-id }
      {
        bid-date: block-height,
        active: true
      }
    )
    
    ;; Link bid to user
    (map-set user-bids
      { user: bidder, bid-id: bid-id }
      {
        active: true,
        created-date: block-height
      }
    )
    
    ;; Update request bid count
    (map-set service-requests
      { request-id: request-id }
      (merge request {
        bid-count: (+ (get bid-count request) u1)
      })
    )
    
    (ok bid-id)
  )
)

(define-public (accept-bid (request-id uint) (bid-id uint))
  (let (
    (match-id (get-next-match-id))
    (request (unwrap! (map-get? service-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND))
    (bid (unwrap! (map-get? service-bids { bid-id: bid-id }) ERR-BID-NOT-FOUND))
    (requester (get requester request))
    (provider (get bidder bid))
  )
    (asserts! (is-eq tx-sender requester) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status request) "open") ERR-INVALID-STATUS)
    (asserts! (is-eq (get request-id bid) request-id) (err u213))
    (asserts! (is-eq (get status bid) "pending") ERR-INVALID-STATUS)
    
    ;; Create the match
    (map-set service-matches
      { match-id: match-id }
      {
        request-id: request-id,
        bid-id: bid-id,
        requester: requester,
        provider: provider,
        agreed-rate: (get proposed-rate bid),
        agreed-timeline: (get timeline-estimate bid),
        match-date: block-height,
        status: "matched",
        completion-date: none,
        payment-released: false
      }
    )
    
    ;; Update request status
    (map-set service-requests
      { request-id: request-id }
      (merge request {
        status: "matched",
        matched-bid: (some bid-id)
      })
    )
    
    ;; Update selected bid status
    (map-set service-bids
      { bid-id: bid-id }
      (merge bid {
        status: "accepted",
        selected: true
      })
    )
    
    ;; Decline other bids for this request
    ;; Note: In a full implementation, you'd iterate through all bids for this request
    
    (ok match-id)
  )
)

(define-public (update-match-status (match-id uint) (status (string-ascii 20)))
  (let (
    (match (unwrap! (map-get? service-matches { match-id: match-id }) ERR-MATCH-NOT-FOUND))
  )
    (asserts! (or 
      (is-eq tx-sender (get requester match))
      (is-eq tx-sender (get provider match))
      (is-eq tx-sender (var-get contract-admin))
    ) ERR-UNAUTHORIZED)
    
    (ok (map-set service-matches
      { match-id: match-id }
      (merge match {
        status: status
      })
    ))
  )
)

(define-public (complete-service (match-id uint))
  (let (
    (match (unwrap! (map-get? service-matches { match-id: match-id }) ERR-MATCH-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get provider match)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status match) "matched") ERR-INVALID-STATUS)
    
    (ok (map-set service-matches
      { match-id: match-id }
      (merge match {
        status: "completed",
        completion-date: (some block-height)
      })
    ))
  )
)

(define-public (cancel-request (request-id uint))
  (let (
    (request (unwrap! (map-get? service-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get requester request)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status request) "open") ERR-INVALID-STATUS)
    
    ;; Update request status
    (map-set service-requests
      { request-id: request-id }
      (merge request {
        status: "cancelled"
      })
    )
    
    ;; Update active requests count
    (var-set total-active-requests (- (var-get total-active-requests) u1))
    
    (ok request-id)
  )
)

(define-public (set-matching-preferences
    (auto-match bool)
    (preferred-categories (list 10 uint))
    (max-distance uint)
    (min-rating uint)
    (notification-enabled bool)
  )
  (let (
    (user tx-sender)
  )
    (ok (map-set matching-preferences
      { user: user }
      {
        auto-match: auto-match,
        preferred-categories: preferred-categories,
        max-distance: max-distance,
        min-rating: min-rating,
        notification-enabled: notification-enabled
      }
    ))
  )
)

(define-public (withdraw-bid (bid-id uint))
  (let (
    (bid (unwrap! (map-get? service-bids { bid-id: bid-id }) ERR-BID-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get bidder bid)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status bid) "pending") ERR-INVALID-STATUS)
    (asserts! (not (get selected bid)) (err u214))
    
    (ok (map-set service-bids
      { bid-id: bid-id }
      (merge bid {
        status: "withdrawn"
      })
    ))
  )
)

;; Read-only functions

(define-read-only (get-service-request (request-id uint))
  (map-get? service-requests { request-id: request-id })
)

(define-read-only (get-service-bid (bid-id uint))
  (map-get? service-bids { bid-id: bid-id })
)

(define-read-only (get-service-match (match-id uint))
  (map-get? service-matches { match-id: match-id })
)

(define-read-only (get-request-bid-link (request-id uint) (bid-id uint))
  (map-get? request-bids { request-id: request-id, bid-id: bid-id })
)

(define-read-only (get-user-request-link (user principal) (request-id uint))
  (map-get? user-requests { user: user, request-id: request-id })
)

(define-read-only (get-user-bid-link (user principal) (bid-id uint))
  (map-get? user-bids { user: user, bid-id: bid-id })
)

(define-read-only (get-matching-preferences (user principal))
  (map-get? matching-preferences { user: user })
)

(define-read-only (get-match-score (request-id uint) (bid-id uint))
  (calculate-match-score request-id bid-id)
)

(define-read-only (get-total-requests)
  (var-get request-counter)
)

(define-read-only (get-total-bids)
  (var-get bid-counter)
)

(define-read-only (get-total-matches)
  (var-get match-counter)
)

(define-read-only (get-active-requests)
  (var-get total-active-requests)
)
