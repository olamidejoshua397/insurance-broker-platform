;; Policy Manager Contract
;; Manages insurance policy lifecycle, renewals, and claims processing

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u600))
(define-constant ERR_POLICY_NOT_FOUND (err u601))
(define-constant ERR_INVALID_POLICY (err u602))
(define-constant ERR_POLICY_EXPIRED (err u603))
(define-constant ERR_CLAIM_NOT_FOUND (err u604))
(define-constant ERR_INVALID_CLAIM (err u605))
(define-constant ERR_PAYMENT_FAILED (err u606))

;; Data Variables
(define-data-var contract-owner principal tx-sender)
(define-data-var policy-counter uint u0)
(define-data-var claim-counter uint u0)
(define-data-var renewal-notice-period uint u720) ;; 30 days in blocks

;; Data Maps
(define-map insurance-policies
    { policy-id: uint }
    {
        policy-holder: principal,
        provider-id: uint,
        quote-id: uint,
        policy-type: (string-ascii 50), ;; "auto", "home", "life", "health", "commercial"
        coverage-details: (string-ascii 500),
        premium-amount: uint,
        deductible: uint,
        coverage-limits: (string-ascii 200),
        policy-term: uint, ;; months
        issue-date: uint,
        effective-date: uint,
        expiry-date: uint,
        policy-status: (string-ascii 20), ;; "active", "expired", "cancelled", "suspended"
        premium-frequency: (string-ascii 20), ;; "monthly", "quarterly", "annually"
        last-premium-payment: (optional uint),
        next-premium-due: uint,
        total-premiums-paid: uint,
        claims-count: uint,
        policy-documents: (string-ascii 200) ;; Document hash or reference
    }
)

(define-map policy-claims
    { claim-id: uint }
    {
        policy-id: uint,
        claimant: principal,
        claim-type: (string-ascii 50), ;; "auto-accident", "property-damage", "medical", etc.
        claim-amount: uint,
        incident-date: uint,
        claim-date: uint,
        claim-description: (string-ascii 500),
        supporting-documents: (string-ascii 300),
        claim-status: (string-ascii 20), ;; "submitted", "investigating", "approved", "denied", "paid"
        adjuster-id: (optional principal),
        settlement-amount: (optional uint),
        settlement-date: (optional uint),
        denial-reason: (optional (string-ascii 200))
    }
)

(define-map policy-renewals
    { renewal-id: uint }
    {
        original-policy-id: uint,
        new-policy-id: uint,
        renewal-date: uint,
        new-premium: uint,
        premium-change: int, ;; Can be negative for decrease
        coverage-changes: (string-ascii 300),
        renewal-type: (string-ascii 20), ;; "automatic", "manual", "modified"
        processed-by: principal
    }
)

(define-map premium-payments
    { payment-id: uint }
    {
        policy-id: uint,
        payment-amount: uint,
        payment-date: uint,
        payment-method: (string-ascii 30), ;; "bank-transfer", "card", "crypto"
        payment-status: (string-ascii 20), ;; "pending", "completed", "failed", "refunded"
        commission-paid: uint,
        broker-commission: uint,
        transaction-hash: (optional (string-ascii 64))
    }
)

(define-map policy-modifications
    { modification-id: uint }
    {
        policy-id: uint,
        modification-type: (string-ascii 50), ;; "coverage-increase", "coverage-decrease", "beneficiary-change"
        modification-date: uint,
        old-values: (string-ascii 300),
        new-values: (string-ascii 300),
        premium-adjustment: int,
        effective-date: uint,
        approved-by: principal,
        modification-reason: (string-ascii 200)
    }
)

;; Private Functions
(define-private (get-next-policy-id)
    (begin
        (var-set policy-counter (+ (var-get policy-counter) u1))
        (var-get policy-counter)
    )
)

(define-private (get-next-claim-id)
    (begin
        (var-set claim-counter (+ (var-get claim-counter) u1))
        (var-get claim-counter)
    )
)

(define-private (calculate-next-premium-due (issue-date uint) (frequency (string-ascii 20)))
    (if (is-eq frequency "monthly")
        (+ issue-date u720) ;; 30 days
        (if (is-eq frequency "quarterly")
            (+ issue-date u2160) ;; 90 days
            (+ issue-date u8760) ;; 365 days (annually)
        )
    )
)

(define-private (is-policy-expired (expiry-date uint))
    (> block-height expiry-date)
)

(define-private (calculate-renewal-premium (current-premium uint) (claims-count uint) (years-active uint))
    ;; Simplified premium calculation for renewal
    (let (
        (base-increase (/ current-premium u20)) ;; 5% base increase
        (claims-penalty (* claims-count u100))
        (loyalty-discount (if (> years-active u3) (/ current-premium u40) u0)) ;; 2.5% discount for 3+ years
    )
        (+ current-premium base-increase claims-penalty (- loyalty-discount))
    )
)

(define-private (validate-policy-status (status (string-ascii 20)))
    (or (is-eq status "active") (is-eq status "expired") (is-eq status "cancelled") (is-eq status "suspended"))
)

