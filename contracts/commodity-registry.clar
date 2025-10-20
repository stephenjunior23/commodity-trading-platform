;; Commodity Registry Smart Contract
;; Registers commodity quality and origin certificates
;; Manages producer credentials and quality verification

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u300))
(define-constant ERR-NOT-FOUND (err u301))
(define-constant ERR-INVALID-INPUT (err u302))
(define-constant ERR-ALREADY-EXISTS (err u303))
(define-constant ERR-INVALID-QUALITY (err u304))
(define-constant ERR-EXPIRED-CERTIFICATE (err u305))
(define-constant ERR-UNVERIFIED-PRODUCER (err u306))

;; Data Variables
(define-data-var total-commodities-registered uint u0)
(define-data-var total-producers-verified uint u0)
(define-data-var total-quality-certificates uint u0)
(define-data-var contract-active bool true)
(define-data-var minimum-quality-score uint u70) ;; 70% minimum quality score

;; Data Maps

;; Commodity registry: commodity-id -> commodity details
(define-map commodity-registry
  { commodity-id: (string-ascii 64) }
  {
    commodity-type: (string-ascii 32),
    commodity-name: (string-ascii 128),
    producer-id: (string-ascii 64),
    origin-location: (string-ascii 128),
    harvest-date: uint,
    registration-date: uint,
    quantity-available: uint,
    unit-of-measure: (string-ascii 16),
    base-price: uint,
    quality-grade: (string-ascii 16),
    certification-status: (string-ascii 20),
    expiry-date: uint
  }
)

;; Producer registry: producer-id -> producer details
(define-map producer-registry
  { producer-id: (string-ascii 64) }
  {
    producer-name: (string-ascii 128),
    location: (string-ascii 128),
    producer-type: (string-ascii 32),
    verification-status: (string-ascii 20),
    verification-date: uint,
    certifications: (string-ascii 256),
    total-commodities: uint,
    reputation-score: uint,
    contact-info: (string-ascii 128)
  }
)

;; Quality certificates: {commodity-id, certificate-id} -> certificate details
(define-map quality-certificates
  { commodity-id: (string-ascii 64), certificate-id: (string-ascii 64) }
  {
    inspector-id: (string-ascii 64),
    inspection-date: uint,
    quality-score: uint,
    grade: (string-ascii 16),
    test-results: (string-ascii 256),
    certificate-type: (string-ascii 32),
    validity-period: uint,
    issuing-authority: (string-ascii 128),
    certificate-hash: (string-ascii 64)
  }
)

;; Quality inspectors: inspector-id -> inspector details
(define-map quality-inspectors
  { inspector-id: (string-ascii 64) }
  {
    inspector-name: (string-ascii 128),
    certification-body: (string-ascii 128),
    specializations: (string-ascii 256),
    verification-status: (string-ascii 20),
    total-inspections: uint,
    success-rate: uint,
    registration-date: uint
  }
)

;; Commodity specifications: commodity-type -> standard specifications
(define-map commodity-specifications
  { commodity-type: (string-ascii 32) }
  {
    standard-grades: (string-ascii 128),
    quality-parameters: (string-ascii 256),
    testing-requirements: (string-ascii 256),
    storage-conditions: (string-ascii 128),
    shelf-life: uint,
    seasonal-availability: (string-ascii 64)
  }
)

;; Origin verification: {commodity-id, verification-id} -> origin proof
(define-map origin-verification
  { commodity-id: (string-ascii 64), verification-id: (string-ascii 64) }
  {
    verification-type: (string-ascii 32),
    proof-documents: (string-ascii 256),
    verification-date: uint,
    verifier-id: (string-ascii 64),
    confidence-score: uint,
    blockchain-hash: (string-ascii 64)
  }
)

;; Quality history: commodity-id -> historical quality data
(define-map quality-history
  { commodity-id: (string-ascii 64) }
  {
    initial-quality: uint,
    current-quality: uint,
    quality-trend: (string-ascii 16),
    last-inspection: uint,
    total-inspections: uint,
    quality-variance: uint
  }
)

;; Public Functions

