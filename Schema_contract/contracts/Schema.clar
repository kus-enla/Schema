;; Schema - Business Model IP Protection
;; Timestamps innovative operational frameworks and process patents before market entry.
;; Provides an immutable, on-chain record of business schema registrations,
;; ownership transfers, licensing, and dispute tracking.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER             (err u100))
(define-constant ERR-NOT-AUTHORIZED        (err u101))
(define-constant ERR-SCHEMA-NOT-FOUND      (err u102))
(define-constant ERR-SCHEMA-ALREADY-EXISTS (err u103))
(define-constant ERR-INVALID-STATUS        (err u104))
(define-constant ERR-INVALID-INPUT         (err u105))
(define-constant ERR-LICENSE-NOT-FOUND     (err u106))
(define-constant ERR-LICENSE-EXPIRED       (err u107))
(define-constant ERR-DISPUTE-NOT-FOUND     (err u108))
(define-constant ERR-ALREADY-DISPUTED      (err u109))
(define-constant ERR-NOT-CONTRACT-OWNER    (err u110))
(define-constant ERR-SCHEMA-REVOKED        (err u111))
(define-constant ERR-FEE-TRANSFER-FAILED   (err u112))

;; Schema status codes
(define-constant STATUS-ACTIVE   u1)
(define-constant STATUS-PENDING  u2)
(define-constant STATUS-REVOKED  u3)

;; Dispute status codes
(define-constant DISPUTE-OPEN     u1)
(define-constant DISPUTE-RESOLVED u2)
(define-constant DISPUTE-REJECTED u3)

