;; Local Skill Exchange - Reputation System Contract
;; Community-driven reputation scoring for service quality

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u300))
(define-constant ERR-REVIEW-NOT-FOUND (err u301))
(define-constant ERR-USER-NOT-FOUND (err u302))
(define-constant ERR-INVALID-RATING (err u303))
(define-constant ERR-SELF-REVIEW (err u304))
(define-constant ERR-DUPLICATE-REVIEW (err u305))
(define-constant ERR-DISPUTE-NOT-FOUND (err u306))
(define-constant ERR-INVALID-DISPUTE-STATUS (err u307))
(define-constant MAX-RATING u5)
(define-constant MIN-RATING u1)
(define-constant REPUTATION-DECAY-RATE u95) ;; 95% retention per period
(define-constant MIN-REVIEWS-FOR-TRUST u3)
(define-constant DISPUTE-RESOLUTION_PERIOD u1440) ;; ~10 days in blocks

;; Data Variables
(define-data-var review-counter uint u0)
(define-data-var dispute-counter uint u0)
(define-data-var trust-score-period uint u1)
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var total-reviews uint u0)

;; Data Maps
(define-map user-reputation
  { user: principal }
  {
    overall-rating: uint,
    total-reviews: uint,
    total-rating-sum: uint,
    trust-score: uint,
    verified-reviews: uint,
    last-updated: uint,
    reputation-level: (string-ascii 20),
    badges: (list 10 (string-ascii 30))
  }
)

(define-map service-reviews
  { review-id: uint }
  {
    reviewer: principal,
    reviewee: principal,
    service-match-id: uint,
    rating: uint,
    comment: (string-ascii 500),
    review-date: uint,
    verified: bool,
    helpful-votes: uint,
    report-count: uint,
    status: (string-ascii 20)
  }
)

(define-map review-helpfulness
  { review-id: uint, voter: principal }
  {
    vote-date: uint,
    helpful: bool
  }
)

(define-map review-reports
  { review-id: uint, reporter: principal }
  {
    report-date: uint,
    reason: (string-ascii 200),
    status: (string-ascii 20)
  }
)

(define-map user-disputes
  { dispute-id: uint }
  {
    complainant: principal,
    respondent: principal,
    review-id: uint,
    dispute-reason: (string-ascii 300),
    evidence: (string-ascii 500),
    filed-date: uint,
    status: (string-ascii 20),
    resolution: (optional (string-ascii 300)),
    mediator: (optional principal),
    resolution-date: (optional uint)
  }
)

(define-map reputation-categories
  { user: principal, category-id: uint }
  {
    category-rating: uint,
    category-reviews: uint,
    specialization-level: uint,
    last-service-date: uint
  }
)

(define-map trust-network
  { trustor: principal, trustee: principal }
  {
    trust-level: uint,
    established-date: uint,
    interaction-count: uint,
    last-interaction: uint
  }
)

(define-map reputation-history
  { user: principal, period: uint }
  {
    period-rating: uint,
    period-reviews: uint,
    trust-score: uint,
    period-start: uint
  }
)

;; Private Functions

(define-private (get-next-review-id)
  (let (
    (current-id (var-get review-counter))
  )
    (var-set review-counter (+ current-id u1))
    current-id
  )
)

(define-private (get-next-dispute-id)
  (let (
    (current-id (var-get dispute-counter))
  )
    (var-set dispute-counter (+ current-id u1))
    current-id
  )
)

(define-private (is-valid-rating (rating uint))
  (and (>= rating MIN-RATING) (<= rating MAX-RATING))
)

(define-private (calculate-trust-score (user principal))
  (let (
    (reputation (default-to
      { overall-rating: u0, total-reviews: u0, total-rating-sum: u0, trust-score: u0, verified-reviews: u0, last-updated: u0, reputation-level: "newcomer", badges: (list) }
      (map-get? user-reputation { user: user })
    ))
    (review-count (get total-reviews reputation))
    (verified-count (get verified-reviews reputation))
    (avg-rating (if (> review-count u0) 
                   (/ (get total-rating-sum reputation) review-count)
                   u0))
  )
    (if (>= review-count MIN-REVIEWS-FOR-TRUST)
      (+ (* avg-rating u20) (* verified-count u10) (if (<= review-count u50) review-count u50))
      u0
    )
  )
)

(define-private (get-reputation-level (trust-score uint))
  (if (>= trust-score u200)
    "expert"
    (if (>= trust-score u150)
      "experienced"
      (if (>= trust-score u100)
        "skilled"
        (if (>= trust-score u50)
          "developing"
          "newcomer"
        )
      )
    )
  )
)

