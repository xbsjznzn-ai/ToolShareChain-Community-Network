;; Community Tool Registry Contract
;; Manages registration and tracking of community-owned tools

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-UNAUTHORIZED (err u104))
(define-constant ERR-INVALID-INPUT (err u105))

;; Data Variables
(define-data-var next-tool-id uint u1)
(define-data-var total-tools uint u0)

;; Data Maps
(define-map tools uint {
  name: (string-ascii 50),
  description: (string-ascii 200),
  owner: principal,
  category: (string-ascii 30),
  condition: uint,
  security-deposit: uint,
  is-available: bool,
  created-at: uint
})

(define-map tool-availability uint {
  available-days: (list 7 uint),
  max-borrow-days: uint
})

(define-map user-tools principal (list 20 uint))

;; Read-Only Functions
(define-read-only (get-tool-info (tool-id uint))
  (map-get? tools tool-id)
)

(define-read-only (get-tool-availability (tool-id uint))
  (map-get? tool-availability tool-id)
)

(define-read-only (get-user-tools (user principal))
  (default-to (list) (map-get? user-tools user))
)

(define-read-only (get-total-tools)
  (var-get total-tools)
)

(define-read-only (is-tool-available (tool-id uint))
  (match (map-get? tools tool-id)
    tool-data (get is-available tool-data)
    false
  )
)

;; Private Helper Functions
(define-private (add-to-user-tools (user principal) (tool-id uint))
  (let (
    (current-tools (get-user-tools user))
    (updated-tools (unwrap-panic (as-max-len? (append current-tools tool-id) u20)))
  )
    (map-set user-tools user updated-tools)
    (ok true)
  )
)

;; Public Functions
(define-public (register-tool 
    (name (string-ascii 50))
    (description (string-ascii 200))
    (category (string-ascii 30))
    (security-deposit uint)
    (available-days (list 7 uint))
    (max-borrow-days uint)
  )
  (let (
    (tool-id (var-get next-tool-id))
  )
    (begin
      ;; Validate inputs
      (asserts! (> (len name) u0) ERR-INVALID-INPUT)
      (asserts! (> (len description) u0) ERR-INVALID-INPUT)
      (asserts! (> max-borrow-days u0) ERR-INVALID-INPUT)
      
      ;; Create tool record
      (map-set tools tool-id {
        name: name,
        description: description,
        owner: tx-sender,
        category: category,
        condition: u10,
        security-deposit: security-deposit,
        is-available: true,
        created-at: block-height
      })
      
      ;; Set availability
      (map-set tool-availability tool-id {
        available-days: available-days,
        max-borrow-days: max-borrow-days
      })
      
      ;; Update counters and user tools
      (var-set next-tool-id (+ tool-id u1))
      (var-set total-tools (+ (var-get total-tools) u1))
      (unwrap-panic (add-to-user-tools tx-sender tool-id))
      
      (ok tool-id)
    )
  )
)

(define-public (update-tool-condition (tool-id uint) (new-condition uint))
  (match (map-get? tools tool-id)
    tool-data (
      begin
        (asserts! (is-eq (get owner tool-data) tx-sender) ERR-UNAUTHORIZED)
        (asserts! (and (>= new-condition u1) (<= new-condition u10)) ERR-INVALID-INPUT)
        
        (map-set tools tool-id (merge tool-data {
          condition: new-condition
        }))
        
        (ok true)
      )
    )
    ERR-NOT-FOUND
  )
)

(define-public (set-tool-availability (tool-id uint) (is-available bool))
  (match (map-get? tools tool-id)
    tool-data (
      begin
        (asserts! (is-eq (get owner tool-data) tx-sender) ERR-UNAUTHORIZED)
        
        (map-set tools tool-id (merge tool-data {
          is-available: is-available
        }))
        
        (ok true)
      )
    )
    ERR-NOT-FOUND
  )
)

(define-public (transfer-ownership (tool-id uint) (new-owner principal))
  (match (map-get? tools tool-id)
    tool-data (
      begin
        (asserts! (is-eq (get owner tool-data) tx-sender) ERR-UNAUTHORIZED)
        
        (map-set tools tool-id (merge tool-data {
          owner: new-owner
        }))
        
        ;; Remove from current owner's list
        (let (
          (current-owner-tools (filter (lambda (id) (not (is-eq id tool-id))) (get-user-tools tx-sender)))
        )
          (map-set user-tools tx-sender current-owner-tools)
        )
        
        ;; Add to new owner's list
        (unwrap-panic (add-to-user-tools new-owner tool-id))
        (ok true)
      )
    )
    ERR-NOT-FOUND
  )
)

