;; Tool Borrowing Coordination Contract
;; Manages tool borrowing requests, approvals, and return tracking

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-FOUND (err u200))
(define-constant ERR-UNAUTHORIZED (err u201))
(define-constant ERR-NOT-AVAILABLE (err u203))
(define-constant ERR-INVALID-DATES (err u204))
(define-constant ERR-INSUFFICIENT-DEPOSIT (err u205))
(define-constant ERR-INVALID-STATUS (err u207))

;; Data Variables
(define-data-var next-request-id uint u1)
(define-data-var total-requests uint u0)

;; Data Maps
(define-map borrow-requests uint {
  tool-id: uint,
  borrower: principal,
  tool-owner: principal,
  start-block: uint,
  end-block: uint,
  status: (string-ascii 20),
  security-deposit: uint,
  created-at: uint
})

(define-map active-borrows uint {
  request-id: uint,
  tool-id: uint,
  borrower: principal,
  expected-return-block: uint,
  deposit-held: uint
})

(define-map user-borrow-history principal (list 50 uint))
(define-map security-deposits principal uint)

(define-map borrower-ratings principal {
  total-borrows: uint,
  average-rating: uint,
  on-time-returns: uint
})

;; Read-Only Functions
(define-read-only (get-borrow-request (request-id uint))
  (map-get? borrow-requests request-id)
)

(define-read-only (get-active-borrow (tool-id uint))
  (map-get? active-borrows tool-id)
)

(define-read-only (get-user-borrow-history (user principal))
  (default-to (list) (map-get? user-borrow-history user))
)

(define-read-only (get-borrower-rating (borrower principal))
  (map-get? borrower-ratings borrower)
)

(define-read-only (get-security-deposit-balance (user principal))
  (default-to u0 (map-get? security-deposits user))
)

(define-read-only (get-total-requests)
  (var-get total-requests)
)

;; Private Helper Functions
(define-private (add-to-user-history (user principal) (request-id uint))
  (let (
    (current-history (get-user-borrow-history user))
    (updated-history (unwrap-panic (as-max-len? (append current-history request-id) u50)))
  )
    (map-set user-borrow-history user updated-history)
    (ok true)
  )
)

;; Public Functions
(define-public (request-borrow (tool-id uint) (start-block uint) (end-block uint))
  (let (
    (request-id (var-get next-request-id))
    (security-deposit u100) ;; Simplified
    (tool-owner 'ST1HTBVD3JG9C05J7HBJTHGR0GGW7KXW28M5JS8QE) ;; Simplified
  )
    (begin
      ;; Validate input
      (asserts! (> end-block start-block) ERR-INVALID-DATES)
      (asserts! (> start-block block-height) ERR-INVALID-DATES)
      
      ;; Create borrow request
      (map-set borrow-requests request-id {
        tool-id: tool-id,
        borrower: tx-sender,
        tool-owner: tool-owner,
        start-block: start-block,
        end-block: end-block,
        status: "pending",
        security-deposit: security-deposit,
        created-at: block-height
      })
      
      ;; Update counters and history
      (var-set next-request-id (+ request-id u1))
      (var-set total-requests (+ (var-get total-requests) u1))
      (unwrap-panic (add-to-user-history tx-sender request-id))
      
      (ok request-id)
    )
  )
)

(define-public (approve-request (request-id uint) (approved bool))
  (match (map-get? borrow-requests request-id)
    request-data (
      begin
        (asserts! (is-eq (get tool-owner request-data) tx-sender) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status request-data) "pending") ERR-INVALID-STATUS)
        
        (map-set borrow-requests request-id (merge request-data {
          status: (if approved "approved" "cancelled")
        }))
        
        (ok approved)
      )
    )
    ERR-NOT-FOUND
  )
)

(define-public (checkout-tool (request-id uint))
  (match (map-get? borrow-requests request-id)
    request-data (
      begin
        (asserts! (is-eq (get borrower request-data) tx-sender) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status request-data) "approved") ERR-INVALID-STATUS)
        (asserts! (<= (get start-block request-data) block-height) ERR-INVALID-DATES)
        
        (let (
          (deposit-amount (get security-deposit request-data))
          (current-balance (get-security-deposit-balance tx-sender))
        )
          (asserts! (>= current-balance deposit-amount) ERR-INSUFFICIENT-DEPOSIT)
          
          ;; Update deposit balance
          (map-set security-deposits tx-sender (- current-balance deposit-amount))
          
          ;; Update request status
          (map-set borrow-requests request-id (merge request-data {
            status: "active"
          }))
          
          ;; Create active borrow record
          (map-set active-borrows (get tool-id request-data) {
            request-id: request-id,
            tool-id: (get tool-id request-data),
            borrower: tx-sender,
            expected-return-block: (get end-block request-data),
            deposit-held: deposit-amount
          })
          
          (ok true)
        )
      )
    )
    ERR-NOT-FOUND
  )
)

(define-public (return-tool (request-id uint) (condition-rating uint))
  (match (map-get? borrow-requests request-id)
    request-data (
      begin
        (asserts! (is-eq (get borrower request-data) tx-sender) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status request-data) "active") ERR-INVALID-STATUS)
        (asserts! (and (>= condition-rating u1) (<= condition-rating u10)) ERR-INVALID-STATUS)
        
        (let (
          (tool-id (get tool-id request-data))
          (is-on-time (<= block-height (get end-block request-data)))
          (deposit-amount (get security-deposit request-data))
          (penalty (if is-on-time u0 (/ deposit-amount u10)))
          (return-amount (- deposit-amount penalty))
          (current-balance (get-security-deposit-balance tx-sender))
        )
          ;; Update request status
          (map-set borrow-requests request-id (merge request-data {
            status: "completed"
          }))
          
          ;; Remove active borrow record
          (map-delete active-borrows tool-id)
          
          ;; Return deposit
          (map-set security-deposits tx-sender (+ current-balance return-amount))
          
          (ok {
            returned: return-amount,
            penalty: penalty,
            on-time: is-on-time
          })
        )
      )
    )
    ERR-NOT-FOUND
  )
)

(define-public (deposit-security-funds (amount uint))
  (let (
    (current-balance (get-security-deposit-balance tx-sender))
  )
    (map-set security-deposits tx-sender (+ current-balance amount))
    (ok (+ current-balance amount))
  )
)

(define-public (withdraw-security-funds (amount uint))
  (let (
    (current-balance (get-security-deposit-balance tx-sender))
  )
    (asserts! (>= current-balance amount) ERR-INSUFFICIENT-DEPOSIT)
    (map-set security-deposits tx-sender (- current-balance amount))
    (ok (- current-balance amount))
  )
)

