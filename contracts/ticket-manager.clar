;; CustomerServiceTicketing - Ticket Manager Contract
;; Customer service ticketing system with transparent issue tracking, automated escalation, and satisfaction measurement

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u3000))
(define-constant ERR_TICKET_NOT_FOUND (err u3001))
(define-constant ERR_CUSTOMER_NOT_FOUND (err u3002))
(define-constant ERR_AGENT_NOT_FOUND (err u3003))
(define-constant ERR_INVALID_STATUS (err u3004))
(define-constant ERR_INVALID_PRIORITY (err u3005))
(define-constant ERR_ALREADY_ASSIGNED (err u3006))
(define-constant ERR_SLA_BREACH (err u3007))
(define-constant ERR_INVALID_RATING (err u3008))
(define-constant ERR_ALREADY_RATED (err u3009))
(define-constant ERR_TICKET_CLOSED (err u3010))
(define-constant ERR_INVALID_ESCALATION (err u3011))

;; Ticket priorities
(define-constant PRIORITY_LOW u1)
(define-constant PRIORITY_NORMAL u2)
(define-constant PRIORITY_HIGH u3)
(define-constant PRIORITY_URGENT u4)
(define-constant PRIORITY_CRITICAL u5)

;; Ticket statuses
(define-constant STATUS_OPEN u1)
(define-constant STATUS_ASSIGNED u2)
(define-constant STATUS_IN_PROGRESS u3)
(define-constant STATUS_PENDING u4)
(define-constant STATUS_RESOLVED u5)
(define-constant STATUS_CLOSED u6)
(define-constant STATUS_ESCALATED u7)

;; Agent roles
(define-constant ROLE_AGENT u1)
(define-constant ROLE_SUPERVISOR u2)
(define-constant ROLE_MANAGER u3)
(define-constant ROLE_ADMIN u4)

;; Customer tiers
(define-constant TIER_BASIC u1)
(define-constant TIER_PREMIUM u2)
(define-constant TIER_ENTERPRISE u3)

;; SLA response times (in blocks)
(define-constant SLA_CRITICAL u144)    ;; 24 hours
(define-constant SLA_URGENT u432)      ;; 72 hours
(define-constant SLA_HIGH u1008)       ;; 1 week
(define-constant SLA_NORMAL u2016)     ;; 2 weeks
(define-constant SLA_LOW u4032)        ;; 1 month

;; Data Maps and Variables

;; Customer profiles
(define-map customers
  { customer-id: principal }
  {
    name: (string-ascii 100),
    email: (string-ascii 100),
    tier: uint,
    total-tickets: uint,
    satisfaction-score: uint,
    registration-date: uint,
    active: bool
  }
)

;; Support agent profiles
(define-map agents
  { agent-id: principal }
  {
    name: (string-ascii 100),
    email: (string-ascii 100),
    role: uint,
    specialization: (string-ascii 100),
    active-tickets: uint,
    total-tickets: uint,
    average-rating: uint,
    total-ratings: uint,
    hire-date: uint,
    active: bool
  }
)

;; Support tickets
(define-map tickets
  { ticket-id: uint }
  {
    customer: principal,
    assigned-agent: (optional principal),
    category: (string-ascii 100),
    subject: (string-ascii 200),
    description: (string-ascii 1000),
    priority: uint,
    status: uint,
    created-date: uint,
    assigned-date: (optional uint),
    first-response-date: (optional uint),
    resolved-date: (optional uint),
    closed-date: (optional uint),
    sla-breach: bool,
    escalation-count: uint,
    last-updated: uint,
    customer-rating: (optional uint),
    resolution-notes: (string-ascii 500)
  }
)

;; Ticket responses/communications
(define-map ticket-responses
  { response-id: uint }
  {
    ticket-id: uint,
    responder: principal,
    response-type: (string-ascii 20),
    message: (string-ascii 1000),
    internal-note: bool,
    response-date: uint,
    attachment-hash: (string-ascii 100)
  }
)

;; SLA configurations
(define-map sla-rules
  { rule-id: uint }
  {
    priority: uint,
    customer-tier: uint,
    first-response-time: uint,
    resolution-time: uint,
    escalation-time: uint,
    active: bool
  }
)

