;; Get current update counter
(define-read-only (get-update-counter)
  (var-get global-update-counter))

;; Check if a rate is stale
(define-read-only (is-rate-stale (base (string-ascii 10)) (quote (string-ascii 10)))
  (match (map-get? exchange-rates {base: base, quote: quote})
    rate-data (>= (- (var-get global-update-counter) (get last-updated rate-data)) MAX-RATE-AGE)
    true));; Multi-Currency Wallet with Live Exchange Rates
;; Contract for managing multiple currencies with real-time exchange rate updates

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INSUFFICIENT-BALANCE (err u101))
(define-constant ERR-CURRENCY-NOT-FOUND (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-SAME-CURRENCY (err u104))
(define-constant ERR-STALE-RATE (err u105))

;; Contract owner (can add/remove oracles)
(define-constant CONTRACT-OWNER tx-sender)

;; Maximum age of exchange rate in update cycles (oracles should update regularly)
(define-constant MAX-RATE-AGE u100)

;; Global update counter for tracking rate freshness
(define-data-var global-update-counter uint u0)

;; Data structures
(define-map user-balances 
  {user: principal, currency: (string-ascii 10)} 
  {balance: uint})

(define-map exchange-rates 
  {base: (string-ascii 10), quote: (string-ascii 10)} 
  {rate: uint, decimals: uint, last-updated: uint, update-counter: uint})

(define-map authorized-oracles 
  principal 
  bool)

(define-map supported-currencies 
  (string-ascii 10) 
  {name: (string-ascii 50), decimals: uint, is-active: bool})

;; Initialize contract with owner as first oracle
(map-set authorized-oracles CONTRACT-OWNER true)

;; Add supported currencies (USD as base currency)
(map-set supported-currencies "USD" {name: "US Dollar", decimals: u2, is-active: true})
(map-set supported-currencies "EUR" {name: "Euro", decimals: u2, is-active: true})
(map-set supported-currencies "GBP" {name: "British Pound", decimals: u2, is-active: true})
(map-set supported-currencies "BTC" {name: "Bitcoin", decimals: u8, is-active: true})
(map-set supported-currencies "STX" {name: "Stacks", decimals: u6, is-active: true})

;; Oracle management functions
(define-public (add-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set authorized-oracles oracle true)
    (ok true)))

(define-public (remove-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-delete authorized-oracles oracle)
    (ok true)))

;; Currency management
(define-public (add-currency (code (string-ascii 10)) (name (string-ascii 50)) (decimals uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set supported-currencies code {name: name, decimals: decimals, is-active: true})
    (ok true)))

(define-public (deactivate-currency (code (string-ascii 10)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (match (map-get? supported-currencies code)
      currency (begin
                 (map-set supported-currencies code (merge currency {is-active: false}))
                 (ok true))
      ERR-CURRENCY-NOT-FOUND)))

;; Exchange rate updates (only authorized oracles)
(define-public (update-exchange-rate (base (string-ascii 10)) (quote (string-ascii 10)) (rate uint) (decimals uint))
  (let (
    (oracle-authorized (default-to false (map-get? authorized-oracles tx-sender)))
    (current-counter (var-get global-update-counter))
    (new-counter (+ current-counter u1))
  )
    (asserts! oracle-authorized ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? supported-currencies base)) ERR-CURRENCY-NOT-FOUND)
    (asserts! (is-some (map-get? supported-currencies quote)) ERR-CURRENCY-NOT-FOUND)
    (asserts! (> rate u0) ERR-INVALID-AMOUNT)
    
    ;; Update global counter
    (var-set global-update-counter new-counter)
    
    ;; Update exchange rate with new counter
    (map-set exchange-rates 
      {base: base, quote: quote} 
      {rate: rate, decimals: decimals, last-updated: new-counter, update-counter: new-counter})
    (ok true)))

;; Wallet functions
(define-public (deposit (currency (string-ascii 10)) (amount uint))
  (let ((current-balance (default-to u0 (get balance (map-get? user-balances {user: tx-sender, currency: currency})))))
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (is-some (map-get? supported-currencies currency)) ERR-CURRENCY-NOT-FOUND)
    (map-set user-balances 
      {user: tx-sender, currency: currency} 
      {balance: (+ current-balance amount)})
    (ok amount)))