;; Register a new commodity
(define-public (register-commodity (commodity-id (string-ascii 64)) (commodity-type (string-ascii 32)) (commodity-name (string-ascii 128)) (producer-id (string-ascii 64)) (origin-location (string-ascii 128)) (harvest-date uint) (quantity uint) (unit (string-ascii 16)) (base-price uint))
  (let (
    (producer-info (unwrap! (map-get? producer-registry {producer-id: producer-id}) ERR-UNVERIFIED-PRODUCER))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? commodity-registry {commodity-id: commodity-id})) ERR-ALREADY-EXISTS)
    (asserts! (is-eq (get verification-status producer-info) "verified") ERR-UNVERIFIED-PRODUCER)
    (asserts! (> quantity u0) ERR-INVALID-INPUT)
    (asserts! (> base-price u0) ERR-INVALID-INPUT)
    
    ;; Register the commodity
    (map-set commodity-registry
      {commodity-id: commodity-id}
      {
        commodity-type: commodity-type,
        commodity-name: commodity-name,
        producer-id: producer-id,
        origin-location: origin-location,
        harvest-date: harvest-date,
        registration-date: block-height,
        quantity-available: quantity,
        unit-of-measure: unit,
        base-price: base-price,
        quality-grade: "pending",
        certification-status: "pending",
        expiry-date: (+ block-height u52560) ;; Default 1 year expiry
      }
    )
    
    ;; Update producer statistics
    (map-set producer-registry
      {producer-id: producer-id}
      (merge producer-info {
        total-commodities: (+ (get total-commodities producer-info) u1)
      })
    )
    
    ;; Initialize quality history
    (map-set quality-history
      {commodity-id: commodity-id}
      {
        initial-quality: u0,
        current-quality: u0,
        quality-trend: "pending",
        last-inspection: u0,
        total-inspections: u0,
        quality-variance: u0
      }
    )
    
    (var-set total-commodities-registered (+ (var-get total-commodities-registered) u1))
    (ok true)
  )
)

;; Register and verify a producer
(define-public (register-producer (producer-id (string-ascii 64)) (producer-name (string-ascii 128)) (location (string-ascii 128)) (producer-type (string-ascii 32)) (certifications (string-ascii 256)) (contact-info (string-ascii 128)))
  (begin
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? producer-registry {producer-id: producer-id})) ERR-ALREADY-EXISTS)
    
    (map-set producer-registry
      {producer-id: producer-id}
      {
        producer-name: producer-name,
        location: location,
        producer-type: producer-type,
        verification-status: "pending",
        verification-date: u0,
        certifications: certifications,
        total-commodities: u0,
        reputation-score: u50,
        contact-info: contact-info
      }
    )
    
    (ok true)
  )
)

;; Verify a producer
(define-public (verify-producer (producer-id (string-ascii 64)))
  (let (
    (producer-info (unwrap! (map-get? producer-registry {producer-id: producer-id}) ERR-NOT-FOUND))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set producer-registry
      {producer-id: producer-id}
      (merge producer-info {
        verification-status: "verified",
        verification-date: block-height,
        reputation-score: u75
      })
    )
    
    (var-set total-producers-verified (+ (var-get total-producers-verified) u1))
    (ok true)
  )
)

;; Register a quality inspector
(define-public (register-inspector (inspector-id (string-ascii 64)) (inspector-name (string-ascii 128)) (certification-body (string-ascii 128)) (specializations (string-ascii 256)))
  (begin
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-none (map-get? quality-inspectors {inspector-id: inspector-id})) ERR-ALREADY-EXISTS)
    
    (map-set quality-inspectors
      {inspector-id: inspector-id}
      {
        inspector-name: inspector-name,
        certification-body: certification-body,
        specializations: specializations,
        verification-status: "verified",
        total-inspections: u0,
        success-rate: u100,
        registration-date: block-height
      }
    )
    
    (ok true)
  )
)

;; Issue quality certificate
(define-public (issue-quality-certificate (commodity-id (string-ascii 64)) (certificate-id (string-ascii 64)) (inspector-id (string-ascii 64)) (quality-score uint) (grade (string-ascii 16)) (test-results (string-ascii 256)) (certificate-type (string-ascii 32)) (validity-period uint) (issuing-authority (string-ascii 128)) (certificate-hash (string-ascii 64)))
  (let (
    (commodity-info (unwrap! (map-get? commodity-registry {commodity-id: commodity-id}) ERR-NOT-FOUND))
    (inspector-info (unwrap! (map-get? quality-inspectors {inspector-id: inspector-id}) ERR-NOT-FOUND))
    (quality-hist (unwrap! (map-get? quality-history {commodity-id: commodity-id}) ERR-NOT-FOUND))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get verification-status inspector-info) "verified") ERR-UNAUTHORIZED)
    (asserts! (>= quality-score (var-get minimum-quality-score)) ERR-INVALID-QUALITY)
    (asserts! (> validity-period u0) ERR-INVALID-INPUT)
    
    ;; Issue the certificate
    (map-set quality-certificates
      {commodity-id: commodity-id, certificate-id: certificate-id}
      {
        inspector-id: inspector-id,
        inspection-date: block-height,
        quality-score: quality-score,
        grade: grade,
        test-results: test-results,
        certificate-type: certificate-type,
        validity-period: validity-period,
        issuing-authority: issuing-authority,
        certificate-hash: certificate-hash
      }
    )
    
    ;; Update commodity with quality information
    (map-set commodity-registry
      {commodity-id: commodity-id}
      (merge commodity-info {
        quality-grade: grade,
        certification-status: "certified"
      })
    )
    
    ;; Update quality history
    (map-set quality-history
      {commodity-id: commodity-id}
      (merge quality-hist {
        current-quality: quality-score,
        last-inspection: block-height,
        total-inspections: (+ (get total-inspections quality-hist) u1),
        initial-quality: (if (is-eq (get initial-quality quality-hist) u0) quality-score (get initial-quality quality-hist))
      })
    )
    
    ;; Update inspector statistics
    (map-set quality-inspectors
      {inspector-id: inspector-id}
      (merge inspector-info {
        total-inspections: (+ (get total-inspections inspector-info) u1)
      })
    )
    
    (var-set total-quality-certificates (+ (var-get total-quality-certificates) u1))
    (ok true)
  )
)

