;; Construction Safety Compliance - Safety Compliance Monitor Contract
;; Tracks worker certifications, safety training, incidents, and OSHA compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-unauthorized (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-params (err u103))
(define-constant err-expired-certification (err u104))
(define-constant err-not-certified (err u105))

;; Certification types
(define-constant cert-osha-10 u1)
(define-constant cert-osha-30 u2)
(define-constant cert-forklift u3)
(define-constant cert-scaffold u4)
(define-constant cert-crane u5)
(define-constant cert-confined-space u6)
(define-constant cert-fall-protection u7)
(define-constant cert-first-aid u8)

;; Incident severity
(define-constant severity-near-miss u1)
(define-constant severity-minor u2)
(define-constant severity-recordable u3)
(define-constant severity-lost-time u4)
(define-constant severity-fatality u5)

;; Incident status
(define-constant status-reported u1)
(define-constant status-investigating u2)
(define-constant status-closed u3)

;; Data Variables
(define-data-var worker-nonce uint u0)
(define-data-var training-nonce uint u0)
(define-data-var incident-nonce uint u0)
(define-data-var inspection-nonce uint u0)

;; Data Maps

;; Worker registry
(define-map workers
    { worker-id: uint }
    {
        worker-hash: (buff 32),
        employer: principal,
        registered-at: uint,
        is-active: bool,
        total-training-hours: uint
    }
)

;; Worker certifications
(define-map worker-certifications
    { worker-id: uint, cert-type: uint }
    {
        issued-date: uint,
        expiration-date: uint,
        issuing-authority: (string-ascii 128),
        is-current: bool,
        cert-number: (string-ascii 64)
    }
)

;; Safety training records
(define-map training-records
    { training-id: uint }
    {
        worker-id: uint,
        course-name: (string-ascii 128),
        training-date: uint,
        duration-hours: uint,
        instructor: (string-ascii 128),
        completion-status: bool,
        certificate-hash: (buff 32)
    }
)

;; Incident reports
(define-map incidents
    { incident-id: uint }
    {
        site-id: uint,
        reporter: principal,
        incident-date: uint,
        severity: uint,
        status: uint,
        worker-involved: uint,
        description-hash: (buff 32),
        root-cause-hash: (buff 32),
        corrective-action-hash: (buff 32),
        reported-at: uint
    }
)

;; OSHA inspections
(define-map osha-inspections
    { inspection-id: uint }
    {
        site-id: uint,
        inspection-date: uint,
        inspector-name: (string-ascii 128),
        violations-found: uint,
        citations-issued: uint,
        penalties-amount: uint,
        abatement-deadline: uint,
        is-resolved: bool
    }
)

;; Job sites
(define-map job-sites
    { site-id: uint }
    {
        site-name: (string-ascii 128),
        contractor: principal,
        location-hash: (buff 32),
        start-date: uint,
        is-active: bool,
        total-incidents: uint,
        days-without-incident: uint,
        last-inspection: uint
    }
)

;; Safety programs
(define-map safety-programs
    { site-id: uint, program-type: (string-ascii 64) }
    {
        implementation-date: uint,
        last-review: uint,
        compliance-status: bool,
        document-hash: (buff 32)
    }
)

;; Read-only functions

;; Get worker details
(define-read-only (get-worker (worker-id uint))
    (map-get? workers { worker-id: worker-id })
)

;; Get worker certification
(define-read-only (get-worker-certification (worker-id uint) (cert-type uint))
    (map-get? worker-certifications { worker-id: worker-id, cert-type: cert-type })
)

;; Check if certification is current
(define-read-only (is-certification-current (worker-id uint) (cert-type uint))
    (match (map-get? worker-certifications { worker-id: worker-id, cert-type: cert-type })
        cert (and 
            (get is-current cert)
            (< block-height (get expiration-date cert))
        )
        false
    )
)

