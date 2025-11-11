;; Industrial Respirator Fit Testing Smart Contract
;; Manages fit testing schedules, test results, medical clearances, employee records, and OSHA compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-expired (err u105))
(define-constant err-not-cleared (err u106))
(define-constant err-test-failed (err u107))

;; Data Variables
(define-data-var employee-counter uint u0)
(define-data-var appointment-counter uint u0)
(define-data-var test-result-counter uint u0)
(define-data-var clearance-counter uint u0)

;; Data Maps

;; Administrator roles
(define-map administrators principal bool)

;; Fit test technicians
(define-map technicians principal bool)

;; Medical professionals
(define-map medical-staff principal bool)

;; Employee registry
(define-map employees
    uint
    {
        employee-address: principal,
        name: (string-ascii 100),
        department: (string-ascii 50),
        enrolled-at: uint,
        active: bool
    }
)

;; Employee lookup by address
(define-map employee-lookup principal uint)

;; Medical clearances
(define-map medical-clearances
    uint
    {
        employee-id: uint,
        cleared-by: principal,
        issue-date: uint,
        expiration-date: uint,
        restrictions: (string-ascii 200),
        active: bool
    }
)

;; Fit test appointments
(define-map fit-test-appointments
    uint
    {
        employee-id: uint,
        scheduled-date: uint,
        test-type: (string-ascii 20),
        status: (string-ascii 20),
        created-at: uint
    }
)

;; Fit test results
(define-map fit-test-results
    uint
    {
        appointment-id: uint,
        employee-id: uint,
        technician: principal,
        test-date: uint,
        respirator-model: (string-ascii 50),
        respirator-size: (string-ascii 20),
        test-result: (string-ascii 10),
        fit-factor: uint,
        next-test-due: uint
    }
)

;; Employee compliance status
(define-map compliance-status
    uint
    {
        has-clearance: bool,
        clearance-expires: uint,
        last-fit-test: uint,
        next-fit-test-due: uint,
        compliant: bool
    }
)

;; Respirator assignments
(define-map respirator-assignments
    uint
    {
        respirator-model: (string-ascii 50),
        respirator-size: (string-ascii 20),
        assigned-date: uint,
        active: bool
    }
)

;; Read-only functions

(define-read-only (get-employee (employee-id uint))
    (map-get? employees employee-id)
)

(define-read-only (get-employee-by-address (employee-address principal))
    (match (map-get? employee-lookup employee-address)
        emp-id (map-get? employees emp-id)
        none
    )
)

(define-read-only (get-medical-clearance (clearance-id uint))
    (map-get? medical-clearances clearance-id)
)

(define-read-only (get-fit-test-appointment (appointment-id uint))
    (map-get? fit-test-appointments appointment-id)
)

(define-read-only (get-fit-test-result (result-id uint))
    (map-get? fit-test-results result-id)
)

(define-read-only (get-compliance-status (employee-id uint))
    (map-get? compliance-status employee-id)
)

(define-read-only (get-respirator-assignment (employee-id uint))
    (map-get? respirator-assignments employee-id)
)

(define-read-only (is-administrator (user principal))
    (default-to false (map-get? administrators user))
)

(define-read-only (is-technician (user principal))
    (default-to false (map-get? technicians user))
)

(define-read-only (is-medical-staff (user principal))
    (default-to false (map-get? medical-staff user))
)

(define-read-only (get-employee-counter)
    (ok (var-get employee-counter))
)

;; Role management

(define-public (add-administrator (admin principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set administrators admin true))
    )
)

(define-public (add-technician (technician principal))
    (begin
        (asserts! (or (is-eq tx-sender contract-owner) (is-administrator tx-sender)) err-unauthorized)
        (ok (map-set technicians technician true))
    )
)

(define-public (add-medical-staff (staff principal))
    (begin
        (asserts! (or (is-eq tx-sender contract-owner) (is-administrator tx-sender)) err-unauthorized)
        (ok (map-set medical-staff staff true))
    )
)

;; Employee enrollment

(define-public (enroll-employee 
    (employee-address principal)
    (name (string-ascii 100))
    (department (string-ascii 50)))
    (let
        (
            (new-employee-id (+ (var-get employee-counter) u1))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-administrator tx-sender)) err-unauthorized)
        (asserts! (is-none (map-get? employee-lookup employee-address)) err-already-exists)
        
        (map-set employees new-employee-id {
            employee-address: employee-address,
            name: name,
            department: department,
            enrolled-at: block-height,
            active: true
        })
        
        (map-set employee-lookup employee-address new-employee-id)
        
        (map-set compliance-status new-employee-id {
            has-clearance: false,
            clearance-expires: u0,
            last-fit-test: u0,
            next-fit-test-due: u0,
            compliant: false
        })
        
        (var-set employee-counter new-employee-id)
        (ok new-employee-id)
    )
)

(define-public (update-employee-status (employee-id uint) (active bool))
    (let
        (
            (employee (unwrap! (map-get? employees employee-id) err-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-administrator tx-sender)) err-unauthorized)
        
        (ok (map-set employees employee-id
            (merge employee {active: active})
        ))
    )
)

;; Medical clearance management

