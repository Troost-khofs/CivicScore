;; title: CivicScore
;; version: 1.0.0
;; summary: Voting behavior reputation oracle with anonymity-preserving mechanics
;; description: Analyzes participation consistency, informed voting patterns, and
;;              democratic engagement while preserving voter anonymity through
;;              commitment-reveal schemes and aggregated reputation scores.

;; ============================================
;; TRAITS
;; ============================================

;; ============================================
;; CONSTANTS
;; ============================================

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_PROPOSAL (err u101))
(define-constant ERR_ALREADY_VOTED (err u102))
(define-constant ERR_VOTING_CLOSED (err u103))
(define-constant ERR_VOTING_ACTIVE (err u104))
(define-constant ERR_INVALID_COMMITMENT (err u105))
(define-constant ERR_ALREADY_REVEALED (err u106))
(define-constant ERR_REVEAL_PERIOD_CLOSED (err u107))
(define-constant ERR_COMMITMENT_NOT_FOUND (err u108))
(define-constant ERR_INVALID_REVEAL (err u109))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u110))
(define-constant ERR_ORACLE_NOT_AUTHORIZED (err u111))
(define-constant ERR_INVALID_SCORE (err u112))
(define-constant ERR_ZERO_AMOUNT (err u113))

;; Proposal status constants
(define-constant STATUS_COMMITMENT_PHASE u1)
(define-constant STATUS_REVEAL_PHASE u2)
(define-constant STATUS_COMPLETED u3)
(define-constant STATUS_CANCELLED u4)

;; Reputation score bounds
(define-constant MIN_REPUTATION u0)
(define-constant MAX_REPUTATION u1000)
(define-constant INITIAL_REPUTATION u500)

;; Voting weights
(define-constant PARTICIPATION_WEIGHT u30)
(define-constant CONSISTENCY_WEIGHT u30)
(define-constant INFORMED_VOTING_WEIGHT u40)

;; ============================================
;; DATA VARIABLES
;; ============================================

;; Proposal counter
(define-data-var proposal-counter uint u0)

;; Total registered voters
(define-data-var total-voters uint u0)

;; Contract paused state
(define-data-var contract-paused bool false)

;; ============================================
;; DATA MAPS
;; ============================================

;; Voter profiles - stores aggregated reputation data
(define-map voter-profiles
    principal
    {
        reputation-score: uint,
        total-votes-cast: uint,
        proposals-participated: uint,
        consistency-streak: uint,
        last-vote-block: uint,
        registered-at: uint,
        is-active: bool
    }
)

;; Proposals for voting
(define-map proposals
    uint
    {
        creator: principal,
        title: (string-ascii 64),
        description: (string-ascii 256),
        created-at: uint,
        commitment-end-block: uint,
        reveal-end-block: uint,
        status: uint,
        total-commitments: uint,
        total-reveals: uint,
        yes-votes: uint,
        no-votes: uint,
        abstain-votes: uint,
        informed-threshold: uint
    }
)

;; Anonymous vote commitments (hash of vote + salt)
(define-map vote-commitments
    { proposal-id: uint, voter: principal }
    {
        commitment-hash: (buff 32),
        committed-at: uint,
        revealed: bool
    }
)

;; Revealed votes (only stored after reveal phase)
(define-map revealed-votes
    { proposal-id: uint, voter: principal }
    {
        vote: uint,  ;; 1 = yes, 2 = no, 3 = abstain
        revealed-at: uint,
        informed-vote-bonus: bool
    }
)

;; Authorized oracles for informed voting verification
(define-map authorized-oracles
    principal
    {
        name: (string-ascii 32),
        authorized-at: uint,
        is-active: bool
    }
)

;; Informed voting data provided by oracles
(define-map informed-voting-data
    { proposal-id: uint, voter: principal }
    {
        oracle: principal,
        is-informed: bool,
        verified-at: uint
    }
)

;; Anonymized reputation tiers (for public queries without revealing identity)
(define-map reputation-tiers
    uint  ;; tier level (1-10)
    {
        min-score: uint,
        max-score: uint,
        tier-name: (string-ascii 20),
        voter-count: uint
    }
)

;; ============================================
;; PRIVATE FUNCTIONS
;; ============================================

;; Check if caller is contract owner
(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT_OWNER)
)

