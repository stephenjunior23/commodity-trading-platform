;; Trading Engine Smart Contract
;; Matches commodity buyers and sellers with transparent pricing
;; Handles automated settlement, escrow, and market making

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u400))
(define-constant ERR-NOT-FOUND (err u401))
(define-constant ERR-INVALID-INPUT (err u402))
(define-constant ERR-ALREADY-EXISTS (err u403))
(define-constant ERR-INSUFFICIENT-FUNDS (err u404))
(define-constant ERR-TRADE-MISMATCH (err u405))
(define-constant ERR-ORDER-EXPIRED (err u406))
(define-constant ERR-QUALITY-MISMATCH (err u407))
(define-constant ERR-SETTLEMENT-FAILED (err u408))

;; Data Variables
(define-data-var total-orders-placed uint u0)
(define-data-var total-trades-executed uint u0)
(define-data-var total-volume-traded uint u0)
(define-data-var contract-active bool true)
(define-data-var trading-fee-rate uint u250) ;; 2.5% trading fee
(define-data-var next-order-id uint u1)
(define-data-var next-trade-id uint u1)

;; Data Maps

;; Buy orders: order-id -> buy order details
(define-map buy-orders
  { order-id: uint }
  {
    buyer-id: (string-ascii 64),
    commodity-id: (string-ascii 64),
    commodity-type: (string-ascii 32),
    quantity-requested: uint,
    max-price: uint,
    quality-requirements: (string-ascii 256),
    delivery-location: (string-ascii 128),
    order-date: uint,
    expiry-date: uint,
    order-status: (string-ascii 20),
    escrow-amount: uint,
    partial-fill-allowed: bool
  }
)

;; Sell orders: order-id -> sell order details
(define-map sell-orders
  { order-id: uint }
  {
    seller-id: (string-ascii 64),
    commodity-id: (string-ascii 64),
    commodity-type: (string-ascii 32),
    quantity-offered: uint,
    min-price: uint,
    quality-specifications: (string-ascii 256),
    origin-location: (string-ascii 128),
    order-date: uint,
    expiry-date: uint,
    order-status: (string-ascii 20),
    reserved-quantity: uint,
    partial-fill-allowed: bool
  }
)

;; Trade records: trade-id -> trade details
(define-map trade-records
  { trade-id: uint }
  {
    buy-order-id: uint,
    sell-order-id: uint,
    buyer-id: (string-ascii 64),
    seller-id: (string-ascii 64),
    commodity-id: (string-ascii 64),
    quantity-traded: uint,
    agreed-price: uint,
    total-value: uint,
    trading-fee: uint,
    trade-date: uint,
    settlement-status: (string-ascii 20),
    delivery-terms: (string-ascii 128)
  }
)

;; Escrow accounts: {trade-id, party} -> escrow details
(define-map escrow-accounts
  { trade-id: uint, party: (string-ascii 16) }
  {
    party-id: (string-ascii 64),
    escrow-amount: uint,
    deposit-date: uint,
    release-conditions: (string-ascii 256),
    status: (string-ascii 20),
    auto-release-date: uint
  }
)

;; Market data: {commodity-type, date} -> daily market statistics
(define-map market-data
  { commodity-type: (string-ascii 32), date: uint }
  {
    opening-price: uint,
    closing-price: uint,
    high-price: uint,
    low-price: uint,
    total-volume: uint,
    number-of-trades: uint,
    average-quality: uint,
    price-volatility: uint
  }
)

;; Trading pairs: {commodity-type} -> trading pair configuration
(define-map trading-pairs
  { commodity-type: (string-ascii 32) }
  {
    base-unit: (string-ascii 16),
    price-precision: uint,
    minimum-order-size: uint,
    maximum-order-size: uint,
    trading-hours: (string-ascii 64),
    settlement-period: uint,
    quality-tolerance: uint
  }
)

;; Order book: {commodity-type, side} -> aggregated order data
(define-map order-book
  { commodity-type: (string-ascii 32), side: (string-ascii 8) }
  {
    total-orders: uint,
    total-quantity: uint,
    best-price: uint,
    average-price: uint,
    last-updated: uint
  }
)

;; Settlement records: trade-id -> settlement details
(define-map settlement-records
  { trade-id: uint }
  {
    settlement-method: (string-ascii 32),
    payment-status: (string-ascii 20),
    delivery-status: (string-ascii 20),
    quality-verification: (string-ascii 20),
    settlement-date: uint,
    delivery-confirmation: (string-ascii 64),
    dispute-status: (string-ascii 20)
  }
)