;; Public Functions
(define-public (issue-policy
    (policy-holder principal)
    (provider-id uint)
    (quote-id uint)
    (policy-type (string-ascii 50))
    (coverage-details (string-ascii 500))
    (premium-amount uint)
    (deductible uint)
    (coverage-limits (string-ascii 200))
    (policy-term uint)
    (premium-frequency (string-ascii 20))
    (policy-documents (string-ascii 200))
)
    (let (
        (policy-id (get-next-policy-id))
        (issue-date block-height)
        (effective-date block-height)
        (expiry-date (+ block-height (* policy-term u720))) ;; Approximate months to blocks
        (next-premium-due (calculate-next-premium-due issue-date premium-frequency))
    )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
        (asserts! (> premium-amount u0) ERR_INVALID_POLICY)
        (asserts! (> policy-term u0) ERR_INVALID_POLICY)
        
        (map-set insurance-policies
            { policy-id: policy-id }
            {
                policy-holder: policy-holder,
                provider-id: provider-id,
                quote-id: quote-id,
                policy-type: policy-type,
                coverage-details: coverage-details,
                premium-amount: premium-amount,
                deductible: deductible,
                coverage-limits: coverage-limits,
                policy-term: policy-term,
                issue-date: issue-date,
                effective-date: effective-date,
                expiry-date: expiry-date,
                policy-status: "active",
                premium-frequency: premium-frequency,
                last-premium-payment: none,
                next-premium-due: next-premium-due,
                total-premiums-paid: u0,
                claims-count: u0,
                policy-documents: policy-documents
            }
        )
        
        (ok policy-id)
    )
)

(define-public (process-premium-payment
    (policy-id uint)
    (payment-amount uint)
    (payment-method (string-ascii 30))
    (broker-commission uint)
)
    (let (
        (payment-id (+ policy-id (* block-height u1000))) ;; Simple ID generation
        (policy-data (unwrap! (map-get? insurance-policies {policy-id: policy-id}) ERR_POLICY_NOT_FOUND))
        (commission-paid (+ broker-commission u0)) ;; Could include other commissions
    )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get policy-status policy-data) "active") ERR_INVALID_POLICY)
        (asserts! (>= payment-amount (get premium-amount policy-data)) ERR_PAYMENT_FAILED)
        
        ;; Record payment
        (map-set premium-payments
            { payment-id: payment-id }
            {
                policy-id: policy-id,
                payment-amount: payment-amount,
                payment-date: block-height,
                payment-method: payment-method,
                payment-status: "completed",
                commission-paid: commission-paid,
                broker-commission: broker-commission,
                transaction-hash: none
            }
        )
        
        ;; Update policy with payment info
        (let (
            (new-next-due (calculate-next-premium-due block-height (get premium-frequency policy-data)))
        )
            (map-set insurance-policies
                { policy-id: policy-id }
                (merge policy-data {
                    last-premium-payment: (some block-height),
                    next-premium-due: new-next-due,
                    total-premiums-paid: (+ (get total-premiums-paid policy-data) payment-amount)
                })
            )
        )
        
        (ok payment-id)
    )
)

(define-public (submit-claim
    (policy-id uint)
    (claimant principal)
    (claim-type (string-ascii 50))
    (claim-amount uint)
    (incident-date uint)
    (claim-description (string-ascii 500))
    (supporting-documents (string-ascii 300))
)
    (let (
        (claim-id (get-next-claim-id))
        (policy-data (unwrap! (map-get? insurance-policies {policy-id: policy-id}) ERR_POLICY_NOT_FOUND))
    )
        (asserts! (is-eq tx-sender claimant) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get policy-holder policy-data) claimant) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get policy-status policy-data) "active") ERR_INVALID_POLICY)
        (asserts! (> claim-amount u0) ERR_INVALID_CLAIM)
        (asserts! (<= incident-date block-height) ERR_INVALID_CLAIM)
        
        (map-set policy-claims
            { claim-id: claim-id }
            {
                policy-id: policy-id,
                claimant: claimant,
                claim-type: claim-type,
                claim-amount: claim-amount,
                incident-date: incident-date,
                claim-date: block-height,
                claim-description: claim-description,
                supporting-documents: supporting-documents,
                claim-status: "submitted",
                adjuster-id: none,
                settlement-amount: none,
                settlement-date: none,
                denial-reason: none
            }
        )
        
        ;; Update policy claims count
        (map-set insurance-policies
            { policy-id: policy-id }
            (merge policy-data {
                claims-count: (+ (get claims-count policy-data) u1)
            })
        )
        
        (ok claim-id)
    )
)

(define-public (process-claim-decision
    (claim-id uint)
    (decision (string-ascii 20)) ;; "approved" or "denied"
    (settlement-amount (optional uint))
    (adjuster-id principal)
    (denial-reason (optional (string-ascii 200)))
)
    (let (
        (claim-data (unwrap! (map-get? policy-claims {claim-id: claim-id}) ERR_CLAIM_NOT_FOUND))
    )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get claim-status claim-data) "investigating") ERR_INVALID_CLAIM)
        
        (map-set policy-claims
            { claim-id: claim-id }
            (merge claim-data {
                claim-status: decision,
                adjuster-id: (some adjuster-id),
                settlement-amount: settlement-amount,
                settlement-date: (if (is-eq decision "approved") (some block-height) none),
                denial-reason: denial-reason
            })
        )
        
        (ok true)
    )
)