(define-public (withdraw (currency (string-ascii 10)) (amount uint))
  (let ((current-balance (default-to u0 (get balance (map-get? user-balances {user: tx-sender, currency: currency})))))
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= current-balance amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (is-some (map-get? supported-currencies currency)) ERR-CURRENCY-NOT-FOUND)
    (map-set user-balances 
      {user: tx-sender, currency: currency} 
      {balance: (- current-balance amount)})
    (ok amount)))

;; Helper function for power calculation (moved up to avoid dependency issues)
(define-private (power-of-ten (exponent uint))
  (if (is-eq exponent u0) u1
  (if (is-eq exponent u1) u10
  (if (is-eq exponent u2) u100
  (if (is-eq exponent u3) u1000
  (if (is-eq exponent u4) u10000
  (if (is-eq exponent u5) u100000
  (if (is-eq exponent u6) u1000000
  (if (is-eq exponent u7) u10000000
  (if (is-eq exponent u8) u100000000
  u1000000000))))))))))

;; Currency conversion
(define-public (convert-currency (from-currency (string-ascii 10)) (to-currency (string-ascii 10)) (amount uint))
  (let (
    (from-balance (default-to u0 (get balance (map-get? user-balances {user: tx-sender, currency: from-currency}))))
    (rate-data (map-get? exchange-rates {base: from-currency, quote: to-currency}))
    (to-balance (default-to u0 (get balance (map-get? user-balances {user: tx-sender, currency: to-currency}))))
  )
    (asserts! (not (is-eq from-currency to-currency)) ERR-SAME-CURRENCY)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= from-balance amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (is-some (map-get? supported-currencies from-currency)) ERR-CURRENCY-NOT-FOUND)
    (asserts! (is-some (map-get? supported-currencies to-currency)) ERR-CURRENCY-NOT-FOUND)
    
    (match rate-data
      rate-info 
      (let (
        (rate (get rate rate-info))
        (rate-decimals (get decimals rate-info))
        (last-updated (get last-updated rate-info))
        (converted-amount (/ (* amount rate) (power-of-ten rate-decimals)))
        (current-counter (var-get global-update-counter))
        (rate-age (- current-counter last-updated))
      )
        (asserts! (< rate-age MAX-RATE-AGE) ERR-STALE-RATE)
        ;; Deduct from source currency
        (map-set user-balances 
          {user: tx-sender, currency: from-currency} 
          {balance: (- from-balance amount)})
        ;; Add to target currency
        (map-set user-balances 
          {user: tx-sender, currency: to-currency} 
          {balance: (+ to-balance converted-amount)})
        (ok converted-amount))
      ERR-CURRENCY-NOT-FOUND)))

;; Transfer between users
(define-public (transfer (to principal) (currency (string-ascii 10)) (amount uint))
  (let (
    (from-balance (default-to u0 (get balance (map-get? user-balances {user: tx-sender, currency: currency}))))
    (to-balance (default-to u0 (get balance (map-get? user-balances {user: to, currency: currency}))))
  )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= from-balance amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (is-some (map-get? supported-currencies currency)) ERR-CURRENCY-NOT-FOUND)
    
    ;; Deduct from sender
    (map-set user-balances 
      {user: tx-sender, currency: currency} 
      {balance: (- from-balance amount)})
    
    ;; Add to receiver
    (map-set user-balances 
      {user: to, currency: currency} 
      {balance: (+ to-balance amount)})
    
    (ok amount)))

;; Read-only functions
(define-read-only (get-balance (user principal) (currency (string-ascii 10)))
  (default-to u0 (get balance (map-get? user-balances {user: user, currency: currency}))))

(define-read-only (get-exchange-rate (base (string-ascii 10)) (quote (string-ascii 10)))
  (map-get? exchange-rates {base: base, quote: quote}))

