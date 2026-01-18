# CivicScore

A voting behavior reputation oracle smart contract for the Stacks blockchain. CivicScore analyzes participation consistency, informed voting patterns, and democratic engagement while preserving voter anonymity through commitment-reveal schemes and aggregated reputation scores.

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage](#usage)
- [Contract Functions](#contract-functions)
- [Deployment](#deployment)
- [Security Notes](#security-notes)
- [License](#license)

## Overview

CivicScore is designed to incentivize and track democratic participation in on-chain governance. The system rewards voters for consistent engagement, informed decision-making, and sustained participation while maintaining voter privacy through cryptographic commitment-reveal voting mechanisms.

### Key Concepts

- **Commitment-Reveal Voting**: Voters first submit a hash of their vote (commitment), then reveal their actual vote in a separate phase. This prevents vote manipulation and front-running.
- **Reputation Scoring**: Voters earn reputation points based on participation, consistency streaks, and informed voting verification.
- **Tiered System**: Voters are categorized into 10 reputation tiers from "Newcomer" to "Guardian" based on their accumulated reputation score.
- **Oracle Integration**: External oracles can verify whether voters have made "informed" decisions, adding bonus reputation points.

## Features

### Anonymity-Preserving Voting
- Commitment-reveal scheme using SHA256 hashing
- Vote commitments hide actual votes until reveal phase
- Hash includes vote, salt, and voter address for security

### Reputation System
- Score range: 0-1000 points
- Initial reputation: 500 points for new voters
- Three weighted components:
  - Participation bonus: 30 points per vote
  - Consistency streak bonus: Up to 30 points (scales with streak length)
  - Informed voting bonus: 40 points (requires oracle verification)

### 10-Tier Classification
| Tier | Score Range | Name |
|------|-------------|------|
| 1 | 0-100 | Newcomer |
| 2 | 101-200 | Observer |
| 3 | 201-300 | Participant |
| 4 | 301-400 | Contributor |
| 5 | 401-500 | Engaged |
| 6 | 501-600 | Active |
| 7 | 601-700 | Dedicated |
| 8 | 701-800 | Veteran |
| 9 | 801-900 | Champion |
| 10 | 901-1000 | Guardian |

### Proposal Lifecycle
1. **Commitment Phase**: Voters submit hashed votes
2. **Reveal Phase**: Voters reveal actual votes with salt
3. **Completed**: Results are finalized and accessible

### Administrative Controls
- Contract pause/unpause functionality
- Oracle authorization management
- Proposal cancellation capability

## Technical Specifications

| Attribute | Value |
|-----------|-------|
| Blockchain | Stacks |
| Language | Clarity |
| Version | 1.0.0 |
| Contract Type | Governance / Reputation Oracle |

### Data Structures

**Voter Profile**
- `reputation-score`: Current reputation (0-1000)
- `total-votes-cast`: Lifetime vote count
- `proposals-participated`: Number of proposals voted on
- `consistency-streak`: Consecutive voting streak
- `last-vote-block`: Block height of last vote
- `registered-at`: Registration block height
- `is-active`: Active status flag

**Proposal**
- `creator`: Proposal creator address
- `title`: Proposal title (max 64 ASCII characters)
- `description`: Proposal description (max 256 ASCII characters)
- `commitment-end-block`: End of commitment phase
- `reveal-end-block`: End of reveal phase
- `status`: Current status (1=Commitment, 2=Reveal, 3=Completed, 4=Cancelled)
- `total-commitments`: Number of vote commitments
- `total-reveals`: Number of revealed votes
- `yes-votes`, `no-votes`, `abstain-votes`: Vote tallies

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR_UNAUTHORIZED | Caller not authorized |
| u101 | ERR_INVALID_PROPOSAL | Invalid proposal parameters |
| u102 | ERR_ALREADY_VOTED | Voter has already voted |
| u103 | ERR_VOTING_CLOSED | Voting phase has ended |
| u104 | ERR_VOTING_ACTIVE | Voting is still active |
| u105 | ERR_INVALID_COMMITMENT | Invalid commitment hash |
| u106 | ERR_ALREADY_REVEALED | Vote already revealed |
| u107 | ERR_REVEAL_PERIOD_CLOSED | Reveal phase has ended |
| u108 | ERR_COMMITMENT_NOT_FOUND | No commitment found |
| u109 | ERR_INVALID_REVEAL | Reveal does not match commitment |
| u110 | ERR_PROPOSAL_NOT_FOUND | Proposal does not exist |
| u111 | ERR_ORACLE_NOT_AUTHORIZED | Oracle not authorized |
| u112 | ERR_INVALID_SCORE | Invalid reputation score |
| u113 | ERR_ZERO_AMOUNT | Amount cannot be zero |

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) - Clarity development environment
- [Node.js](https://nodejs.org/) (v14 or higher)
- [npm](https://www.npmjs.com/) or [yarn](https://yarnpkg.com/)

### Setup

1. Clone the repository:
```bash
git clone https://github.com/your-username/CivicScore.git
cd CivicScore
```

2. Install dependencies:
```bash
cd CivicScore_contract
npm install
```

3. Verify installation:
```bash
clarinet check
```

### Running Tests

```bash
cd CivicScore_contract
npm test
```

Or using Clarinet directly:
```bash
clarinet test
```

## Usage

### Voter Registration

Before participating in any proposal, voters must register:

```clarity
(contract-call? .CivicScore register-voter)
```

### Creating a Proposal

Create a new proposal with specified commitment and reveal durations:

```clarity
(contract-call? .CivicScore create-proposal
    "Proposal Title"
    "Detailed description of the proposal"
    u100  ;; commitment-duration (in blocks)
    u50   ;; reveal-duration (in blocks)
    u75   ;; informed-threshold
)
```

### Voting Process

**Step 1: Generate Commitment Hash (Off-chain)**

Generate a random 32-byte salt and create the commitment hash:

```javascript
// JavaScript example for generating commitment
const crypto = require('crypto');

const vote = 1; // 1=yes, 2=no, 3=abstain
const salt = crypto.randomBytes(32);
const voterAddress = "ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM";

// Hash: sha256(vote + salt + voter)
// Note: Actual implementation should match Clarity's to-consensus-buff encoding
```

Or use the on-chain helper (less private):
```clarity
(contract-call? .CivicScore calculate-commitment-hash u1 0x... 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)
```

**Step 2: Submit Commitment**

```clarity
(contract-call? .CivicScore submit-commitment u1 0x<commitment-hash>)
```

**Step 3: Wait for Reveal Phase**

After the commitment phase ends, anyone can trigger the reveal phase:

```clarity
(contract-call? .CivicScore start-reveal-phase u1)
```

**Step 4: Reveal Vote**

```clarity
(contract-call? .CivicScore reveal-vote
    u1        ;; proposal-id
    u1        ;; vote (1=yes, 2=no, 3=abstain)
    0x...     ;; salt (same as used in commitment)
)
```

### Querying Data

**Get Voter Profile:**
```clarity
(contract-call? .CivicScore get-voter-profile 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)
```

**Get Proposal Details:**
```clarity
(contract-call? .CivicScore get-proposal u1)
```

**Get Proposal Results (after completion):**
```clarity
(contract-call? .CivicScore get-proposal-results u1)
```

**Get Tier Distribution:**
```clarity
(contract-call? .CivicScore get-tier-distribution)
```

## Contract Functions

### Public Functions

| Function | Description | Access |
|----------|-------------|--------|
| `register-voter` | Register as a new voter | Anyone |
| `create-proposal` | Create a new voting proposal | Anyone |
| `submit-commitment` | Submit hashed vote commitment | Registered voters |
| `start-reveal-phase` | Transition proposal to reveal phase | Anyone (after commitment ends) |
| `reveal-vote` | Reveal committed vote with salt | Committed voters |
| `complete-proposal` | Finalize proposal after reveal phase | Anyone (after reveal ends) |
| `submit-informed-verification` | Submit informed voting verification | Authorized oracles |
| `authorize-oracle` | Authorize a new oracle | Contract owner |
| `revoke-oracle` | Revoke oracle authorization | Contract owner |
| `initialize-tiers` | Initialize reputation tier system | Contract owner |
| `set-contract-paused` | Pause/unpause contract | Contract owner |
| `cancel-proposal` | Cancel an active proposal | Contract owner |

### Read-Only Functions

| Function | Description |
|----------|-------------|
| `get-voter-profile` | Get complete voter profile |
| `get-reputation-score` | Get voter's reputation score |
| `get-voter-tier` | Get voter's anonymized tier level |
| `get-tier-info` | Get tier details by level |
| `get-proposal` | Get proposal details |
| `get-proposal-status` | Get proposal status code |
| `get-proposal-results` | Get voting results (completed only) |
| `has-committed` | Check if voter committed to proposal |
| `has-revealed` | Check if voter revealed vote |
| `get-revealed-vote` | Get revealed vote details |
| `get-total-voters` | Get total registered voter count |
| `get-proposal-count` | Get total proposal count |
| `is-paused` | Check if contract is paused |
| `is-oracle-authorized` | Check oracle authorization status |
| `get-oracle-info` | Get oracle details |
| `get-informed-status` | Get informed voting status |
| `calculate-commitment-hash` | Helper to calculate commitment hash |
| `get-tier-distribution` | Get aggregated tier statistics |

## Deployment

### Local Development (Clarinet Devnet)

1. Start the local development network:
```bash
clarinet integrate
```

2. Deploy the contract:
```bash
clarinet deploy
```

### Testnet Deployment

1. Configure your deployment settings in `settings/Devnet.toml` or `settings/Testnet.toml`

2. Ensure you have testnet STX for deployment fees

3. Deploy using Clarinet:
```bash
clarinet deploy --testnet
```

### Mainnet Deployment

1. Configure `settings/Mainnet.toml` with your mainnet wallet

2. Verify contract thoroughly before deployment:
```bash
clarinet check
clarinet test
```

3. Deploy to mainnet:
```bash
clarinet deploy --mainnet
```

### Post-Deployment Setup

After deploying, the contract owner should:

1. **Initialize Tiers:**
```clarity
(contract-call? .CivicScore initialize-tiers)
```

2. **Authorize Oracles (if using informed voting):**
```clarity
(contract-call? .CivicScore authorize-oracle 'ST... "OracleName")
```

## Security Notes

### Commitment-Reveal Security

- **Salt Generation**: Always generate salts off-chain using cryptographically secure random number generators. Never reuse salts across proposals.
- **Hash Verification**: The contract verifies that `sha256(vote + salt + voter) == commitment_hash` during reveal.
- **Timing**: Ensure votes are committed before the commitment deadline and revealed before the reveal deadline.

### Access Control

- Only the contract deployer (CONTRACT_OWNER) can perform administrative actions
- Oracle authorization is required for informed voting verification
- Contract can be paused by owner in case of emergencies

### Privacy Considerations

- Votes are hidden during the commitment phase
- Revealed votes become public after the reveal phase
- Reputation tiers provide anonymized aggregate statistics
- Individual voter addresses and scores are queryable (by design for transparency)

### Best Practices

1. **For Voters:**
   - Generate commitment hashes off-chain for maximum privacy
   - Store your salt securely until the reveal phase
   - Do not share your salt or vote before revealing

2. **For Proposal Creators:**
   - Set reasonable commitment and reveal durations
   - Consider time zones and block time variability
   - Provide clear proposal descriptions

3. **For Administrators:**
   - Only authorize trusted oracles
   - Monitor for unusual voting patterns
   - Have incident response procedures ready

### Known Limitations

- Reputation scores are public and linkable to addresses
- Contract owner has significant administrative power
- No built-in delegation or vote weighting mechanisms
- Salt storage is user's responsibility

### Audit Status

This contract should undergo a professional security audit before mainnet deployment with significant value at stake.

## License

This project is licensed under the MIT License. See the LICENSE file for details.

---

Built with Clarity on Stacks.