(define-public (renew-policy
    (policy-id uint)
    (new-premium (optional uint))
    (coverage-changes (string-ascii 300))
    (renewal-type (string-ascii 20))
)
    (let (
        (policy-data (unwrap! (map-get? insurance-policies {policy-id: policy-id}) ERR_POLICY_NOT_FOUND))
        (new-policy-id (get-next-policy-id))
        (renewal-id new-policy-id)
        (years-active (/ (- block-height (get issue-date policy-data)) u8760)) ;; Rough calculation
        (calculated-premium (calculate-renewal-premium (get premium-amount policy-data) (get claims-count policy-data) years-active))
        (final-premium (default-to calculated-premium new-premium))
        (premium-change (- (to-int final-premium) (to-int (get premium-amount policy-data))))
        (new-expiry (+ block-height (* (get policy-term policy-data) u720)))
    )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
        (asserts! (or (is-eq (get policy-status policy-data) "active") (is-eq (get policy-status policy-data) "expired")) ERR_INVALID_POLICY)
        
        ;; Create new policy for renewal
        (map-set insurance-policies
            { policy-id: new-policy-id }
            (merge policy-data {
                premium-amount: final-premium,
                issue-date: block-height,
                effective-date: block-height,
                expiry-date: new-expiry,
                policy-status: "active",
                last-premium-payment: none,
                next-premium-due: (calculate-next-premium-due block-height (get premium-frequency policy-data)),
                total-premiums-paid: u0,
                claims-count: u0 ;; Reset for new policy term
            })
        )
        
        ;; Mark old policy as expired
        (map-set insurance-policies
            { policy-id: policy-id }
            (merge policy-data { policy-status: "expired" })
        )
        
        ;; Record renewal
        (map-set policy-renewals
            { renewal-id: renewal-id }
            {
                original-policy-id: policy-id,
                new-policy-id: new-policy-id,
                renewal-date: block-height,
                new-premium: final-premium,
                premium-change: premium-change,
                coverage-changes: coverage-changes,
                renewal-type: renewal-type,
                processed-by: tx-sender
            }
        )
        
        (ok new-policy-id)
    )
)

(define-public (cancel-policy
    (policy-id uint)
    (cancellation-reason (string-ascii 200))
)
    (let (
        (policy-data (unwrap! (map-get? insurance-policies {policy-id: policy-id}) ERR_POLICY_NOT_FOUND))
    )
        (asserts! (or (is-eq tx-sender (var-get contract-owner)) (is-eq tx-sender (get policy-holder policy-data))) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get policy-status policy-data) "active") ERR_INVALID_POLICY)
        
        (map-set insurance-policies
            { policy-id: policy-id }
            (merge policy-data { policy-status: "cancelled" })
        )
        
        (ok true)
    )
)

;; Read-only functions
(define-read-only (get-policy-details (policy-id uint))
    (map-get? insurance-policies {policy-id: policy-id})
)

(define-read-only (get-claim-details (claim-id uint))
    (map-get? policy-claims {claim-id: claim-id})
)

(define-read-only (get-renewal-details (renewal-id uint))
    (map-get? policy-renewals {renewal-id: renewal-id})
)

(define-read-only (get-payment-details (payment-id uint))
    (map-get? premium-payments {payment-id: payment-id})
)

(define-read-only (is-policy-active (policy-id uint))
    (let (
        (policy-data (unwrap! (map-get? insurance-policies {policy-id: policy-id}) (err false)))
    )
        (ok (and 
            (is-eq (get policy-status policy-data) "active")
            (not (is-policy-expired (get expiry-date policy-data)))
        ))
    )
)

(define-read-only (get-policies-due-for-renewal)
    ;; Simplified - would return list of policies approaching renewal
    (ok (list u1 u2 u3))
)

(define-read-only (calculate-policy-value (policy-id uint))
    (let (
        (policy-data (unwrap! (map-get? insurance-policies {policy-id: policy-id}) ERR_POLICY_NOT_FOUND))
    )
        (ok (get total-premiums-paid policy-data))
    )
)

(define-read-only (get-contract-owner)
    (var-get contract-owner)
)

;; Admin functions
(define-public (update-claim-status (claim-id uint) (new-status (string-ascii 20)))
    (let (
        (claim-data (unwrap! (map-get? policy-claims {claim-id: claim-id}) ERR_CLAIM_NOT_FOUND))
    )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
        
        (map-set policy-claims
            { claim-id: claim-id }
            (merge claim-data { claim-status: new-status })
        )
        
        (ok true)
    )
)

(define-public (set-renewal-notice-period (new-period uint))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
        (var-set renewal-notice-period new-period)
        (ok true)
    )
)

(define-public (transfer-ownership (new-owner principal))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
        (var-set contract-owner new-owner)
        (ok true)
    )
)


;; title: policy-manager
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

