;; Quote Aggregator Contract
;; Aggregates insurance quotes from multiple providers for competitive comparison

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u500))
(define-constant ERR_QUOTE_NOT_FOUND (err u501))
(define-constant ERR_PROVIDER_NOT_FOUND (err u502))
(define-constant ERR_INVALID_QUOTE (err u503))
(define-constant ERR_QUOTE_EXPIRED (err u504))
(define-constant ERR_INVALID_RISK_SCORE (err u505))

;; Data Variables
(define-data-var contract-owner principal tx-sender)
(define-data-var quote-counter uint u0)
(define-data-var provider-counter uint u0)
(define-data-var quote-validity-period uint u1440) ;; 24 hours in blocks

;; Data Maps
(define-map insurance-providers
    { provider-id: uint }
    {
        provider-name: (string-ascii 100),
        api-endpoint: (string-ascii 200),
        supported-products: (list 10 (string-ascii 50)), ;; "auto", "home", "life", "health", "commercial"
        rating: uint, ;; 1-100 scale
        commission-rate: uint, ;; Basis points
        is-active: bool,
        total-policies: uint,
        average-satisfaction: uint,
        response-time-avg: uint ;; Average response time in seconds
    }
)

(define-map quote-requests
    { request-id: uint }
    {
        customer-id: principal,
        product-type: (string-ascii 50),
        coverage-requirements: (string-ascii 500),
        risk-profile: {
            age: uint,
            credit-score: uint,
            claims-history: uint,
            location-risk: uint, ;; 1-10 scale
            risk-score: uint ;; Calculated overall risk score
        },
        request-date: uint,
        expiry-date: uint,
        status: (string-ascii 20), ;; "pending", "quoted", "expired", "selected"
        quotes-received: uint
    }
)

(define-map insurance-quotes
    { quote-id: uint }
    {
        request-id: uint,
        provider-id: uint,
        premium-amount: uint,
        coverage-details: (string-ascii 500),
        deductible: uint,
        coverage-limits: (string-ascii 200),
        policy-term: uint, ;; months
        quote-date: uint,
        expiry-date: uint,
        quote-status: (string-ascii 20), ;; "active", "expired", "selected", "withdrawn"
        commission-amount: uint,
        special-offers: (optional (string-ascii 200))
    }
)

(define-map quote-comparisons
    { comparison-id: uint }
    {
        request-id: uint,
        quote-ids: (list 10 uint),
        comparison-date: uint,
        best-price-quote: uint,
        best-coverage-quote: uint,
        recommended-quote: uint,
        comparison-criteria: (string-ascii 300),
        customer-preferences: (string-ascii 300)
    }
)

(define-map customer-preferences
    { customer-id: principal }
    {
        preferred-providers: (list 5 uint),
        coverage-priorities: (string-ascii 300), ;; "price", "coverage", "service", "brand"
        budget-range: {min: uint, max: uint},
        communication-preference: (string-ascii 20), ;; "email", "phone", "digital"
        previous-quotes: (list 20 uint),
        satisfaction-ratings: (list 10 {provider: uint, rating: uint})
    }
)

;; Private Functions
(define-private (get-next-quote-id)
    (begin
        (var-set quote-counter (+ (var-get quote-counter) u1))
        (var-get quote-counter)
    )
)

(define-private (get-next-provider-id)
    (begin
        (var-set provider-counter (+ (var-get provider-counter) u1))
        (var-get provider-counter)
    )
)

(define-private (calculate-risk-score (age uint) (credit-score uint) (claims-history uint) (location-risk uint))
    ;; Simplified risk calculation - in real implementation would use complex algorithms
    (let (
        (age-factor (if (<= age u25) u30 (if (<= age u65) u10 u20)))
        (credit-factor (/ (- u850 credit-score) u10))
        (claims-factor (* claims-history u15))
        (location-factor (* location-risk u5))
    )
        (+ age-factor credit-factor claims-factor location-factor)
    )
)

(define-private (calculate-commission (premium-amount uint) (commission-rate uint))
    (/ (* premium-amount commission-rate) u10000)
)

(define-private (is-quote-expired (expiry-date uint))
    (> block-height expiry-date)
)

(define-private (validate-risk-profile (risk-profile {age: uint, credit-score: uint, claims-history: uint, location-risk: uint, risk-score: uint}))
    (and 
        (> (get age risk-profile) u18)
        (<= (get credit-score risk-profile) u850)
        (<= (get location-risk risk-profile) u10)
    )
)