(define-private (update-user-reputation (user principal) (new-rating uint))
  (let (
    (current-reputation (default-to
      { overall-rating: u0, total-reviews: u0, total-rating-sum: u0, trust-score: u0, verified-reviews: u0, last-updated: u0, reputation-level: "newcomer", badges: (list) }
      (map-get? user-reputation { user: user })
    ))
    (new-total-reviews (+ (get total-reviews current-reputation) u1))
    (new-rating-sum (+ (get total-rating-sum current-reputation) new-rating))
    (new-overall-rating (/ new-rating-sum new-total-reviews))
    (new-trust-score (calculate-trust-score user))
    (new-level (get-reputation-level new-trust-score))
  )
    (map-set user-reputation
      { user: user }
      (merge current-reputation {
        overall-rating: new-overall-rating,
        total-reviews: new-total-reviews,
        total-rating-sum: new-rating-sum,
        trust-score: new-trust-score,
        last-updated: block-height,
        reputation-level: new-level
      })
    )
  )
)

;; Public Functions

(define-public (submit-review
    (reviewee principal)
    (service-match-id uint)
    (rating uint)
    (comment (string-ascii 500))
  )
  (let (
    (review-id (get-next-review-id))
    (reviewer tx-sender)
  )
    (asserts! (not (is-eq reviewer reviewee)) ERR-SELF-REVIEW)
    (asserts! (is-valid-rating rating) ERR-INVALID-RATING)
    (asserts! (is-none (map-get? service-reviews { review-id: review-id })) ERR-DUPLICATE-REVIEW)
    
    ;; Create the review
    (map-set service-reviews
      { review-id: review-id }
      {
        reviewer: reviewer,
        reviewee: reviewee,
        service-match-id: service-match-id,
        rating: rating,
        comment: comment,
        review-date: block-height,
        verified: false,
        helpful-votes: u0,
        report-count: u0,
        status: "active"
      }
    )
    
    ;; Update reviewee's reputation
    (update-user-reputation reviewee rating)
    
    ;; Update total reviews counter
    (var-set total-reviews (+ (var-get total-reviews) u1))
    
    (ok review-id)
  )
)

(define-public (verify-review (review-id uint))
  (let (
    (review (unwrap! (map-get? service-reviews { review-id: review-id }) ERR-REVIEW-NOT-FOUND))
    (reviewee (get reviewee review))
  )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    
    ;; Mark review as verified
    (map-set service-reviews
      { review-id: review-id }
      (merge review {
        verified: true
      })
    )
    
    ;; Update reviewee's verified review count
    (let (
      (reputation (unwrap! (map-get? user-reputation { user: reviewee }) ERR-USER-NOT-FOUND))
    )
      (map-set user-reputation
        { user: reviewee }
        (merge reputation {
          verified-reviews: (+ (get verified-reviews reputation) u1),
          trust-score: (calculate-trust-score reviewee)
        })
      )
    )
    
    (ok review-id)
  )
)

(define-public (vote-review-helpful (review-id uint) (helpful bool))
  (let (
    (voter tx-sender)
    (review (unwrap! (map-get? service-reviews { review-id: review-id }) ERR-REVIEW-NOT-FOUND))
  )
    (asserts! (not (is-eq voter (get reviewer review))) (err u308))
    (asserts! (is-none (map-get? review-helpfulness { review-id: review-id, voter: voter })) (err u309))
    
    ;; Record the vote
    (map-set review-helpfulness
      { review-id: review-id, voter: voter }
      {
        vote-date: block-height,
        helpful: helpful
      }
    )
    
    ;; Update review helpful votes count if positive
    (if helpful
      (map-set service-reviews
        { review-id: review-id }
        (merge review {
          helpful-votes: (+ (get helpful-votes review) u1)
        })
      )
      true
    )
    
    (ok review-id)
  )
)

(define-public (report-review (review-id uint) (reason (string-ascii 200)))
  (let (
    (reporter tx-sender)
    (review (unwrap! (map-get? service-reviews { review-id: review-id }) ERR-REVIEW-NOT-FOUND))
  )
    (asserts! (not (is-eq reporter (get reviewer review))) (err u310))
    (asserts! (is-none (map-get? review-reports { review-id: review-id, reporter: reporter })) (err u311))
    
    ;; Record the report
    (map-set review-reports
      { review-id: review-id, reporter: reporter }
      {
        report-date: block-height,
        reason: reason,
        status: "pending"
      }
    )
    
    ;; Update review report count
    (map-set service-reviews
      { review-id: review-id }
      (merge review {
        report-count: (+ (get report-count review) u1)
      })
    )
    
    (ok review-id)
  )
)