;; Add origin verification
(define-public (add-origin-verification (commodity-id (string-ascii 64)) (verification-id (string-ascii 64)) (verification-type (string-ascii 32)) (proof-documents (string-ascii 256)) (verifier-id (string-ascii 64)) (confidence-score uint) (blockchain-hash (string-ascii 64)))
  (let (
    (commodity-info (unwrap! (map-get? commodity-registry {commodity-id: commodity-id}) ERR-NOT-FOUND))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (<= confidence-score u100) ERR-INVALID-INPUT)
    
    (map-set origin-verification
      {commodity-id: commodity-id, verification-id: verification-id}
      {
        verification-type: verification-type,
        proof-documents: proof-documents,
        verification-date: block-height,
        verifier-id: verifier-id,
        confidence-score: confidence-score,
        blockchain-hash: blockchain-hash
      }
    )
    
    (ok true)
  )
)

;; Define commodity specifications
(define-public (define-commodity-specs (commodity-type (string-ascii 32)) (standard-grades (string-ascii 128)) (quality-parameters (string-ascii 256)) (testing-requirements (string-ascii 256)) (storage-conditions (string-ascii 128)) (shelf-life uint) (seasonal-availability (string-ascii 64)))
  (begin
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set commodity-specifications
      {commodity-type: commodity-type}
      {
        standard-grades: standard-grades,
        quality-parameters: quality-parameters,
        testing-requirements: testing-requirements,
        storage-conditions: storage-conditions,
        shelf-life: shelf-life,
        seasonal-availability: seasonal-availability
      }
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get commodity information
(define-read-only (get-commodity-info (commodity-id (string-ascii 64)))
  (map-get? commodity-registry {commodity-id: commodity-id})
)

;; Get producer information
(define-read-only (get-producer-info (producer-id (string-ascii 64)))
  (map-get? producer-registry {producer-id: producer-id})
)

;; Get quality certificate
(define-read-only (get-quality-certificate (commodity-id (string-ascii 64)) (certificate-id (string-ascii 64)))
  (map-get? quality-certificates {commodity-id: commodity-id, certificate-id: certificate-id})
)

;; Get inspector information
(define-read-only (get-inspector-info (inspector-id (string-ascii 64)))
  (map-get? quality-inspectors {inspector-id: inspector-id})
)

;; Get commodity specifications
(define-read-only (get-commodity-specs (commodity-type (string-ascii 32)))
  (map-get? commodity-specifications {commodity-type: commodity-type})
)

;; Get origin verification
(define-read-only (get-origin-verification (commodity-id (string-ascii 64)) (verification-id (string-ascii 64)))
  (map-get? origin-verification {commodity-id: commodity-id, verification-id: verification-id})
)

;; Get quality history
(define-read-only (get-quality-history (commodity-id (string-ascii 64)))
  (map-get? quality-history {commodity-id: commodity-id})
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-commodities: (var-get total-commodities-registered),
    total-producers: (var-get total-producers-verified),
    total-certificates: (var-get total-quality-certificates),
    minimum-quality: (var-get minimum-quality-score),
    contract-active: (var-get contract-active)
  }
)

;; Check if commodity is certified
(define-read-only (is-commodity-certified (commodity-id (string-ascii 64)))
  (match (map-get? commodity-registry {commodity-id: commodity-id})
    commodity-info (is-eq (get certification-status commodity-info) "certified")
    false
  )
)

;; Check if producer is verified
(define-read-only (is-producer-verified (producer-id (string-ascii 64)))
  (match (map-get? producer-registry {producer-id: producer-id})
    producer-info (is-eq (get verification-status producer-info) "verified")
    false
  )
)

;; Verify certificate validity
(define-read-only (is-certificate-valid (commodity-id (string-ascii 64)) (certificate-id (string-ascii 64)))
  (match (map-get? quality-certificates {commodity-id: commodity-id, certificate-id: certificate-id})
    cert-info (> (+ (get inspection-date cert-info) (get validity-period cert-info)) block-height)
    false
  )
)

;; Private Functions

;; Update minimum quality score (admin only)
(define-public (update-minimum-quality-score (new-score uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (and (>= new-score u0) (<= new-score u100)) ERR-INVALID-INPUT)
    (var-set minimum-quality-score new-score)
    (ok new-score)
  )
)

;; Toggle contract active state (admin only)
(define-public (toggle-contract-state)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set contract-active (not (var-get contract-active)))
    (ok (var-get contract-active))
  )
)