;; Public Functions
(define-public (register-provider
    (provider-name (string-ascii 100))
    (api-endpoint (string-ascii 200))
    (supported-products (list 10 (string-ascii 50)))
    (commission-rate uint)
)
    (let (
        (provider-id (get-next-provider-id))
    )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
        (asserts! (> (len supported-products) u0) ERR_INVALID_QUOTE)
        (asserts! (<= commission-rate u2000) ERR_INVALID_QUOTE) ;; Max 20% commission
        
        (map-set insurance-providers
            { provider-id: provider-id }
            {
                provider-name: provider-name,
                api-endpoint: api-endpoint,
                supported-products: supported-products,
                rating: u50, ;; Default rating
                commission-rate: commission-rate,
                is-active: true,
                total-policies: u0,
                average-satisfaction: u50,
                response-time-avg: u300 ;; 5 minutes default
            }
        )
        
        (ok provider-id)
    )
)

(define-public (request-quotes
    (customer-id principal)
    (product-type (string-ascii 50))
    (coverage-requirements (string-ascii 500))
    (age uint)
    (credit-score uint)
    (claims-history uint)
    (location-risk uint)
)
    (let (
        (request-id (get-next-quote-id))
        (risk-score (calculate-risk-score age credit-score claims-history location-risk))
        (risk-profile {age: age, credit-score: credit-score, claims-history: claims-history, location-risk: location-risk, risk-score: risk-score})
        (expiry-date (+ block-height (var-get quote-validity-period)))
    )
        (asserts! (or (is-eq tx-sender (var-get contract-owner)) (is-eq tx-sender customer-id)) ERR_NOT_AUTHORIZED)
        (asserts! (validate-risk-profile risk-profile) ERR_INVALID_RISK_SCORE)
        
        (map-set quote-requests
            { request-id: request-id }
            {
                customer-id: customer-id,
                product-type: product-type,
                coverage-requirements: coverage-requirements,
                risk-profile: risk-profile,
                request-date: block-height,
                expiry-date: expiry-date,
                status: "pending",
                quotes-received: u0
            }
        )
        
        (ok request-id)
    )
)

(define-public (submit-quote
    (request-id uint)
    (provider-id uint)
    (premium-amount uint)
    (coverage-details (string-ascii 500))
    (deductible uint)
    (coverage-limits (string-ascii 200))
    (policy-term uint)
    (special-offers (optional (string-ascii 200)))
)
    (let (
        (quote-id (+ request-id (* provider-id u1000000))) ;; Simple ID generation
        (request-data (unwrap! (map-get? quote-requests {request-id: request-id}) ERR_QUOTE_NOT_FOUND))
        (provider-data (unwrap! (map-get? insurance-providers {provider-id: provider-id}) ERR_PROVIDER_NOT_FOUND))
        (commission-amount (calculate-commission premium-amount (get commission-rate provider-data)))
        (quote-expiry (+ block-height (var-get quote-validity-period)))
    )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
        (asserts! (get is-active provider-data) ERR_PROVIDER_NOT_FOUND)
        (asserts! (not (is-quote-expired (get expiry-date request-data))) ERR_QUOTE_EXPIRED)
        (asserts! (> premium-amount u0) ERR_INVALID_QUOTE)
        
        (map-set insurance-quotes
            { quote-id: quote-id }
            {
                request-id: request-id,
                provider-id: provider-id,
                premium-amount: premium-amount,
                coverage-details: coverage-details,
                deductible: deductible,
                coverage-limits: coverage-limits,
                policy-term: policy-term,
                quote-date: block-height,
                expiry-date: quote-expiry,
                quote-status: "active",
                commission-amount: commission-amount,
                special-offers: special-offers
            }
        )
        
        ;; Update request with quote count
        (map-set quote-requests
            { request-id: request-id }
            (merge request-data {
                quotes-received: (+ (get quotes-received request-data) u1),
                status: "quoted"
            })
        )
        
        (ok quote-id)
    )
)

(define-public (compare-quotes
    (request-id uint)
    (quote-ids (list 10 uint))
    (comparison-criteria (string-ascii 300))
    (customer-prefs (string-ascii 300))
)
    (let (
        (comparison-id request-id) ;; Simplified ID
        (request-data (unwrap! (map-get? quote-requests {request-id: request-id}) ERR_QUOTE_NOT_FOUND))
        ;; Simplified - would implement complex comparison logic
        (best-price-quote (unwrap-panic (element-at quote-ids u0)))
        (recommended-quote (unwrap-panic (element-at quote-ids u0)))
    )
        (asserts! (is-eq tx-sender (get customer-id request-data)) ERR_NOT_AUTHORIZED)
        (asserts! (> (len quote-ids) u0) ERR_INVALID_QUOTE)
        
        (map-set quote-comparisons
            { comparison-id: comparison-id }
            {
                request-id: request-id,
                quote-ids: quote-ids,
                comparison-date: block-height,
                best-price-quote: best-price-quote,
                best-coverage-quote: best-price-quote, ;; Simplified
                recommended-quote: recommended-quote,
                comparison-criteria: comparison-criteria,
                customer-preferences: customer-prefs
            }
        )
        
        (ok comparison-id)
    )
)