;; Check if oracle is authorized
(define-private (is-authorized-oracle (oracle principal))
    (match (map-get? authorized-oracles oracle)
        oracle-data (get is-active oracle-data)
        false
    )
)

;; Calculate reputation tier from score
(define-private (get-tier-from-score (score uint))
    (if (<= score u100) u1
        (if (<= score u200) u2
            (if (<= score u300) u3
                (if (<= score u400) u4
                    (if (<= score u500) u5
                        (if (<= score u600) u6
                            (if (<= score u700) u7
                                (if (<= score u800) u8
                                    (if (<= score u900) u9
                                        u10
                                    )
                                )
                            )
                        )
                    )
                )
            )
        )
    )
)

;; Update tier voter count
(define-private (update-tier-count (old-score uint) (new-score uint))
    (let (
        (old-tier (get-tier-from-score old-score))
        (new-tier (get-tier-from-score new-score))
    )
        (if (is-eq old-tier new-tier)
            true
            (begin
                ;; Decrement old tier
                (match (map-get? reputation-tiers old-tier)
                    tier-data
                    (map-set reputation-tiers old-tier
                        (merge tier-data { voter-count: (if (> (get voter-count tier-data) u0)
                                                            (- (get voter-count tier-data) u1)
                                                            u0) }))
                    true
                )
                ;; Increment new tier
                (match (map-get? reputation-tiers new-tier)
                    tier-data
                    (map-set reputation-tiers new-tier
                        (merge tier-data { voter-count: (+ (get voter-count tier-data) u1) }))
                    true
                )
            )
        )
    )
)

;; Calculate new reputation score
(define-private (calculate-reputation-update
    (current-score uint)
    (participated bool)
    (is-informed bool)
    (streak uint))
    (let (
        (participation-bonus (if participated PARTICIPATION_WEIGHT u0))
        (informed-bonus (if is-informed INFORMED_VOTING_WEIGHT u0))
        (streak-bonus (if (> streak u5) CONSISTENCY_WEIGHT
                         (if (> streak u2) (/ CONSISTENCY_WEIGHT u2) u0)))
        (total-bonus (+ participation-bonus (+ informed-bonus streak-bonus)))
        (new-score (+ current-score total-bonus))
    )
        (if (> new-score MAX_REPUTATION) MAX_REPUTATION new-score)
    )
)

;; ============================================
;; PUBLIC FUNCTIONS
;; ============================================

