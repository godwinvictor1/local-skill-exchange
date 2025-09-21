;; Local Skill Exchange - Skill Registration Contract
;; Register available skills and service offerings in the community

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-SKILL-NOT-FOUND (err u101))
(define-constant ERR-USER-NOT-FOUND (err u102))
(define-constant ERR-SKILL-ALREADY-EXISTS (err u103))
(define-constant ERR-INVALID-PROFICIENCY (err u104))
(define-constant ERR-INVALID-RATE (err u105))
(define-constant ERR-CATEGORY-NOT-FOUND (err u106))
(define-constant MAX-SKILLS-PER-USER u50)
(define-constant MAX-SKILL-CATEGORIES u20)
(define-constant MAX-PROFICIENCY-LEVEL u5)
(define-constant MIN-HOURLY-RATE u1)
(define-constant MAX-HOURLY-RATE u1000)

;; Data Variables
(define-data-var skill-counter uint u0)
(define-data-var category-counter uint u0)
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var total-registered-users uint u0)

;; Data Maps
(define-map skill-categories
  { category-id: uint }
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    active: bool,
    skill-count: uint,
    created-date: uint
  }
)

(define-map user-profiles
  { user: principal }
  {
    display-name: (string-ascii 100),
    bio: (string-ascii 300),
    location: (string-ascii 100),
    contact-info: (string-ascii 200),
    registration-date: uint,
    total-skills: uint,
    verified: bool,
    active: bool
  }
)

(define-map skills
  { skill-id: uint }
  {
    provider: principal,
    category-id: uint,
    skill-name: (string-ascii 100),
    description: (string-ascii 300),
    proficiency-level: uint,
    hourly-rate: uint,
    availability: (string-ascii 100),
    portfolio-link: (optional (string-ascii 200)),
    created-date: uint,
    last-updated: uint,
    active: bool,
    endorsement-count: uint
  }
)

(define-map user-skills
  { user: principal, skill-id: uint }
  {
    active: bool,
    featured: bool,
    priority: uint
  }
)

(define-map skill-endorsements
  { skill-id: uint, endorser: principal }
  {
    endorsement-date: uint,
    comment: (string-ascii 200),
    rating: uint
  }
)

(define-map skill-portfolios
  { skill-id: uint, portfolio-id: uint }
  {
    title: (string-ascii 100),
    description: (string-ascii 300),
    completion-date: uint,
    client-reference: (optional principal),
    portfolio-url: (optional (string-ascii 200))
  }
)

(define-map category-stats
  { category-id: uint }
  {
    total-providers: uint,
    average-rate: uint,
    total-endorsements: uint,
    last-updated: uint
  }
)

;; Private Functions

(define-private (get-next-skill-id)
  (let (
    (current-id (var-get skill-counter))
  )
    (var-set skill-counter (+ current-id u1))
    current-id
  )
)

(define-private (get-next-category-id)
  (let (
    (current-id (var-get category-counter))
  )
    (var-set category-counter (+ current-id u1))
    current-id
  )
)

(define-private (is-valid-proficiency (level uint))
  (and (>= level u1) (<= level MAX-PROFICIENCY-LEVEL))
)

(define-private (is-valid-rate (rate uint))
  (and (>= rate MIN-HOURLY-RATE) (<= rate MAX-HOURLY-RATE))
)

(define-private (update-category-stats (category-id uint))
  (let (
    (current-stats (default-to
      { total-providers: u0, average-rate: u0, total-endorsements: u0, last-updated: u0 }
      (map-get? category-stats { category-id: category-id })
    ))
  )
    (map-set category-stats
      { category-id: category-id }
      (merge current-stats {
        last-updated: block-height
      })
    )
  )
)

(define-private (user-skill-count (user principal))
  (match (map-get? user-profiles { user: user })
    profile (get total-skills profile)
    u0
  )
)

;; Public Functions

(define-public (create-skill-category (name (string-ascii 50)) (description (string-ascii 200)))
  (let (
    (category-id (get-next-category-id))
  )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (< category-id MAX-SKILL-CATEGORIES) (err u107))
    
    (ok (map-set skill-categories
      { category-id: category-id }
      {
        name: name,
        description: description,
        active: true,
        skill-count: u0,
        created-date: block-height
      }
    ))
  )
)

(define-public (register-user 
    (display-name (string-ascii 100)) 
    (bio (string-ascii 300)) 
    (location (string-ascii 100))
    (contact-info (string-ascii 200))
  )
  (let (
    (user tx-sender)
  )
    (asserts! (is-none (map-get? user-profiles { user: user })) (err u108))
    
    ;; Create user profile
    (map-set user-profiles
      { user: user }
      {
        display-name: display-name,
        bio: bio,
        location: location,
        contact-info: contact-info,
        registration-date: block-height,
        total-skills: u0,
        verified: false,
        active: true
      }
    )
    
    ;; Update total registered users
    (var-set total-registered-users (+ (var-get total-registered-users) u1))
    
    (ok user)
  )
)