;; Escalation tracking
(define-map escalations
  { escalation-id: uint }
  {
    ticket-id: uint,
    from-agent: principal,
    to-agent: principal,
    escalation-reason: (string-ascii 300),
    escalation-date: uint,
    automatic: bool,
    resolved: bool
  }
)

;; Customer satisfaction feedback
(define-map satisfaction-feedback
  { feedback-id: uint }
  {
    ticket-id: uint,
    customer: principal,
    agent: principal,
    overall-rating: uint,
    response-time-rating: uint,
    resolution-quality-rating: uint,
    agent-professionalism-rating: uint,
    comments: (string-ascii 500),
    feedback-date: uint
  }
)

;; Performance metrics
(define-map agent-metrics
  { agent-id: principal, period: uint }
  {
    tickets-handled: uint,
    tickets-resolved: uint,
    average-response-time: uint,
    average-resolution-time: uint,
    customer-satisfaction: uint,
    escalations-received: uint,
    sla-breaches: uint
  }
)

;; Global counters
(define-data-var next-ticket-id uint u1)
(define-data-var next-response-id uint u1)
(define-data-var next-sla-rule-id uint u1)
(define-data-var next-escalation-id uint u1)
(define-data-var next-feedback-id uint u1)
(define-data-var total-customers uint u0)
(define-data-var total-agents uint u0)
(define-data-var total-tickets uint u0)
(define-data-var total-resolved-tickets uint u0)

;; Private Functions

;; Check if user has required role level
(define-private (has-role (user principal) (required-role uint))
  (match (map-get? agents { agent-id: user })
    agent-data
      (or (is-eq user CONTRACT_OWNER)
          (>= (get role agent-data) required-role))
    false
  )
)

;; Calculate SLA deadline based on priority and customer tier
(define-private (calculate-sla-deadline (priority uint) (customer-tier uint))
  (let ((base-time (if (is-eq priority PRIORITY_CRITICAL)
                       SLA_CRITICAL
                       (if (is-eq priority PRIORITY_URGENT)
                           SLA_URGENT
                           (if (is-eq priority PRIORITY_HIGH)
                               SLA_HIGH
                               (if (is-eq priority PRIORITY_NORMAL)
                                   SLA_NORMAL
                                   SLA_LOW))))))
    ;; Adjust based on customer tier
    (let ((multiplier (if (is-eq customer-tier TIER_ENTERPRISE)
                          u50
                          (if (is-eq customer-tier TIER_PREMIUM)
                              u75
                              u100))))
      (/ (* base-time multiplier) u100)
    )
  )
)

;; Check if ticket needs escalation
(define-private (needs-escalation (ticket-id uint))
  (match (map-get? tickets { ticket-id: ticket-id })
    ticket-data
      (let ((customer-data (unwrap! (map-get? customers { customer-id: (get customer ticket-data) }) false))
            (sla-deadline (calculate-sla-deadline (get priority ticket-data) (get tier customer-data)))
            (time-elapsed (- stacks-block-height (get created-date ticket-data))))
        (and (< (get status ticket-data) STATUS_RESOLVED)
             (> time-elapsed sla-deadline))
      )
    false
  )
)

;; Auto-assign ticket based on agent availability and specialization
(define-private (auto-assign-ticket (ticket-id uint) (category (string-ascii 100)))
  ;; Simplified auto-assignment logic
  ;; In production, this would consider agent workload, specialization, and availability
  none  ;; Return none for manual assignment
)

;; Update agent metrics
(define-private (update-agent-metrics (agent-id principal) (metric-type (string-ascii 20)) (value uint))
  ;; Simplified metrics update
  ;; In production, this would aggregate metrics by time periods
  true
)

;; Calculate customer satisfaction score
(define-private (calculate-satisfaction-score (ratings (list 10 uint)))
  ;; Simplified satisfaction calculation
  ;; In production, this would use weighted averages and trend analysis
  (/ (fold + ratings u0) (len ratings))
)

;; Public Functions