;; Register as a voter
(define-public (register-voter)
    (let (
        (caller tx-sender)
    )
        (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
        (asserts! (is-none (map-get? voter-profiles caller)) ERR_ALREADY_VOTED)

        (map-set voter-profiles caller {
            reputation-score: INITIAL_REPUTATION,
            total-votes-cast: u0,
            proposals-participated: u0,
            consistency-streak: u0,
            last-vote-block: u0,
            registered-at: stacks-block-height,
            is-active: true
        })

        (var-set total-voters (+ (var-get total-voters) u1))

        ;; Update tier count for initial tier
        (match (map-get? reputation-tiers (get-tier-from-score INITIAL_REPUTATION))
            tier-data
            (map-set reputation-tiers (get-tier-from-score INITIAL_REPUTATION)
                (merge tier-data { voter-count: (+ (get voter-count tier-data) u1) }))
            true
        )

        (ok true)
    )
)

;; Create a new proposal
(define-public (create-proposal
    (title (string-ascii 64))
    (description (string-ascii 256))
    (commitment-duration uint)
    (reveal-duration uint)
    (informed-threshold uint))
    (let (
        (proposal-id (+ (var-get proposal-counter) u1))
        (caller tx-sender)
    )
        (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
        (asserts! (> commitment-duration u0) ERR_ZERO_AMOUNT)
        (asserts! (> reveal-duration u0) ERR_ZERO_AMOUNT)

        (map-set proposals proposal-id {
            creator: caller,
            title: title,
            description: description,
            created-at: stacks-block-height,
            commitment-end-block: (+ stacks-block-height commitment-duration),
            reveal-end-block: (+ stacks-block-height (+ commitment-duration reveal-duration)),
            status: STATUS_COMMITMENT_PHASE,
            total-commitments: u0,
            total-reveals: u0,
            yes-votes: u0,
            no-votes: u0,
            abstain-votes: u0,
            informed-threshold: informed-threshold
        })

        (var-set proposal-counter proposal-id)
        (ok proposal-id)
    )
)

;; Submit vote commitment (anonymity-preserving)
;; commitment-hash = sha256(vote + salt + voter)
(define-public (submit-commitment (proposal-id uint) (commitment-hash (buff 32)))
    (let (
        (caller tx-sender)
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    )
        (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
        (asserts! (is-some (map-get? voter-profiles caller)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status proposal) STATUS_COMMITMENT_PHASE) ERR_VOTING_CLOSED)
        (asserts! (<= stacks-block-height (get commitment-end-block proposal)) ERR_VOTING_CLOSED)
        (asserts! (is-none (map-get? vote-commitments { proposal-id: proposal-id, voter: caller }))
                  ERR_ALREADY_VOTED)

        (map-set vote-commitments { proposal-id: proposal-id, voter: caller } {
            commitment-hash: commitment-hash,
            committed-at: stacks-block-height,
            revealed: false
        })

        ;; Update proposal commitment count
        (map-set proposals proposal-id
            (merge proposal { total-commitments: (+ (get total-commitments proposal) u1) }))

        (ok true)
    )
)

;; Transition proposal to reveal phase (can be called by anyone after commitment phase ends)
(define-public (start-reveal-phase (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    )
        (asserts! (is-eq (get status proposal) STATUS_COMMITMENT_PHASE) ERR_VOTING_CLOSED)
        (asserts! (> stacks-block-height (get commitment-end-block proposal)) ERR_VOTING_ACTIVE)

        (map-set proposals proposal-id
            (merge proposal { status: STATUS_REVEAL_PHASE }))

        (ok true)
    )
)

;; Reveal vote
;; vote: 1 = yes, 2 = no, 3 = abstain
;; salt: random value used in commitment
(define-public (reveal-vote (proposal-id uint) (vote uint) (salt (buff 32)))
    (let (
        (caller tx-sender)
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (commitment (unwrap! (map-get? vote-commitments { proposal-id: proposal-id, voter: caller })
                            ERR_COMMITMENT_NOT_FOUND))
        (voter-profile (unwrap! (map-get? voter-profiles caller) ERR_UNAUTHORIZED))
        (computed-hash (sha256 (concat (concat (unwrap-panic (to-consensus-buff? vote)) salt)
                                       (unwrap-panic (to-consensus-buff? caller)))))
        (informed-data (map-get? informed-voting-data { proposal-id: proposal-id, voter: caller }))
        (is-informed (match informed-data data (get is-informed data) false))
    )
        (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status proposal) STATUS_REVEAL_PHASE) ERR_REVEAL_PERIOD_CLOSED)
        (asserts! (<= stacks-block-height (get reveal-end-block proposal)) ERR_REVEAL_PERIOD_CLOSED)
        (asserts! (not (get revealed commitment)) ERR_ALREADY_REVEALED)
        (asserts! (or (is-eq vote u1) (or (is-eq vote u2) (is-eq vote u3))) ERR_INVALID_REVEAL)
        (asserts! (is-eq (get commitment-hash commitment) computed-hash) ERR_INVALID_REVEAL)

        ;; Mark commitment as revealed
        (map-set vote-commitments { proposal-id: proposal-id, voter: caller }
            (merge commitment { revealed: true }))

        ;; Store revealed vote
        (map-set revealed-votes { proposal-id: proposal-id, voter: caller } {
            vote: vote,
            revealed-at: stacks-block-height,
            informed-vote-bonus: is-informed
        })

        ;; Update proposal vote counts
        (map-set proposals proposal-id
            (merge proposal {
                total-reveals: (+ (get total-reveals proposal) u1),
                yes-votes: (if (is-eq vote u1) (+ (get yes-votes proposal) u1) (get yes-votes proposal)),
                no-votes: (if (is-eq vote u2) (+ (get no-votes proposal) u1) (get no-votes proposal)),
                abstain-votes: (if (is-eq vote u3) (+ (get abstain-votes proposal) u1) (get abstain-votes proposal))
            }))

        ;; Update voter reputation
        (let (
            (old-score (get reputation-score voter-profile))
            (new-streak (+ (get consistency-streak voter-profile) u1))
            (new-score (calculate-reputation-update old-score true is-informed new-streak))
        )
            (update-tier-count old-score new-score)
            (map-set voter-profiles caller
                (merge voter-profile {
                    reputation-score: new-score,
                    total-votes-cast: (+ (get total-votes-cast voter-profile) u1),
                    proposals-participated: (+ (get proposals-participated voter-profile) u1),
                    consistency-streak: new-streak,
                    last-vote-block: stacks-block-height
                }))
        )

        (ok true)
    )
)