(define-public (register-skill
    (category-id uint)
    (skill-name (string-ascii 100))
    (description (string-ascii 300))
    (proficiency-level uint)
    (hourly-rate uint)
    (availability (string-ascii 100))
    (portfolio-link (optional (string-ascii 200)))
  )
  (let (
    (skill-id (get-next-skill-id))
    (provider tx-sender)
    (user-profile (unwrap! (map-get? user-profiles { user: provider }) ERR-USER-NOT-FOUND))
    (category (unwrap! (map-get? skill-categories { category-id: category-id }) ERR-CATEGORY-NOT-FOUND))
  )
    (asserts! (< (user-skill-count provider) MAX-SKILLS-PER-USER) (err u109))
    (asserts! (is-valid-proficiency proficiency-level) ERR-INVALID-PROFICIENCY)
    (asserts! (is-valid-rate hourly-rate) ERR-INVALID-RATE)
    (asserts! (get active category) ERR-CATEGORY-NOT-FOUND)
    
    ;; Register the skill
    (map-set skills
      { skill-id: skill-id }
      {
        provider: provider,
        category-id: category-id,
        skill-name: skill-name,
        description: description,
        proficiency-level: proficiency-level,
        hourly-rate: hourly-rate,
        availability: availability,
        portfolio-link: portfolio-link,
        created-date: block-height,
        last-updated: block-height,
        active: true,
        endorsement-count: u0
      }
    )
    
    ;; Link skill to user
    (map-set user-skills
      { user: provider, skill-id: skill-id }
      {
        active: true,
        featured: false,
        priority: u0
      }
    )
    
    ;; Update user profile
    (map-set user-profiles
      { user: provider }
      (merge user-profile {
        total-skills: (+ (get total-skills user-profile) u1)
      })
    )
    
    ;; Update category stats
    (update-category-stats category-id)
    
    (ok skill-id)
  )
)

(define-public (update-skill
    (skill-id uint)
    (description (string-ascii 300))
    (proficiency-level uint)
    (hourly-rate uint)
    (availability (string-ascii 100))
    (portfolio-link (optional (string-ascii 200)))
  )
  (let (
    (skill-info (unwrap! (map-get? skills { skill-id: skill-id }) ERR-SKILL-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get provider skill-info)) ERR-UNAUTHORIZED)
    (asserts! (is-valid-proficiency proficiency-level) ERR-INVALID-PROFICIENCY)
    (asserts! (is-valid-rate hourly-rate) ERR-INVALID-RATE)
    
    (ok (map-set skills
      { skill-id: skill-id }
      (merge skill-info {
        description: description,
        proficiency-level: proficiency-level,
        hourly-rate: hourly-rate,
        availability: availability,
        portfolio-link: portfolio-link,
        last-updated: block-height
      })
    ))
  )
)

(define-public (endorse-skill (skill-id uint) (rating uint) (comment (string-ascii 200)))
  (let (
    (skill-info (unwrap! (map-get? skills { skill-id: skill-id }) ERR-SKILL-NOT-FOUND))
    (endorser tx-sender)
  )
    (asserts! (not (is-eq endorser (get provider skill-info))) (err u110))
    (asserts! (<= rating u5) (err u111))
    (asserts! (is-none (map-get? skill-endorsements { skill-id: skill-id, endorser: endorser })) (err u112))
    
    ;; Record endorsement
    (map-set skill-endorsements
      { skill-id: skill-id, endorser: endorser }
      {
        endorsement-date: block-height,
        comment: comment,
        rating: rating
      }
    )
    
    ;; Update skill endorsement count
    (map-set skills
      { skill-id: skill-id }
      (merge skill-info {
        endorsement-count: (+ (get endorsement-count skill-info) u1)
      })
    )
    
    (ok skill-id)
  )
)

(define-public (toggle-skill-status (skill-id uint))
  (let (
    (skill-info (unwrap! (map-get? skills { skill-id: skill-id }) ERR-SKILL-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get provider skill-info)) ERR-UNAUTHORIZED)
    
    (ok (map-set skills
      { skill-id: skill-id }
      (merge skill-info {
        active: (not (get active skill-info)),
        last-updated: block-height
      })
    ))
  )
)

(define-public (update-user-profile
    (display-name (string-ascii 100))
    (bio (string-ascii 300))
    (location (string-ascii 100))
    (contact-info (string-ascii 200))
  )
  (let (
    (user tx-sender)
    (profile (unwrap! (map-get? user-profiles { user: user }) ERR-USER-NOT-FOUND))
  )
    (ok (map-set user-profiles
      { user: user }
      (merge profile {
        display-name: display-name,
        bio: bio,
        location: location,
        contact-info: contact-info
      })
    ))
  )
)

(define-public (verify-user (user principal))
  (let (
    (profile (unwrap! (map-get? user-profiles { user: user }) ERR-USER-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    
    (ok (map-set user-profiles
      { user: user }
      (merge profile {
        verified: true
      })
    ))
  )
)

;; Read-only functions

(define-read-only (get-skill (skill-id uint))
  (map-get? skills { skill-id: skill-id })
)

(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles { user: user })
)

(define-read-only (get-skill-category (category-id uint))
  (map-get? skill-categories { category-id: category-id })
)

(define-read-only (get-skill-endorsement (skill-id uint) (endorser principal))
  (map-get? skill-endorsements { skill-id: skill-id, endorser: endorser })
)

(define-read-only (get-user-skill-link (user principal) (skill-id uint))
  (map-get? user-skills { user: user, skill-id: skill-id })
)

(define-read-only (get-category-stats (category-id uint))
  (map-get? category-stats { category-id: category-id })
)

(define-read-only (get-total-registered-users)
  (var-get total-registered-users)
)

(define-read-only (get-total-skills)
  (var-get skill-counter)
)

(define-read-only (get-total-categories)
  (var-get category-counter)
)