;; Public Functions

;; Place a buy order
(define-public (place-buy-order (buyer-id (string-ascii 64)) (commodity-type (string-ascii 32)) (quantity uint) (max-price uint) (quality-requirements (string-ascii 256)) (delivery-location (string-ascii 128)) (expiry-blocks uint) (escrow-amount uint))
  (let (
    (order-id (var-get next-order-id))
    (trading-pair (map-get? trading-pairs {commodity-type: commodity-type}))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (> quantity u0) ERR-INVALID-INPUT)
    (asserts! (> max-price u0) ERR-INVALID-INPUT)
    (asserts! (> expiry-blocks u0) ERR-INVALID-INPUT)
    (asserts! (>= escrow-amount (/ (* quantity max-price) u10)) ERR-INSUFFICIENT-FUNDS) ;; At least 10% escrow
    
    ;; Create buy order
    (map-set buy-orders
      {order-id: order-id}
      {
        buyer-id: buyer-id,
        commodity-id: "", ;; Will be filled when matched with specific commodity
        commodity-type: commodity-type,
        quantity-requested: quantity,
        max-price: max-price,
        quality-requirements: quality-requirements,
        delivery-location: delivery-location,
        order-date: block-height,
        expiry-date: (+ block-height expiry-blocks),
        order-status: "active",
        escrow-amount: escrow-amount,
        partial-fill-allowed: true
      }
    )
    
    ;; Update order book
    (update-order-book-side commodity-type "buy" quantity max-price)
    
    (var-set next-order-id (+ order-id u1))
    (var-set total-orders-placed (+ (var-get total-orders-placed) u1))
    
    (ok order-id)
  )
)

;; Place a sell order
(define-public (place-sell-order (seller-id (string-ascii 64)) (commodity-id (string-ascii 64)) (commodity-type (string-ascii 32)) (quantity uint) (min-price uint) (quality-specifications (string-ascii 256)) (origin-location (string-ascii 128)) (expiry-blocks uint))
  (let (
    (order-id (var-get next-order-id))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (> quantity u0) ERR-INVALID-INPUT)
    (asserts! (> min-price u0) ERR-INVALID-INPUT)
    (asserts! (> expiry-blocks u0) ERR-INVALID-INPUT)
    
    ;; Create sell order
    (map-set sell-orders
      {order-id: order-id}
      {
        seller-id: seller-id,
        commodity-id: commodity-id,
        commodity-type: commodity-type,
        quantity-offered: quantity,
        min-price: min-price,
        quality-specifications: quality-specifications,
        origin-location: origin-location,
        order-date: block-height,
        expiry-date: (+ block-height expiry-blocks),
        order-status: "active",
        reserved-quantity: u0,
        partial-fill-allowed: true
      }
    )
    
    ;; Update order book
    (update-order-book-side commodity-type "sell" quantity min-price)
    
    (var-set next-order-id (+ order-id u1))
    (var-set total-orders-placed (+ (var-get total-orders-placed) u1))
    
    (ok order-id)
  )
)