;; Register customer
(define-public (register-customer (customer principal) (name (string-ascii 100)) (email (string-ascii 100)) (tier uint))
  (begin
    (asserts! (has-role tx-sender ROLE_ADMIN) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? customers { customer-id: customer })) ERR_CUSTOMER_NOT_FOUND)
    (asserts! (<= tier TIER_ENTERPRISE) ERR_INVALID_STATUS)
    
    (map-set customers { customer-id: customer }
      {
        name: name,
        email: email,
        tier: tier,
        total-tickets: u0,
        satisfaction-score: u80, ;; Default satisfaction score
        registration-date: stacks-block-height,
        active: true
      }
    )
    
    (var-set total-customers (+ (var-get total-customers) u1))
    (ok true)
  )
)

;; Register support agent
(define-public (register-agent (agent principal) (name (string-ascii 100)) (email (string-ascii 100)) (role uint) (specialization (string-ascii 100)))
  (begin
    (asserts! (has-role tx-sender ROLE_ADMIN) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? agents { agent-id: agent })) ERR_AGENT_NOT_FOUND)
    (asserts! (<= role ROLE_ADMIN) ERR_INVALID_STATUS)
    
    (map-set agents { agent-id: agent }
      {
        name: name,
        email: email,
        role: role,
        specialization: specialization,
        active-tickets: u0,
        total-tickets: u0,
        average-rating: u0,
        total-ratings: u0,
        hire-date: stacks-block-height,
        active: true
      }
    )
    
    (var-set total-agents (+ (var-get total-agents) u1))
    (ok true)
  )
)

;; Create support ticket
(define-public (create-ticket (customer principal) (category (string-ascii 100)) (subject (string-ascii 200)) (description (string-ascii 1000)) (priority uint))
  (let ((ticket-id (var-get next-ticket-id))
        (customer-data (unwrap! (map-get? customers { customer-id: customer }) ERR_CUSTOMER_NOT_FOUND)))
    
    (asserts! (or (is-eq tx-sender customer)
                  (has-role tx-sender ROLE_AGENT))
              ERR_UNAUTHORIZED)
    (asserts! (<= priority PRIORITY_CRITICAL) ERR_INVALID_PRIORITY)
    (asserts! (> (len subject) u5) ERR_INVALID_STATUS)
    
    (map-set tickets { ticket-id: ticket-id }
      {
        customer: customer,
        assigned-agent: none,
        category: category,
        subject: subject,
        description: description,
        priority: priority,
        status: STATUS_OPEN,
        created-date: stacks-block-height,
        assigned-date: none,
        first-response-date: none,
        resolved-date: none,
        closed-date: none,
        sla-breach: false,
        escalation-count: u0,
        last-updated: stacks-block-height,
        customer-rating: none,
        resolution-notes: ""
      }
    )
    
    ;; Update customer ticket count
    (map-set customers { customer-id: customer }
      {
        name: (get name customer-data),
        email: (get email customer-data),
        tier: (get tier customer-data),
        total-tickets: (+ (get total-tickets customer-data) u1),
        satisfaction-score: (get satisfaction-score customer-data),
        registration-date: (get registration-date customer-data),
        active: (get active customer-data)
      }
    )
    
    (var-set next-ticket-id (+ ticket-id u1))
    (var-set total-tickets (+ (var-get total-tickets) u1))
    
    (ok ticket-id)
  )
)