;; Complete proposal (can be called by anyone after reveal phase ends)
(define-public (complete-proposal (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    )
        (asserts! (is-eq (get status proposal) STATUS_REVEAL_PHASE) ERR_VOTING_CLOSED)
        (asserts! (> stacks-block-height (get reveal-end-block proposal)) ERR_VOTING_ACTIVE)

        (map-set proposals proposal-id
            (merge proposal { status: STATUS_COMPLETED }))

        (ok true)
    )
)

;; Oracle: Submit informed voting verification
(define-public (submit-informed-verification
    (proposal-id uint)
    (voter principal)
    (is-informed bool))
    (let (
        (caller tx-sender)
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    )
        (asserts! (is-authorized-oracle caller) ERR_ORACLE_NOT_AUTHORIZED)
        (asserts! (not (is-eq (get status proposal) STATUS_COMPLETED)) ERR_VOTING_CLOSED)

        (map-set informed-voting-data { proposal-id: proposal-id, voter: voter } {
            oracle: caller,
            is-informed: is-informed,
            verified-at: stacks-block-height
        })

        (ok true)
    )
)

;; Admin: Authorize an oracle
(define-public (authorize-oracle (oracle principal) (name (string-ascii 32)))
    (begin
        (asserts! (is-contract-owner) ERR_UNAUTHORIZED)

        (map-set authorized-oracles oracle {
            name: name,
            authorized-at: stacks-block-height,
            is-active: true
        })

        (ok true)
    )
)

;; Admin: Revoke oracle authorization
(define-public (revoke-oracle (oracle principal))
    (let (
        (oracle-data (unwrap! (map-get? authorized-oracles oracle) ERR_ORACLE_NOT_AUTHORIZED))
    )
        (asserts! (is-contract-owner) ERR_UNAUTHORIZED)

        (map-set authorized-oracles oracle
            (merge oracle-data { is-active: false }))

        (ok true)
    )
)

;; Admin: Initialize reputation tiers
(define-public (initialize-tiers)
    (begin
        (asserts! (is-contract-owner) ERR_UNAUTHORIZED)

        (map-set reputation-tiers u1 { min-score: u0, max-score: u100, tier-name: "Newcomer", voter-count: u0 })
        (map-set reputation-tiers u2 { min-score: u101, max-score: u200, tier-name: "Observer", voter-count: u0 })
        (map-set reputation-tiers u3 { min-score: u201, max-score: u300, tier-name: "Participant", voter-count: u0 })
        (map-set reputation-tiers u4 { min-score: u301, max-score: u400, tier-name: "Contributor", voter-count: u0 })
        (map-set reputation-tiers u5 { min-score: u401, max-score: u500, tier-name: "Engaged", voter-count: u0 })
        (map-set reputation-tiers u6 { min-score: u501, max-score: u600, tier-name: "Active", voter-count: u0 })
        (map-set reputation-tiers u7 { min-score: u601, max-score: u700, tier-name: "Dedicated", voter-count: u0 })
        (map-set reputation-tiers u8 { min-score: u701, max-score: u800, tier-name: "Veteran", voter-count: u0 })
        (map-set reputation-tiers u9 { min-score: u801, max-score: u900, tier-name: "Champion", voter-count: u0 })
        (map-set reputation-tiers u10 { min-score: u901, max-score: u1000, tier-name: "Guardian", voter-count: u0 })

        (ok true)
    )
)

;; Admin: Pause/unpause contract
(define-public (set-contract-paused (paused bool))
    (begin
        (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
        (var-set contract-paused paused)
        (ok true)
    )
)

;; Admin: Cancel proposal
(define-public (cancel-proposal (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    )
        (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
        (asserts! (not (is-eq (get status proposal) STATUS_COMPLETED)) ERR_VOTING_CLOSED)

        (map-set proposals proposal-id
            (merge proposal { status: STATUS_CANCELLED }))

        (ok true)
    )
)

;; ============================================
;; READ-ONLY FUNCTIONS
;; ============================================

;; Get voter profile (public - shows reputation data)
(define-read-only (get-voter-profile (voter principal))
    (map-get? voter-profiles voter)
)

;; Get voter reputation score only
(define-read-only (get-reputation-score (voter principal))
    (match (map-get? voter-profiles voter)
        profile (ok (get reputation-score profile))
        ERR_UNAUTHORIZED
    )
)

;; Get anonymized tier for a voter (privacy-preserving)
(define-read-only (get-voter-tier (voter principal))
    (match (map-get? voter-profiles voter)
        profile (ok (get-tier-from-score (get reputation-score profile)))
        ERR_UNAUTHORIZED
    )
)

;; Get tier information
(define-read-only (get-tier-info (tier uint))
    (map-get? reputation-tiers tier)
)

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals proposal-id)
)