(define-public (file-dispute
    (respondent principal)
    (review-id uint)
    (dispute-reason (string-ascii 300))
    (evidence (string-ascii 500))
  )
  (let (
    (dispute-id (get-next-dispute-id))
    (complainant tx-sender)
  )
    (asserts! (not (is-eq complainant respondent)) (err u312))
    
    ;; Create the dispute
    (map-set user-disputes
      { dispute-id: dispute-id }
      {
        complainant: complainant,
        respondent: respondent,
        review-id: review-id,
        dispute-reason: dispute-reason,
        evidence: evidence,
        filed-date: block-height,
        status: "open",
        resolution: none,
        mediator: none,
        resolution-date: none
      }
    )
    
    (ok dispute-id)
  )
)

(define-public (resolve-dispute
    (dispute-id uint)
    (resolution (string-ascii 300))
    (mediator principal)
  )
  (let (
    (dispute (unwrap! (map-get? user-disputes { dispute-id: dispute-id }) ERR-DISPUTE-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status dispute) "open") ERR-INVALID-DISPUTE-STATUS)
    
    (ok (map-set user-disputes
      { dispute-id: dispute-id }
      (merge dispute {
        status: "resolved",
        resolution: (some resolution),
        mediator: (some mediator),
        resolution-date: (some block-height)
      })
    ))
  )
)

(define-public (establish-trust (trustee principal) (trust-level uint))
  (let (
    (trustor tx-sender)
  )
    (asserts! (not (is-eq trustor trustee)) (err u313))
    (asserts! (<= trust-level u5) (err u314))
    
    ;; Create or update trust relationship
    (let (
      (existing-trust (map-get? trust-network { trustor: trustor, trustee: trustee }))
    )
      (match existing-trust
        trust-info (map-set trust-network
          { trustor: trustor, trustee: trustee }
          (merge trust-info {
            trust-level: trust-level,
            interaction-count: (+ (get interaction-count trust-info) u1),
            last-interaction: block-height
          })
        )
        (map-set trust-network
          { trustor: trustor, trustee: trustee }
          {
            trust-level: trust-level,
            established-date: block-height,
            interaction-count: u1,
            last-interaction: block-height
          }
        )
      )
    )
    
    (ok trustee)
  )
)

(define-public (update-category-reputation
    (user principal)
    (category-id uint)
    (rating uint)
    (specialization-level uint)
  )
  (let (
    (current-category (default-to
      { category-rating: u0, category-reviews: u0, specialization-level: u0, last-service-date: u0 }
      (map-get? reputation-categories { user: user, category-id: category-id })
    ))
    (new-review-count (+ (get category-reviews current-category) u1))
    (current-sum (* (get category-rating current-category) (get category-reviews current-category)))
    (new-rating (/ (+ current-sum rating) new-review-count))
  )
    (asserts! (is-valid-rating rating) ERR-INVALID-RATING)
    
    (ok (map-set reputation-categories
      { user: user, category-id: category-id }
      {
        category-rating: new-rating,
        category-reviews: new-review-count,
        specialization-level: specialization-level,
        last-service-date: block-height
      }
    ))
  )
)

(define-public (award-badge (user principal) (badge (string-ascii 30)))
  (let (
    (reputation (unwrap! (map-get? user-reputation { user: user }) ERR-USER-NOT-FOUND))
    (current-badges (get badges reputation))
  )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    
    ;; Add badge if not already present
    (if (is-none (index-of current-badges badge))
      (ok (map-set user-reputation
        { user: user }
        (merge reputation {
          badges: (unwrap! (as-max-len? (append current-badges badge) u10) (err u315))
        })
      ))
      (ok false)
    )
  )
)

;; Read-only functions

(define-read-only (get-user-reputation (user principal))
  (map-get? user-reputation { user: user })
)

(define-read-only (get-service-review (review-id uint))
  (map-get? service-reviews { review-id: review-id })
)

(define-read-only (get-review-helpfulness (review-id uint) (voter principal))
  (map-get? review-helpfulness { review-id: review-id, voter: voter })
)

(define-read-only (get-review-report (review-id uint) (reporter principal))
  (map-get? review-reports { review-id: review-id, reporter: reporter })
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? user-disputes { dispute-id: dispute-id })
)

(define-read-only (get-trust-relationship (trustor principal) (trustee principal))
  (map-get? trust-network { trustor: trustor, trustee: trustee })
)

(define-read-only (get-category-reputation (user principal) (category-id uint))
  (map-get? reputation-categories { user: user, category-id: category-id })
)

(define-read-only (get-reputation-history (user principal) (period uint))
  (map-get? reputation-history { user: user, period: period })
)

(define-read-only (calculate-user-trust-score (user principal))
  (calculate-trust-score user)
)

(define-read-only (get-total-reviews)
  (var-get total-reviews)
)

(define-read-only (get-total-disputes)
  (var-get dispute-counter)
)