;; Assign ticket to agent
(define-public (assign-ticket (ticket-id uint) (agent principal))
  (let ((ticket-data (unwrap! (map-get? tickets { ticket-id: ticket-id }) ERR_TICKET_NOT_FOUND))
        (agent-data (unwrap! (map-get? agents { agent-id: agent }) ERR_AGENT_NOT_FOUND)))
    
    (asserts! (has-role tx-sender ROLE_SUPERVISOR) ERR_UNAUTHORIZED)
    (asserts! (is-none (get assigned-agent ticket-data)) ERR_ALREADY_ASSIGNED)
    (asserts! (< (get status ticket-data) STATUS_RESOLVED) ERR_TICKET_CLOSED)
    
    (map-set tickets { ticket-id: ticket-id }
      {
        customer: (get customer ticket-data),
        assigned-agent: (some agent),
        category: (get category ticket-data),
        subject: (get subject ticket-data),
        description: (get description ticket-data),
        priority: (get priority ticket-data),
        status: STATUS_ASSIGNED,
        created-date: (get created-date ticket-data),
        assigned-date: (some stacks-block-height),
        first-response-date: (get first-response-date ticket-data),
        resolved-date: (get resolved-date ticket-data),
        closed-date: (get closed-date ticket-data),
        sla-breach: (get sla-breach ticket-data),
        escalation-count: (get escalation-count ticket-data),
        last-updated: stacks-block-height,
        customer-rating: (get customer-rating ticket-data),
        resolution-notes: (get resolution-notes ticket-data)
      }
    )
    
    ;; Update agent active ticket count
    (map-set agents { agent-id: agent }
      {
        name: (get name agent-data),
        email: (get email agent-data),
        role: (get role agent-data),
        specialization: (get specialization agent-data),
        active-tickets: (+ (get active-tickets agent-data) u1),
        total-tickets: (+ (get total-tickets agent-data) u1),
        average-rating: (get average-rating agent-data),
        total-ratings: (get total-ratings agent-data),
        hire-date: (get hire-date agent-data),
        active: (get active agent-data)
      }
    )
    
    (ok true)
  )
)

;; Add response to ticket
(define-public (add-response (ticket-id uint) (response-type (string-ascii 20)) (message (string-ascii 1000)) (internal-note bool))
  (let ((response-id (var-get next-response-id))
        (ticket-data (unwrap! (map-get? tickets { ticket-id: ticket-id }) ERR_TICKET_NOT_FOUND)))
    
    (asserts! (or (is-eq tx-sender (get customer ticket-data))
                  (match (get assigned-agent ticket-data)
                    agent (is-eq tx-sender agent)
                    false)
                  (has-role tx-sender ROLE_AGENT))
              ERR_UNAUTHORIZED)
    (asserts! (< (get status ticket-data) STATUS_CLOSED) ERR_TICKET_CLOSED)
    (asserts! (> (len message) u5) ERR_INVALID_STATUS)
    
    (map-set ticket-responses { response-id: response-id }
      {
        ticket-id: ticket-id,
        responder: tx-sender,
        response-type: response-type,
        message: message,
        internal-note: internal-note,
        response-date: stacks-block-height,
        attachment-hash: ""
      }
    )
    
    ;; Update ticket status and first response date if applicable
    (let ((new-status (if (and (is-eq (get status ticket-data) STATUS_ASSIGNED)
                              (not internal-note))
                          STATUS_IN_PROGRESS
                          (get status ticket-data)))
          (first-response (if (and (is-none (get first-response-date ticket-data))
                                  (not internal-note)
                                  (not (is-eq tx-sender (get customer ticket-data))))
                              (some stacks-block-height)
                              (get first-response-date ticket-data))))
      
      (map-set tickets { ticket-id: ticket-id }
        {
          customer: (get customer ticket-data),
          assigned-agent: (get assigned-agent ticket-data),
          category: (get category ticket-data),
          subject: (get subject ticket-data),
          description: (get description ticket-data),
          priority: (get priority ticket-data),
          status: new-status,
          created-date: (get created-date ticket-data),
          assigned-date: (get assigned-date ticket-data),
          first-response-date: first-response,
          resolved-date: (get resolved-date ticket-data),
          closed-date: (get closed-date ticket-data),
          sla-breach: (get sla-breach ticket-data),
          escalation-count: (get escalation-count ticket-data),
          last-updated: stacks-block-height,
          customer-rating: (get customer-rating ticket-data),
          resolution-notes: (get resolution-notes ticket-data)
        }
      )
    )
    
    (var-set next-response-id (+ response-id u1))
    (ok response-id)
  )
)