;; Execute a trade between buy and sell orders
(define-public (execute-trade (buy-order-id uint) (sell-order-id uint) (trade-quantity uint) (agreed-price uint))
  (let (
    (buy-order (unwrap! (map-get? buy-orders {order-id: buy-order-id}) ERR-NOT-FOUND))
    (sell-order (unwrap! (map-get? sell-orders {order-id: sell-order-id}) ERR-NOT-FOUND))
    (trade-id (var-get next-trade-id))
    (total-value (* trade-quantity agreed-price))
    (trading-fee (/ (* total-value (var-get trading-fee-rate)) u10000))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED) ;; Only contract owner can execute trades
    (asserts! (is-eq (get order-status buy-order) "active") ERR-NOT-FOUND)
    (asserts! (is-eq (get order-status sell-order) "active") ERR-NOT-FOUND)
    (asserts! (is-eq (get commodity-type buy-order) (get commodity-type sell-order)) ERR-TRADE-MISMATCH)
    (asserts! (<= agreed-price (get max-price buy-order)) ERR-TRADE-MISMATCH)
    (asserts! (>= agreed-price (get min-price sell-order)) ERR-TRADE-MISMATCH)
    (asserts! (<= trade-quantity (get quantity-requested buy-order)) ERR-INVALID-INPUT)
    (asserts! (<= trade-quantity (get quantity-offered sell-order)) ERR-INVALID-INPUT)
    (asserts! (> (get expiry-date buy-order) block-height) ERR-ORDER-EXPIRED)
    (asserts! (> (get expiry-date sell-order) block-height) ERR-ORDER-EXPIRED)
    
    ;; Create trade record
    (map-set trade-records
      {trade-id: trade-id}
      {
        buy-order-id: buy-order-id,
        sell-order-id: sell-order-id,
        buyer-id: (get buyer-id buy-order),
        seller-id: (get seller-id sell-order),
        commodity-id: (get commodity-id sell-order),
        quantity-traded: trade-quantity,
        agreed-price: agreed-price,
        total-value: total-value,
        trading-fee: trading-fee,
        trade-date: block-height,
        settlement-status: "pending",
        delivery-terms: (get delivery-location buy-order)
      }
    )
    
    ;; Update buy order
    (map-set buy-orders
      {order-id: buy-order-id}
      (merge buy-order {
        commodity-id: (get commodity-id sell-order),
        quantity-requested: (- (get quantity-requested buy-order) trade-quantity),
        order-status: (if (is-eq (- (get quantity-requested buy-order) trade-quantity) u0) "filled" "partial")
      })
    )
    
    ;; Update sell order
    (map-set sell-orders
      {order-id: sell-order-id}
      (merge sell-order {
        quantity-offered: (- (get quantity-offered sell-order) trade-quantity),
        reserved-quantity: (+ (get reserved-quantity sell-order) trade-quantity),
        order-status: (if (is-eq (- (get quantity-offered sell-order) trade-quantity) u0) "filled" "partial")
      })
    )
    
    ;; Initialize settlement
    (map-set settlement-records
      {trade-id: trade-id}
      {
        settlement-method: "escrow",
        payment-status: "pending",
        delivery-status: "pending",
        quality-verification: "pending",
        settlement-date: u0,
        delivery-confirmation: "",
        dispute-status: "none"
      }
    )
    
    (var-set next-trade-id (+ trade-id u1))
    (var-set total-trades-executed (+ (var-get total-trades-executed) u1))
    (var-set total-volume-traded (+ (var-get total-volume-traded) total-value))
    
    (ok trade-id)
  )
)

;; Settle a completed trade
(define-public (settle-trade (trade-id uint) (delivery-confirmation (string-ascii 64)) (quality-verified bool))
  (let (
    (trade-record (unwrap! (map-get? trade-records {trade-id: trade-id}) ERR-NOT-FOUND))
    (settlement-record (unwrap! (map-get? settlement-records {trade-id: trade-id}) ERR-NOT-FOUND))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get settlement-status trade-record) "pending") ERR-SETTLEMENT-FAILED)
    
    ;; Update settlement status
    (map-set settlement-records
      {trade-id: trade-id}
      (merge settlement-record {
        payment-status: "completed",
        delivery-status: "completed",
        quality-verification: (if quality-verified "verified" "disputed"),
        settlement-date: block-height,
        delivery-confirmation: delivery-confirmation,
        dispute-status: (if quality-verified "none" "quality-dispute")
      })
    )
    
    ;; Update trade record
    (map-set trade-records
      {trade-id: trade-id}
      (merge trade-record {
        settlement-status: (if quality-verified "completed" "disputed")
      })
    )
    
    (ok true)
  )
)

;; Configure trading pair
(define-public (configure-trading-pair (commodity-type (string-ascii 32)) (base-unit (string-ascii 16)) (price-precision uint) (min-order-size uint) (max-order-size uint) (trading-hours (string-ascii 64)) (settlement-period uint))
  (begin
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set trading-pairs
      {commodity-type: commodity-type}
      {
        base-unit: base-unit,
        price-precision: price-precision,
        minimum-order-size: min-order-size,
        maximum-order-size: max-order-size,
        trading-hours: trading-hours,
        settlement-period: settlement-period,
        quality-tolerance: u5 ;; 5% quality tolerance
      }
    )
    
    (ok true)
  )
)

;; Update daily market data
(define-public (update-market-data (commodity-type (string-ascii 32)) (date uint) (opening-price uint) (closing-price uint) (high-price uint) (low-price uint) (total-volume uint) (number-of-trades uint) (average-quality uint))
  (let (
    (price-volatility (if (> opening-price u0) (/ (* (if (> closing-price opening-price) (- closing-price opening-price) (- opening-price closing-price)) u100) opening-price) u0))
  )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set market-data
      {commodity-type: commodity-type, date: date}
      {
        opening-price: opening-price,
        closing-price: closing-price,
        high-price: high-price,
        low-price: low-price,
        total-volume: total-volume,
        number-of-trades: number-of-trades,
        average-quality: average-quality,
        price-volatility: price-volatility
      }
    )
    
    (ok true)
  )
)