(define-public (issue-medical-clearance
    (employee-id uint)
    (expiration-date uint)
    (restrictions (string-ascii 200)))
    (let
        (
            (new-clearance-id (+ (var-get clearance-counter) u1))
            (employee (unwrap! (map-get? employees employee-id) err-not-found))
            (current-compliance (unwrap! (map-get? compliance-status employee-id) err-not-found))
        )
        (asserts! (is-medical-staff tx-sender) err-unauthorized)
        (asserts! (get active employee) err-not-found)
        (asserts! (> expiration-date block-height) err-invalid-input)
        
        (map-set medical-clearances new-clearance-id {
            employee-id: employee-id,
            cleared-by: tx-sender,
            issue-date: block-height,
            expiration-date: expiration-date,
            restrictions: restrictions,
            active: true
        })
        
        (map-set compliance-status employee-id
            (merge current-compliance {
                has-clearance: true,
                clearance-expires: expiration-date
            })
        )
        
        (var-set clearance-counter new-clearance-id)
        (ok new-clearance-id)
    )
)

;; Fit test scheduling

(define-public (schedule-fit-test
    (employee-id uint)
    (scheduled-date uint)
    (test-type (string-ascii 20)))
    (let
        (
            (new-appointment-id (+ (var-get appointment-counter) u1))
            (employee (unwrap! (map-get? employees employee-id) err-not-found))
            (compliance (unwrap! (map-get? compliance-status employee-id) err-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-administrator tx-sender) (is-technician tx-sender)) err-unauthorized)
        (asserts! (get active employee) err-not-found)
        (asserts! (get has-clearance compliance) err-not-cleared)
        
        (map-set fit-test-appointments new-appointment-id {
            employee-id: employee-id,
            scheduled-date: scheduled-date,
            test-type: test-type,
            status: "scheduled",
            created-at: block-height
        })
        
        (var-set appointment-counter new-appointment-id)
        (ok new-appointment-id)
    )
)

(define-public (update-appointment-status (appointment-id uint) (new-status (string-ascii 20)))
    (let
        (
            (appointment (unwrap! (map-get? fit-test-appointments appointment-id) err-not-found))
        )
        (asserts! (or (is-administrator tx-sender) (is-technician tx-sender)) err-unauthorized)
        
        (ok (map-set fit-test-appointments appointment-id
            (merge appointment {status: new-status})
        ))
    )
)

;; Fit test result documentation

(define-public (record-fit-test-result
    (appointment-id uint)
    (respirator-model (string-ascii 50))
    (respirator-size (string-ascii 20))
    (test-result (string-ascii 10))
    (fit-factor uint))
    (let
        (
            (new-result-id (+ (var-get test-result-counter) u1))
            (appointment (unwrap! (map-get? fit-test-appointments appointment-id) err-not-found))
            (employee-id (get employee-id appointment))
            (compliance (unwrap! (map-get? compliance-status employee-id) err-not-found))
            (next-test-due (+ block-height u52560))  ;; Approximately 1 year in blocks
        )
        (asserts! (is-technician tx-sender) err-unauthorized)
        
        (map-set fit-test-results new-result-id {
            appointment-id: appointment-id,
            employee-id: employee-id,
            technician: tx-sender,
            test-date: block-height,
            respirator-model: respirator-model,
            respirator-size: respirator-size,
            test-result: test-result,
            fit-factor: fit-factor,
            next-test-due: next-test-due
        })
        
        ;; Update compliance status
        (map-set compliance-status employee-id
            (merge compliance {
                last-fit-test: block-height,
                next-fit-test-due: next-test-due,
                compliant: (and 
                    (get has-clearance compliance)
                    (is-eq test-result "pass")
                )
            })
        )
        
        ;; Update respirator assignment if test passed
        (if (is-eq test-result "pass")
            (map-set respirator-assignments employee-id {
                respirator-model: respirator-model,
                respirator-size: respirator-size,
                assigned-date: block-height,
                active: true
            })
            true
        )
        
        ;; Update appointment status
        (map-set fit-test-appointments appointment-id
            (merge appointment {status: "completed"})
        )
        
        (var-set test-result-counter new-result-id)
        (ok new-result-id)
    )
)

;; Compliance verification

(define-public (verify-compliance (employee-id uint))
    (let
        (
            (employee (unwrap! (map-get? employees employee-id) err-not-found))
            (compliance (unwrap! (map-get? compliance-status employee-id) err-not-found))
        )
        (asserts! (get active employee) err-not-found)
        
        (let
            (
                (clearance-valid (and 
                    (get has-clearance compliance)
                    (> (get clearance-expires compliance) block-height)
                ))
                (fit-test-valid (and
                    (> (get last-fit-test compliance) u0)
                    (> (get next-fit-test-due compliance) block-height)
                ))
                (is-compliant (and clearance-valid fit-test-valid))
            )
            
            (map-set compliance-status employee-id
                (merge compliance {compliant: is-compliant})
            )
            
            (ok is-compliant)
        )
    )
)

;; Respirator assignment management

(define-public (update-respirator-assignment
    (employee-id uint)
    (respirator-model (string-ascii 50))
    (respirator-size (string-ascii 20))
    (active bool))
    (let
        (
            (employee (unwrap! (map-get? employees employee-id) err-not-found))
        )
        (asserts! (or (is-administrator tx-sender) (is-technician tx-sender)) err-unauthorized)
        
        (ok (map-set respirator-assignments employee-id {
            respirator-model: respirator-model,
            respirator-size: respirator-size,
            assigned-date: block-height,
            active: active
        }))
    )
)