;; Get proposal status
(define-read-only (get-proposal-status (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal (ok (get status proposal))
        ERR_PROPOSAL_NOT_FOUND
    )
)

;; Get proposal vote results (only after completion)
(define-read-only (get-proposal-results (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal
        (if (is-eq (get status proposal) STATUS_COMPLETED)
            (ok {
                yes-votes: (get yes-votes proposal),
                no-votes: (get no-votes proposal),
                abstain-votes: (get abstain-votes proposal),
                total-reveals: (get total-reveals proposal)
            })
            ERR_VOTING_ACTIVE
        )
        ERR_PROPOSAL_NOT_FOUND
    )
)

;; Check if voter has committed to proposal
(define-read-only (has-committed (proposal-id uint) (voter principal))
    (is-some (map-get? vote-commitments { proposal-id: proposal-id, voter: voter }))
)

;; Check if voter has revealed vote
(define-read-only (has-revealed (proposal-id uint) (voter principal))
    (match (map-get? vote-commitments { proposal-id: proposal-id, voter: voter })
        commitment (get revealed commitment)
        false
    )
)

;; Get revealed vote (only available after reveal)
(define-read-only (get-revealed-vote (proposal-id uint) (voter principal))
    (map-get? revealed-votes { proposal-id: proposal-id, voter: voter })
)

;; Get total voter count
(define-read-only (get-total-voters)
    (var-get total-voters)
)

;; Get current proposal count
(define-read-only (get-proposal-count)
    (var-get proposal-counter)
)

;; Check if contract is paused
(define-read-only (is-paused)
    (var-get contract-paused)
)

;; Check if address is authorized oracle
(define-read-only (is-oracle-authorized (oracle principal))
    (is-authorized-oracle oracle)
)

;; Get oracle info
(define-read-only (get-oracle-info (oracle principal))
    (map-get? authorized-oracles oracle)
)

;; Get informed voting status for a voter on a proposal
(define-read-only (get-informed-status (proposal-id uint) (voter principal))
    (map-get? informed-voting-data { proposal-id: proposal-id, voter: voter })
)

;; Calculate commitment hash (helper for frontend)
;; Note: Users should generate this off-chain with their own salt for true privacy
(define-read-only (calculate-commitment-hash (vote uint) (salt (buff 32)) (voter principal))
    (sha256 (concat (concat (unwrap-panic (to-consensus-buff? vote)) salt)
                    (unwrap-panic (to-consensus-buff? voter))))
)

;; Get aggregated tier distribution (anonymized statistics)
(define-read-only (get-tier-distribution)
    {
        tier-1: (default-to u0 (match (map-get? reputation-tiers u1) t (some (get voter-count t)) none)),
        tier-2: (default-to u0 (match (map-get? reputation-tiers u2) t (some (get voter-count t)) none)),
        tier-3: (default-to u0 (match (map-get? reputation-tiers u3) t (some (get voter-count t)) none)),
        tier-4: (default-to u0 (match (map-get? reputation-tiers u4) t (some (get voter-count t)) none)),
        tier-5: (default-to u0 (match (map-get? reputation-tiers u5) t (some (get voter-count t)) none)),
        tier-6: (default-to u0 (match (map-get? reputation-tiers u6) t (some (get voter-count t)) none)),
        tier-7: (default-to u0 (match (map-get? reputation-tiers u7) t (some (get voter-count t)) none)),
        tier-8: (default-to u0 (match (map-get? reputation-tiers u8) t (some (get voter-count t)) none)),
        tier-9: (default-to u0 (match (map-get? reputation-tiers u9) t (some (get voter-count t)) none)),
        tier-10: (default-to u0 (match (map-get? reputation-tiers u10) t (some (get voter-count t)) none))
    }
)