;; Registration fee in micro-STX (0.5 STX)
(define-constant REGISTRATION-FEE u500000)

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var schema-nonce      uint u0)
(define-data-var license-nonce     uint u0)
(define-data-var dispute-nonce     uint u0)
(define-data-var total-registered  uint u0)
(define-data-var total-licensed    uint u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Core schema registry
(define-map schemas
  { schema-id: uint }
  {
    owner:           principal,
    title:           (string-ascii 100),
    category:        (string-ascii 50),
    ;; SHA-256 hex digest of the full framework document
    content-hash:    (string-ascii 64),
    ;; Optional short description
    description:     (string-ascii 256),
    status:          uint,
    ;; Block height at registration - used as timestamp proof
    registered-at:   uint,
    ;; Block height of last update
    updated-at:      uint,
    ;; Number of active licenses issued
    license-count:   uint,
    ;; Number of times ownership has changed
    transfer-count:  uint
  }
)

;; Fast lookup: owner -> list of schema IDs (up to 50 per owner)
(define-map owner-schemas
  { owner: principal }
  { schema-ids: (list 50 uint) }
)

;; Content-hash uniqueness index
(define-map hash-index
  { content-hash: (string-ascii 64) }
  { schema-id: uint }
)

;; Licensing records
(define-map licenses
  { license-id: uint }
  {
    schema-id:    uint,
    licensee:     principal,
    grantor:      principal,
    ;; Block height when the license expires (0 = perpetual)
    expires-at:   uint,
    issued-at:    uint,
    royalty-bps:  uint,   ;; basis points (0-10000)
    is-exclusive: bool,
    is-active:    bool
  }
)

;; Per-schema license list
(define-map schema-licenses
  { schema-id: uint }
  { license-ids: (list 20 uint) }
)

;; Dispute records
(define-map disputes
  { dispute-id: uint }
  {
    schema-id:       uint,
    claimant:        principal,
    respondent:      principal,
    ;; SHA-256 of supporting evidence document
    evidence-hash:   (string-ascii 64),
    description:     (string-ascii 256),
    status:          uint,
    filed-at:        uint,
    resolved-at:     uint,
    resolution-note: (string-ascii 256)
  }
)

;; Per-schema dispute list
(define-map schema-disputes
  { schema-id: uint }
  { dispute-ids: (list 10 uint) }
)

;; Ownership transfer history (last 5 transfers per schema)
(define-map transfer-history
  { schema-id: uint }
  {
    transfers: (list 5 {
      from:        principal,
      to:          principal,
      transferred: uint
    })
  }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (get-next-schema-id)
  (let ((next (+ (var-get schema-nonce) u1)))
    (var-set schema-nonce next)
    next
  )
)

(define-private (get-next-license-id)
  (let ((next (+ (var-get license-nonce) u1)))
    (var-set license-nonce next)
    next
  )
)

(define-private (get-next-dispute-id)
  (let ((next (+ (var-get dispute-nonce) u1)))
    (var-set dispute-nonce next)
    next
  )
)

;; Append a schema-id to an owner's list; create new list if absent.
(define-private (add-schema-to-owner (owner principal) (schema-id uint))
  (let ((current (default-to { schema-ids: (list) }
                    (map-get? owner-schemas { owner: owner }))))
    (map-set owner-schemas
      { owner: owner }
      { schema-ids: (unwrap-panic
          (as-max-len?
            (append (get schema-ids current) schema-id)
            u50)) }
    )
  )
)

;; Append a license-id to a schema's license list.
(define-private (add-license-to-schema (schema-id uint) (license-id uint))
  (let ((current (default-to { license-ids: (list) }
                    (map-get? schema-licenses { schema-id: schema-id }))))
    (map-set schema-licenses
      { schema-id: schema-id }
      { license-ids: (unwrap-panic
          (as-max-len?
            (append (get license-ids current) license-id)
            u20)) }
    )
  )
)

;; Append a dispute-id to a schema's dispute list.
(define-private (add-dispute-to-schema (schema-id uint) (dispute-id uint))
  (let ((current (default-to { dispute-ids: (list) }
                    (map-get? schema-disputes { schema-id: schema-id }))))
    (map-set schema-disputes
      { schema-id: schema-id }
      { dispute-ids: (unwrap-panic
          (as-max-len?
            (append (get dispute-ids current) dispute-id)
            u10)) }
    )
  )
)

;; Append a transfer record (keep last 5).
(define-private (record-transfer (schema-id uint) (from principal) (to principal))
  (let (
    (history (default-to { transfers: (list) }
                (map-get? transfer-history { schema-id: schema-id })))
    (new-entry { from: from, to: to, transferred: stacks-block-height })
  )
    (map-set transfer-history
      { schema-id: schema-id }
      { transfers: (unwrap-panic
          (as-max-len?
            (append (get transfers history) new-entry)
            u5)) }
    )
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS
;; ============================================================

;; ------------------------------------------------------------
;; Register a new business schema / process patent
;; ------------------------------------------------------------
;; Callers pay REGISTRATION-FEE to the contract owner.
;; The current block height serves as the authoritative timestamp.
(define-public (register-schema
    (title        (string-ascii 100))
    (category     (string-ascii 50))
    (content-hash (string-ascii 64))
    (description  (string-ascii 256))
  )
  (let (
    (schema-id      (get-next-schema-id))
    (current-height stacks-block-height)
  )
    ;; Validate inputs are non-empty
    (asserts! (> (len title) u0)        ERR-INVALID-INPUT)
    (asserts! (> (len category) u0)     ERR-INVALID-INPUT)
    (asserts! (> (len content-hash) u0) ERR-INVALID-INPUT)

    ;; Enforce content-hash uniqueness
    (asserts! (is-none (map-get? hash-index { content-hash: content-hash }))
              ERR-SCHEMA-ALREADY-EXISTS)

    ;; Collect registration fee
    (try! (stx-transfer? REGISTRATION-FEE tx-sender CONTRACT-OWNER))

    ;; Persist schema record
    (map-set schemas
      { schema-id: schema-id }
      {
        owner:          tx-sender,
        title:          title,
        category:       category,
        content-hash:   content-hash,
        description:    description,
        status:         STATUS-ACTIVE,
        registered-at:  current-height,
        updated-at:     current-height,
        license-count:  u0,
        transfer-count: u0
      }
    )

    ;; Update indexes
    (map-set hash-index { content-hash: content-hash } { schema-id: schema-id })
    (add-schema-to-owner tx-sender schema-id)
    (var-set total-registered (+ (var-get total-registered) u1))

    (ok schema-id)
  )
)

;; ------------------------------------------------------------
;; Update the description or category of an existing schema
;; (content-hash is immutable once registered)
;; ------------------------------------------------------------
(define-public (update-schema
    (schema-id   uint)
    (category    (string-ascii 50))
    (description (string-ascii 256))
  )
  (let ((schema (unwrap! (map-get? schemas { schema-id: schema-id })
                          ERR-SCHEMA-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner schema)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status schema) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (asserts! (> (len category) u0) ERR-INVALID-INPUT)

    (map-set schemas
      { schema-id: schema-id }
      (merge schema {
        category:    category,
        description: description,
        updated-at:  stacks-block-height
      })
    )
    (ok true)
  )
)

;; ------------------------------------------------------------
;; Transfer ownership of a schema to a new principal
;; ------------------------------------------------------------
(define-public (transfer-schema (schema-id uint) (new-owner principal))
  (let ((schema (unwrap! (map-get? schemas { schema-id: schema-id })
                          ERR-SCHEMA-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner schema)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status schema) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (asserts! (not (is-eq new-owner tx-sender)) ERR-INVALID-INPUT)

    ;; Record the transfer in history before updating
    (record-transfer schema-id tx-sender new-owner)

    (map-set schemas
      { schema-id: schema-id }
      (merge schema {
        owner:          new-owner,
        updated-at:     stacks-block-height,
        transfer-count: (+ (get transfer-count schema) u1)
      })
    )

    ;; Update owner index for new owner
    (add-schema-to-owner new-owner schema-id)

    (ok true)
  )
)

;; ------------------------------------------------------------
;; Revoke a schema (owner or contract admin)
;; Once revoked the schema cannot be re-activated.
;; ------------------------------------------------------------
(define-public (revoke-schema (schema-id uint))
  (let ((schema (unwrap! (map-get? schemas { schema-id: schema-id })
                          ERR-SCHEMA-NOT-FOUND)))
    (asserts!
      (or (is-eq tx-sender (get owner schema)) (is-contract-owner))
      ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq (get status schema) STATUS-REVOKED))
              ERR-SCHEMA-REVOKED)

    (map-set schemas
      { schema-id: schema-id }
      (merge schema {
        status:     STATUS-REVOKED,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

;; ------------------------------------------------------------
;; Issue a license for a schema to a licensee
;; ------------------------------------------------------------
;; expires-in: number of blocks until expiry (0 = perpetual)
;; royalty-bps: royalty in basis points (0-10000)
;; is-exclusive: whether the license is exclusive
(define-public (issue-license
    (schema-id    uint)
    (licensee     principal)
    (expires-in   uint)
    (royalty-bps  uint)
    (is-exclusive bool)
  )
  (let (
    (schema     (unwrap! (map-get? schemas { schema-id: schema-id })
                          ERR-SCHEMA-NOT-FOUND))
    (license-id (get-next-license-id))
    (expires-at (if (is-eq expires-in u0)
                    u0
                    (+ stacks-block-height expires-in)))
  )
    (asserts! (is-eq tx-sender (get owner schema)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status schema) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (asserts! (<= royalty-bps u10000) ERR-INVALID-INPUT)
    (asserts! (not (is-eq licensee tx-sender)) ERR-INVALID-INPUT)

    (map-set licenses
      { license-id: license-id }
      {
        schema-id:    schema-id,
        licensee:     licensee,
        grantor:      tx-sender,
        expires-at:   expires-at,
        issued-at:    stacks-block-height,
        royalty-bps:  royalty-bps,
        is-exclusive: is-exclusive,
        is-active:    true
      }
    )

    ;; Update per-schema license list and license counter
    (add-license-to-schema schema-id license-id)
    (map-set schemas
      { schema-id: schema-id }
      (merge schema {
        license-count: (+ (get license-count schema) u1),
        updated-at:    stacks-block-height
      })
    )

    (var-set total-licensed (+ (var-get total-licensed) u1))
    (ok license-id)
  )
)

;; ------------------------------------------------------------
;; Revoke (deactivate) an existing license
;; Only the original grantor may revoke.
;; ------------------------------------------------------------
(define-public (revoke-license (license-id uint))
  (let ((license (unwrap! (map-get? licenses { license-id: license-id })
                           ERR-LICENSE-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get grantor license)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active license) ERR-INVALID-STATUS)

    (map-set licenses
      { license-id: license-id }
      (merge license { is-active: false })
    )
    (ok true)
  )
)

;; ------------------------------------------------------------
;; File a dispute against a schema
;; ------------------------------------------------------------
;; Any principal can file a dispute against a schema they believe
;; infringes on their prior IP.
(define-public (file-dispute
    (schema-id     uint)
    (evidence-hash (string-ascii 64))
    (description   (string-ascii 256))
  )
  (let (
    (schema     (unwrap! (map-get? schemas { schema-id: schema-id })
                          ERR-SCHEMA-NOT-FOUND))
    (dispute-id (get-next-dispute-id))
  )
    (asserts! (> (len evidence-hash) u0) ERR-INVALID-INPUT)
    (asserts! (> (len description) u0)   ERR-INVALID-INPUT)
    ;; Claimant cannot be the current schema owner
    (asserts! (not (is-eq tx-sender (get owner schema))) ERR-INVALID-INPUT)
    (asserts! (not (is-eq (get status schema) STATUS-REVOKED))
              ERR-SCHEMA-REVOKED)

    (map-set disputes
      { dispute-id: dispute-id }
      {
        schema-id:       schema-id,
        claimant:        tx-sender,
        respondent:      (get owner schema),
        evidence-hash:   evidence-hash,
        description:     description,
        status:          DISPUTE-OPEN,
        filed-at:        stacks-block-height,
        resolved-at:     u0,
        resolution-note: ""
      }
    )

    (add-dispute-to-schema schema-id dispute-id)
    (ok dispute-id)
  )
)

;; ------------------------------------------------------------
;; Resolve or reject a dispute (contract owner only)
;; ------------------------------------------------------------
;; accept: true  = claimant's dispute is upheld (schema revoked),
;;         false = dispute is rejected
(define-public (resolve-dispute
    (dispute-id      uint)
    (accept          bool)
    (resolution-note (string-ascii 256))
  )
  (let (
    (dispute (unwrap! (map-get? disputes { dispute-id: dispute-id })
                       ERR-DISPUTE-NOT-FOUND))
  )
    (asserts! (is-contract-owner) ERR-NOT-CONTRACT-OWNER)
    (asserts! (is-eq (get status dispute) DISPUTE-OPEN) ERR-INVALID-STATUS)

    (map-set disputes
      { dispute-id: dispute-id }
      (merge dispute {
        status:          (if accept DISPUTE-RESOLVED DISPUTE-REJECTED),
        resolved-at:     stacks-block-height,
        resolution-note: resolution-note
      })
    )

    ;; If upheld, revoke the schema automatically
    (if accept
      (let ((schema (unwrap! (map-get? schemas
                               { schema-id: (get schema-id dispute) })
                              ERR-SCHEMA-NOT-FOUND)))
        (map-set schemas
          { schema-id: (get schema-id dispute) }
          (merge schema {
            status:     STATUS-REVOKED,
            updated-at: stacks-block-height
          })
        )
        (ok true)
      )
      (ok true)
    )
  )
)

;; ------------------------------------------------------------
;; Verify whether a content-hash has been registered
;; Returns schema-id if found, error otherwise
;; ------------------------------------------------------------
(define-public (verify-hash (content-hash (string-ascii 64)))
  (match (map-get? hash-index { content-hash: content-hash })
    entry (ok (get schema-id entry))
    ERR-SCHEMA-NOT-FOUND
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-schema (schema-id uint))
  (map-get? schemas { schema-id: schema-id })
)

(define-read-only (get-schema-by-hash (content-hash (string-ascii 64)))
  (match (map-get? hash-index { content-hash: content-hash })
    entry (map-get? schemas { schema-id: (get schema-id entry) })
    none
  )
)

(define-read-only (get-owner-schemas (owner principal))
  (default-to { schema-ids: (list) }
    (map-get? owner-schemas { owner: owner }))
)

(define-read-only (get-license (license-id uint))
  (map-get? licenses { license-id: license-id })
)

(define-read-only (get-schema-licenses (schema-id uint))
  (default-to { license-ids: (list) }
    (map-get? schema-licenses { schema-id: schema-id }))
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes { dispute-id: dispute-id })
)

(define-read-only (get-schema-disputes (schema-id uint))
  (default-to { dispute-ids: (list) }
    (map-get? schema-disputes { schema-id: schema-id }))
)

(define-read-only (get-transfer-history (schema-id uint))
  (default-to { transfers: (list) }
    (map-get? transfer-history { schema-id: schema-id }))
)

;; Check if a license is currently valid
(define-read-only (is-license-valid (license-id uint))
  (match (map-get? licenses { license-id: license-id })
    license (and
      (get is-active license)
      (or
        (is-eq (get expires-at license) u0)
        (< stacks-block-height (get expires-at license))
      )
    )
    false
  )
)

;; Check if a schema is active (not revoked / pending)
(define-read-only (is-schema-active (schema-id uint))
  (match (map-get? schemas { schema-id: schema-id })
    schema (is-eq (get status schema) STATUS-ACTIVE)
    false
  )
)

;; Return registry-wide statistics
(define-read-only (get-registry-stats)
  {
    total-registered: (var-get total-registered),
    total-licensed:   (var-get total-licensed),
    schema-nonce:     (var-get schema-nonce),
    license-nonce:    (var-get license-nonce),
    dispute-nonce:    (var-get dispute-nonce)
  }
)

;; Return the current block height (useful for off-chain timestamp conversion)
(define-read-only (get-current-height)
  stacks-block-height
)

;; Return the registration fee constant
(define-read-only (get-registration-fee)
  REGISTRATION-FEE
)