;; Cancel an order (admin only for this simplified implementation)
(define-public (cancel-order (order-id uint) (order-type (string-ascii 8)))
  (begin
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED) ;; Only admin can cancel for now
    
    (if (is-eq order-type "buy")
      (match (map-get? buy-orders {order-id: order-id})
        order-info (begin
          (asserts! (is-eq (get order-status order-info) "active") ERR-NOT-FOUND)
          (map-set buy-orders {order-id: order-id} (merge order-info {order-status: "cancelled"}))
          (ok true)
        )
        ERR-NOT-FOUND
      )
      (match (map-get? sell-orders {order-id: order-id})
        order-info (begin
          (asserts! (is-eq (get order-status order-info) "active") ERR-NOT-FOUND)
          (map-set sell-orders {order-id: order-id} (merge order-info {order-status: "cancelled"}))
          (ok true)
        )
        ERR-NOT-FOUND
      )
    )
  )
)

;; Read-only Functions

;; Get buy order
(define-read-only (get-buy-order (order-id uint))
  (map-get? buy-orders {order-id: order-id})
)

;; Get sell order
(define-read-only (get-sell-order (order-id uint))
  (map-get? sell-orders {order-id: order-id})
)

;; Get trade record
(define-read-only (get-trade-record (trade-id uint))
  (map-get? trade-records {trade-id: trade-id})
)

;; Get settlement record
(define-read-only (get-settlement-record (trade-id uint))
  (map-get? settlement-records {trade-id: trade-id})
)

;; Get trading pair configuration
(define-read-only (get-trading-pair (commodity-type (string-ascii 32)))
  (map-get? trading-pairs {commodity-type: commodity-type})
)

;; Get market data
(define-read-only (get-market-data (commodity-type (string-ascii 32)) (date uint))
  (map-get? market-data {commodity-type: commodity-type, date: date})
)

;; Get order book side
(define-read-only (get-order-book-side (commodity-type (string-ascii 32)) (side (string-ascii 8)))
  (map-get? order-book {commodity-type: commodity-type, side: side})
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-orders: (var-get total-orders-placed),
    total-trades: (var-get total-trades-executed),
    total-volume: (var-get total-volume-traded),
    trading-fee-rate: (var-get trading-fee-rate),
    contract-active: (var-get contract-active)
  }
)

;; Check order status
(define-read-only (get-order-status (order-id uint) (order-type (string-ascii 8)))
  (if (is-eq order-type "buy")
    (match (map-get? buy-orders {order-id: order-id})
      order-info (get order-status order-info)
      "not-found"
    )
    (match (map-get? sell-orders {order-id: order-id})
      order-info (get order-status order-info)
      "not-found"
    )
  )
)

;; Private Functions

;; Helper function to get maximum of two values
(define-private (max (a uint) (b uint))
  (if (> a b) a b)
)

;; Helper function to get minimum of two values
(define-private (min (a uint) (b uint))
  (if (< a b) a b)
)

;; Update order book side
(define-private (update-order-book-side (commodity-type (string-ascii 32)) (side (string-ascii 8)) (quantity uint) (price uint))
  (let (
    (current-book (default-to {total-orders: u0, total-quantity: u0, best-price: u0, average-price: u0, last-updated: u0} (map-get? order-book {commodity-type: commodity-type, side: side})))
  )
    (map-set order-book
      {commodity-type: commodity-type, side: side}
      {
        total-orders: (+ (get total-orders current-book) u1),
        total-quantity: (+ (get total-quantity current-book) quantity),
        best-price: (if (is-eq side "buy") (max price (get best-price current-book)) (if (is-eq (get best-price current-book) u0) price (min price (get best-price current-book)))),
        average-price: (if (> (+ (get total-orders current-book) u1) u0) (/ (+ (* (get average-price current-book) (get total-orders current-book)) price) (+ (get total-orders current-book) u1)) u0),
        last-updated: block-height
      }
    )
  )
)

;; Update trading fee rate (admin only)
(define-public (update-trading-fee-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (<= new-rate u1000) ERR-INVALID-INPUT) ;; Max 10% fee
    (var-set trading-fee-rate new-rate)
    (ok new-rate)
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