;; Get training record
(define-read-only (get-training-record (training-id uint))
    (map-get? training-records { training-id: training-id })
)

;; Get incident details
(define-read-only (get-incident (incident-id uint))
    (map-get? incidents { incident-id: incident-id })
)

;; Get OSHA inspection
(define-read-only (get-osha-inspection (inspection-id uint))
    (map-get? osha-inspections { inspection-id: inspection-id })
)

;; Get job site details
(define-read-only (get-job-site (site-id uint))
    (map-get? job-sites { site-id: site-id })
)

;; Get safety program
(define-read-only (get-safety-program (site-id uint) (program-type (string-ascii 64)))
    (map-get? safety-programs { site-id: site-id, program-type: program-type })
)

;; Public functions

;; Register a job site
(define-public (register-job-site
    (site-name (string-ascii 128))
    (location-hash (buff 32))
    (start-date uint)
)
    (let
        (
            (contractor tx-sender)
            (site-id (+ u1 (var-get incident-nonce)))
        )
        (ok (map-set job-sites
            { site-id: site-id }
            {
                site-name: site-name,
                contractor: contractor,
                location-hash: location-hash,
                start-date: start-date,
                is-active: true,
                total-incidents: u0,
                days-without-incident: u0,
                last-inspection: u0
            }
        ))
    )
)

;; Register a worker
(define-public (register-worker (worker-hash (buff 32)))
    (let
        (
            (employer tx-sender)
            (new-worker-id (+ (var-get worker-nonce) u1))
        )
        (map-set workers
            { worker-id: new-worker-id }
            {
                worker-hash: worker-hash,
                employer: employer,
                registered-at: block-height,
                is-active: true,
                total-training-hours: u0
            }
        )
        (var-set worker-nonce new-worker-id)
        (ok new-worker-id)
    )
)

;; Add worker certification
(define-public (add-worker-certification
    (worker-id uint)
    (cert-type uint)
    (expiration-date uint)
    (issuing-authority (string-ascii 128))
    (cert-number (string-ascii 64))
)
    (let
        (
            (worker (unwrap! (map-get? workers { worker-id: worker-id }) err-not-found))
            (issuer tx-sender)
        )
        (asserts! (is-eq issuer (get employer worker)) err-unauthorized)
        (asserts! (<= cert-type cert-first-aid) err-invalid-params)
        
        (ok (map-set worker-certifications
            { worker-id: worker-id, cert-type: cert-type }
            {
                issued-date: block-height,
                expiration-date: expiration-date,
                issuing-authority: issuing-authority,
                is-current: true,
                cert-number: cert-number
            }
        ))
    )
)

;; Record safety training
(define-public (record-safety-training
    (worker-id uint)
    (course-name (string-ascii 128))
    (training-date uint)
    (duration-hours uint)
    (instructor (string-ascii 128))
    (certificate-hash (buff 32))
)
    (let
        (
            (worker (unwrap! (map-get? workers { worker-id: worker-id }) err-not-found))
            (recorder tx-sender)
            (new-training-id (+ (var-get training-nonce) u1))
        )
        (asserts! (is-eq recorder (get employer worker)) err-unauthorized)
        
        (map-set training-records
            { training-id: new-training-id }
            {
                worker-id: worker-id,
                course-name: course-name,
                training-date: training-date,
                duration-hours: duration-hours,
                instructor: instructor,
                completion-status: true,
                certificate-hash: certificate-hash
            }
        )
        
        ;; Update worker total training hours
        (map-set workers
            { worker-id: worker-id }
            (merge worker { total-training-hours: (+ (get total-training-hours worker) duration-hours) })
        )
        
        (var-set training-nonce new-training-id)
        (ok new-training-id)
    )
)