;; Resolve ticket
(define-public (resolve-ticket (ticket-id uint) (resolution-notes (string-ascii 500)))
  (let ((ticket-data (unwrap! (map-get? tickets { ticket-id: ticket-id }) ERR_TICKET_NOT_FOUND)))
    
    (asserts! (match (get assigned-agent ticket-data)
                agent (is-eq tx-sender agent)
                false)
              ERR_UNAUTHORIZED)
    (asserts! (< (get status ticket-data) STATUS_RESOLVED) ERR_TICKET_CLOSED)
    (asserts! (> (len resolution-notes) u10) ERR_INVALID_STATUS)
    
    (map-set tickets { ticket-id: ticket-id }
      {
        customer: (get customer ticket-data),
        assigned-agent: (get assigned-agent ticket-data),
        category: (get category ticket-data),
        subject: (get subject ticket-data),
        description: (get description ticket-data),
        priority: (get priority ticket-data),
        status: STATUS_RESOLVED,
        created-date: (get created-date ticket-data),
        assigned-date: (get assigned-date ticket-data),
        first-response-date: (get first-response-date ticket-data),
        resolved-date: (some stacks-block-height),
        closed-date: (get closed-date ticket-data),
        sla-breach: (get sla-breach ticket-data),
        escalation-count: (get escalation-count ticket-data),
        last-updated: stacks-block-height,
        customer-rating: (get customer-rating ticket-data),
        resolution-notes: resolution-notes
      }
    )
    
    ;; Update agent active ticket count
    (match (get assigned-agent ticket-data)
      agent
        (match (map-get? agents { agent-id: agent })
          agent-data
            (map-set agents { agent-id: agent }
              {
                name: (get name agent-data),
                email: (get email agent-data),
                role: (get role agent-data),
                specialization: (get specialization agent-data),
                active-tickets: (if (> (get active-tickets agent-data) u0)
                                   (- (get active-tickets agent-data) u1)
                                   u0),
                total-tickets: (get total-tickets agent-data),
                average-rating: (get average-rating agent-data),
                total-ratings: (get total-ratings agent-data),
                hire-date: (get hire-date agent-data),
                active: (get active agent-data)
              }
            )
          false
        )
      true
    )
    
    (var-set total-resolved-tickets (+ (var-get total-resolved-tickets) u1))
    (ok true)
  )
)

;; Close ticket
(define-public (close-ticket (ticket-id uint))
  (let ((ticket-data (unwrap! (map-get? tickets { ticket-id: ticket-id }) ERR_TICKET_NOT_FOUND)))
    
    (asserts! (or (is-eq tx-sender (get customer ticket-data))
                  (has-role tx-sender ROLE_SUPERVISOR))
              ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status ticket-data) STATUS_RESOLVED) ERR_INVALID_STATUS)
    
    (map-set tickets { ticket-id: ticket-id }
      {
        customer: (get customer ticket-data),
        assigned-agent: (get assigned-agent ticket-data),
        category: (get category ticket-data),
        subject: (get subject ticket-data),
        description: (get description ticket-data),
        priority: (get priority ticket-data),
        status: STATUS_CLOSED,
        created-date: (get created-date ticket-data),
        assigned-date: (get assigned-date ticket-data),
        first-response-date: (get first-response-date ticket-data),
        resolved-date: (get resolved-date ticket-data),
        closed-date: (some stacks-block-height),
        sla-breach: (get sla-breach ticket-data),
        escalation-count: (get escalation-count ticket-data),
        last-updated: stacks-block-height,
        customer-rating: (get customer-rating ticket-data),
        resolution-notes: (get resolution-notes ticket-data)
      }
    )
    
    (ok true)
  )
)