(define-read-only (get-all-balances (user principal))
  (list 
    {currency: "USD", balance: (get-balance user "USD")}
    {currency: "EUR", balance: (get-balance user "EUR")}
    {currency: "GBP", balance: (get-balance user "GBP")}
    {currency: "BTC", balance: (get-balance user "BTC")}
    {currency: "STX", balance: (get-balance user "STX")}))

(define-read-only (is-oracle-authorized (oracle principal))
  (default-to false (map-get? authorized-oracles oracle)))

(define-read-only (get-currency-info (code (string-ascii 10)))
  (map-get? supported-currencies code))

(define-read-only (calculate-conversion (from-currency (string-ascii 10)) (to-currency (string-ascii 10)) (amount uint))
  (match (map-get? exchange-rates {base: from-currency, quote: to-currency})
    rate-info 
    (let (
      (rate (get rate rate-info))
      (rate-decimals (get decimals rate-info))
      (last-updated (get last-updated rate-info))
      (converted-amount (/ (* amount rate) (power-of-ten rate-decimals)))
      (current-counter (var-get global-update-counter))
      (rate-age (- current-counter last-updated))
    )
      (if (< rate-age MAX-RATE-AGE)
        (ok {amount: converted-amount, rate: rate, is-stale: false})
        (ok {amount: converted-amount, rate: rate, is-stale: true})))
    ERR-CURRENCY-NOT-FOUND))

;; Portfolio valuation in USD - simplified to avoid dependencies
(define-read-only (get-portfolio-value-usd (user principal))
  (let (
    (usd-balance (get-balance user "USD"))
    (eur-balance (get-balance user "EUR"))
    (gbp-balance (get-balance user "GBP"))
    (btc-balance (get-balance user "BTC"))
    (stx-balance (get-balance user "STX"))
    
    ;; Get exchange rates directly
    (eur-rate (map-get? exchange-rates {base: "EUR", quote: "USD"}))
    (gbp-rate (map-get? exchange-rates {base: "GBP", quote: "USD"}))
    (btc-rate (map-get? exchange-rates {base: "BTC", quote: "USD"}))
    (stx-rate (map-get? exchange-rates {base: "STX", quote: "USD"}))
    (current-counter (var-get global-update-counter))
  )
    (+ usd-balance
       (match eur-rate
         rate-data (if (< (- current-counter (get last-updated rate-data)) MAX-RATE-AGE)
                      (/ (* eur-balance (get rate rate-data)) (power-of-ten (get decimals rate-data)))
                      u0)
         u0)
       (match gbp-rate
         rate-data (if (< (- current-counter (get last-updated rate-data)) MAX-RATE-AGE)
                      (/ (* gbp-balance (get rate rate-data)) (power-of-ten (get decimals rate-data)))
                      u0)
         u0)
       (match btc-rate
         rate-data (if (< (- current-counter (get last-updated rate-data)) MAX-RATE-AGE)
                      (/ (* btc-balance (get rate rate-data)) (power-of-ten (get decimals rate-data)))
                      u0)
         u0)
       (match stx-rate
         rate-data (if (< (- current-counter (get last-updated rate-data)) MAX-RATE-AGE)
                      (/ (* stx-balance (get rate rate-data)) (power-of-ten (get decimals rate-data)))
                      u0)
         u0))))

;; Multi-currency batch transfer - using fold with proper response handling
(define-public (batch-transfer (to principal) (transfers (list 10 {currency: (string-ascii 10), amount: uint})))
  (let ((final-state (fold process-transfer transfers {recipient: to, success: true, error: u0})))
    (if (get success final-state)
        (ok true)
        (err (get error final-state)))))

(define-private (process-transfer 
  (transfer-data {currency: (string-ascii 10), amount: uint})
  (state {recipient: principal, success: bool, error: uint}))
  (if (get success state)
      (let ((transfer-result (transfer (get recipient state) (get currency transfer-data) (get amount transfer-data))))
        (match transfer-result
          success-val {recipient: (get recipient state), success: true, error: u0}
          error-val {recipient: (get recipient state), success: false, error: error-val}))
      state))