;; Report safety incident
(define-public (report-safety-incident
    (site-id uint)
    (incident-date uint)
    (severity uint)
    (worker-involved uint)
    (description-hash (buff 32))
)
    (let
        (
            (reporter tx-sender)
            (new-incident-id (+ (var-get incident-nonce) u1))
            (site (unwrap! (map-get? job-sites { site-id: site-id }) err-not-found))
        )
        (asserts! (<= severity severity-fatality) err-invalid-params)
        
        (map-set incidents
            { incident-id: new-incident-id }
            {
                site-id: site-id,
                reporter: reporter,
                incident-date: incident-date,
                severity: severity,
                status: status-reported,
                worker-involved: worker-involved,
                description-hash: description-hash,
                root-cause-hash: 0x0000000000000000000000000000000000000000000000000000000000000000,
                corrective-action-hash: 0x0000000000000000000000000000000000000000000000000000000000000000,
                reported-at: block-height
            }
        )
        
        ;; Update site incident count
        (map-set job-sites
            { site-id: site-id }
            (merge site { 
                total-incidents: (+ (get total-incidents site) u1),
                days-without-incident: u0
            })
        )
        
        (var-set incident-nonce new-incident-id)
        (ok new-incident-id)
    )
)

;; Update incident investigation
(define-public (update-incident-investigation
    (incident-id uint)
    (root-cause-hash (buff 32))
    (corrective-action-hash (buff 32))
    (new-status uint)
)
    (let
        (
            (incident (unwrap! (map-get? incidents { incident-id: incident-id }) err-not-found))
            (updater tx-sender)
        )
        (asserts! (is-eq updater (get reporter incident)) err-unauthorized)
        
        (ok (map-set incidents
            { incident-id: incident-id }
            (merge incident {
                root-cause-hash: root-cause-hash,
                corrective-action-hash: corrective-action-hash,
                status: new-status
            })
        ))
    )
)

;; Record OSHA inspection
(define-public (record-osha-inspection
    (site-id uint)
    (inspection-date uint)
    (inspector-name (string-ascii 128))
    (violations-found uint)
    (citations-issued uint)
    (penalties-amount uint)
    (abatement-deadline uint)
)
    (let
        (
            (recorder tx-sender)
            (new-inspection-id (+ (var-get inspection-nonce) u1))
            (site (unwrap! (map-get? job-sites { site-id: site-id }) err-not-found))
        )
        (asserts! (is-eq recorder (get contractor site)) err-unauthorized)
        
        (map-set osha-inspections
            { inspection-id: new-inspection-id }
            {
                site-id: site-id,
                inspection-date: inspection-date,
                inspector-name: inspector-name,
                violations-found: violations-found,
                citations-issued: citations-issued,
                penalties-amount: penalties-amount,
                abatement-deadline: abatement-deadline,
                is-resolved: false
            }
        )
        
        ;; Update site last inspection
        (map-set job-sites
            { site-id: site-id }
            (merge site { last-inspection: block-height })
        )
        
        (var-set inspection-nonce new-inspection-id)
        (ok new-inspection-id)
    )
)

;; Implement safety program
(define-public (implement-safety-program
    (site-id uint)
    (program-type (string-ascii 64))
    (document-hash (buff 32))
)
    (let
        (
            (implementer tx-sender)
            (site (unwrap! (map-get? job-sites { site-id: site-id }) err-not-found))
        )
        (asserts! (is-eq implementer (get contractor site)) err-unauthorized)
        
        (ok (map-set safety-programs
            { site-id: site-id, program-type: program-type }
            {
                implementation-date: block-height,
                last-review: block-height,
                compliance-status: true,
                document-hash: document-hash
            }
        ))
    )
)

;; Verify worker for site access
(define-public (verify-worker-for-site (worker-id uint) (required-cert uint))
    (let
        (
            (worker (unwrap! (map-get? workers { worker-id: worker-id }) err-not-found))
        )
        (asserts! (get is-active worker) err-unauthorized)
        (asserts! (is-certification-current worker-id required-cert) err-expired-certification)
        (ok true)
    )
)