(define-public (select-quote
    (quote-id uint)
    (customer-id principal)
)
    (let (
        (quote-data (unwrap! (map-get? insurance-quotes {quote-id: quote-id}) ERR_QUOTE_NOT_FOUND))
        (request-data (unwrap! (map-get? quote-requests {request-id: (get request-id quote-data)}) ERR_QUOTE_NOT_FOUND))
    )
        (asserts! (is-eq tx-sender customer-id) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get customer-id request-data) customer-id) ERR_NOT_AUTHORIZED)
        (asserts! (not (is-quote-expired (get expiry-date quote-data))) ERR_QUOTE_EXPIRED)
        (asserts! (is-eq (get quote-status quote-data) "active") ERR_INVALID_QUOTE)
        
        ;; Update quote status
        (map-set insurance-quotes
            { quote-id: quote-id }
            (merge quote-data { quote-status: "selected" })
        )
        
        ;; Update request status
        (map-set quote-requests
            { request-id: (get request-id quote-data) }
            (merge request-data { status: "selected" })
        )
        
        (ok quote-id)
    )
)

(define-public (update-customer-preferences
    (customer-id principal)
    (preferred-providers (list 5 uint))
    (coverage-priorities (string-ascii 300))
    (budget-min uint)
    (budget-max uint)
    (communication-preference (string-ascii 20))
)
    (begin
        (asserts! (is-eq tx-sender customer-id) ERR_NOT_AUTHORIZED)
        (asserts! (< budget-min budget-max) ERR_INVALID_QUOTE)
        
        (map-set customer-preferences
            { customer-id: customer-id }
            {
                preferred-providers: preferred-providers,
                coverage-priorities: coverage-priorities,
                budget-range: {min: budget-min, max: budget-max},
                communication-preference: communication-preference,
                previous-quotes: (list),
                satisfaction-ratings: (list)
            }
        )
        
        (ok true)
    )
)

;; Read-only functions
(define-read-only (get-provider-details (provider-id uint))
    (map-get? insurance-providers {provider-id: provider-id})
)

(define-read-only (get-quote-request (request-id uint))
    (map-get? quote-requests {request-id: request-id})
)

(define-read-only (get-quote-details (quote-id uint))
    (map-get? insurance-quotes {quote-id: quote-id})
)

(define-read-only (get-quote-comparison (comparison-id uint))
    (map-get? quote-comparisons {comparison-id: comparison-id})
)

(define-read-only (get-customer-preferences (customer-id principal))
    (map-get? customer-preferences {customer-id: customer-id})
)

(define-read-only (calculate-estimated-premium (risk-score uint) (coverage-amount uint))
    ;; Simplified premium calculation
    (ok (+ (* coverage-amount u100) (* risk-score u10)))
)

(define-read-only (get-active-providers-for-product (product-type (string-ascii 50)))
    ;; Simplified - would filter providers by product support
    (ok (list u1 u2 u3))
)

(define-read-only (is-quote-valid (quote-id uint))
    (let (
        (quote-data (unwrap! (map-get? insurance-quotes {quote-id: quote-id}) (err false)))
    )
        (ok (and 
            (is-eq (get quote-status quote-data) "active")
            (not (is-quote-expired (get expiry-date quote-data)))
        ))
    )
)

(define-read-only (get-quote-validity-period)
    (var-get quote-validity-period)
)

(define-read-only (get-contract-owner)
    (var-get contract-owner)
)

;; Admin functions
(define-public (update-provider-status (provider-id uint) (is-active bool))
    (let (
        (provider-data (unwrap! (map-get? insurance-providers {provider-id: provider-id}) ERR_PROVIDER_NOT_FOUND))
    )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
        
        (map-set insurance-providers
            { provider-id: provider-id }
            (merge provider-data { is-active: is-active })
        )
        
        (ok true)
    )
)

(define-public (update-provider-rating (provider-id uint) (new-rating uint))
    (let (
        (provider-data (unwrap! (map-get? insurance-providers {provider-id: provider-id}) ERR_PROVIDER_NOT_FOUND))
    )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
        (asserts! (<= new-rating u100) ERR_INVALID_QUOTE)
        
        (map-set insurance-providers
            { provider-id: provider-id }
            (merge provider-data { rating: new-rating })
        )
        
        (ok true)
    )
)

(define-public (set-quote-validity-period (new-period uint))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
        (asserts! (> new-period u0) ERR_INVALID_QUOTE)
        (var-set quote-validity-period new-period)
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


;; title: quote-aggregator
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