;; Rate ticket resolution
(define-public (rate-ticket (ticket-id uint) (overall-rating uint) (response-time-rating uint) (quality-rating uint) (professionalism-rating uint) (comments (string-ascii 500)))
  (let ((feedback-id (var-get next-feedback-id))
        (ticket-data (unwrap! (map-get? tickets { ticket-id: ticket-id }) ERR_TICKET_NOT_FOUND)))
    
    (asserts! (is-eq tx-sender (get customer ticket-data)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status ticket-data) STATUS_RESOLVED) ERR_INVALID_STATUS)
    (asserts! (is-none (get customer-rating ticket-data)) ERR_ALREADY_RATED)
    (asserts! (and (<= overall-rating u5) (> overall-rating u0)) ERR_INVALID_RATING)
    (asserts! (and (<= response-time-rating u5) (> response-time-rating u0)) ERR_INVALID_RATING)
    (asserts! (and (<= quality-rating u5) (> quality-rating u0)) ERR_INVALID_RATING)
    (asserts! (and (<= professionalism-rating u5) (> professionalism-rating u0)) ERR_INVALID_RATING)
    
    (map-set satisfaction-feedback { feedback-id: feedback-id }
      {
        ticket-id: ticket-id,
        customer: tx-sender,
        agent: (default-to tx-sender (get assigned-agent ticket-data)),
        overall-rating: overall-rating,
        response-time-rating: response-time-rating,
        resolution-quality-rating: quality-rating,
        agent-professionalism-rating: professionalism-rating,
        comments: comments,
        feedback-date: stacks-block-height
      }
    )
    
    ;; Update ticket with rating
    (map-set tickets { ticket-id: ticket-id }
      {
        customer: (get customer ticket-data),
        assigned-agent: (get assigned-agent ticket-data),
        category: (get category ticket-data),
        subject: (get subject ticket-data),
        description: (get description ticket-data),
        priority: (get priority ticket-data),
        status: (get status ticket-data),
        created-date: (get created-date ticket-data),
        assigned-date: (get assigned-date ticket-data),
        first-response-date: (get first-response-date ticket-data),
        resolved-date: (get resolved-date ticket-data),
        closed-date: (get closed-date ticket-data),
        sla-breach: (get sla-breach ticket-data),
        escalation-count: (get escalation-count ticket-data),
        last-updated: stacks-block-height,
        customer-rating: (some overall-rating),
        resolution-notes: (get resolution-notes ticket-data)
      }
    )
    
    ;; Update agent rating
    (match (get assigned-agent ticket-data)
      agent
        (match (map-get? agents { agent-id: agent })
          agent-data
            (let ((current-total (get total-ratings agent-data))
                  (current-avg (get average-rating agent-data))
                  (new-total (+ current-total u1))
                  (new-avg (/ (+ (* current-avg current-total) overall-rating) new-total)))
              (map-set agents { agent-id: agent }
                {
                  name: (get name agent-data),
                  email: (get email agent-data),
                  role: (get role agent-data),
                  specialization: (get specialization agent-data),
                  active-tickets: (get active-tickets agent-data),
                  total-tickets: (get total-tickets agent-data),
                  average-rating: new-avg,
                  total-ratings: new-total,
                  hire-date: (get hire-date agent-data),
                  active: (get active agent-data)
                }
              )
            )
          false
        )
      true
    )
    
    (var-set next-feedback-id (+ feedback-id u1))
    (ok feedback-id)
  )
)

;; Read-only functions

;; Get customer profile
(define-read-only (get-customer (customer-id principal))
  (map-get? customers { customer-id: customer-id })
)

;; Get agent profile
(define-read-only (get-agent (agent-id principal))
  (map-get? agents { agent-id: agent-id })
)

;; Get ticket details
(define-read-only (get-ticket (ticket-id uint))
  (map-get? tickets { ticket-id: ticket-id })
)

;; Get ticket response
(define-read-only (get-response (response-id uint))
  (map-get? ticket-responses { response-id: response-id })
)

;; Get satisfaction feedback
(define-read-only (get-feedback (feedback-id uint))
  (map-get? satisfaction-feedback { feedback-id: feedback-id })
)

;; Get system statistics
(define-read-only (get-system-stats)
  {
    total-customers: (var-get total-customers),
    total-agents: (var-get total-agents),
    total-tickets: (var-get total-tickets),
    total-resolved-tickets: (var-get total-resolved-tickets),
    resolution-rate: (if (> (var-get total-tickets) u0)
                        (/ (* (var-get total-resolved-tickets) u100) (var-get total-tickets))
                        u0),
    next-ticket-id: (var-get next-ticket-id),
    next-response-id: (var-get next-response-id)
  }
)

;; Get agent performance summary
(define-read-only (get-agent-performance (agent-id principal))
  (match (map-get? agents { agent-id: agent-id })
    agent-data
      (some {
        active-tickets: (get active-tickets agent-data),
        total-tickets: (get total-tickets agent-data),
        average-rating: (get average-rating agent-data),
        total-ratings: (get total-ratings agent-data),
        specialization: (get specialization agent-data),
        role: (get role agent-data)
      })
    none
  )
)

;; Check if ticket needs escalation
(define-read-only (check-escalation-needed (ticket-id uint))
  (needs-escalation ticket-id)
)

