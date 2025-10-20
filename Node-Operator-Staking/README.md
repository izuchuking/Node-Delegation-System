# Decentralized Oracle Network Stake Manager

## Overview

The Decentralized Oracle Network Stake Manager is a comprehensive staking protocol designed for oracle node operators on the Stacks blockchain. This smart contract implements a robust staking mechanism that enables oracle networks to maintain security and reliability through economic incentives, delegation, reward distribution, and penalty systems.

## Features

### Core Functionality

**Operator Management**
- Oracle node operator registration with minimum stake requirements
- Self-stake management with ability to increase stakes
- Commission-based reward distribution model
- Operator reputation scoring system
- Metadata storage for operator information

**Delegation System**
- Token holders can delegate stake to oracle operators
- Support for up to 100 delegators per operator
- Minimum delegation amount enforcement
- Proportional reward distribution after commission deduction
- Active delegation tracking and management

**Reward Distribution**
- Epoch-based reward allocation system
- Automated calculation of reward shares based on stake proportion
- Commission deduction for operators
- Accumulated reward tracking
- Flexible reward withdrawal mechanism

**Slashing and Penalties**
- Protocol violation enforcement through stake slashing
- Evidence-based slashing with proof hash requirements
- Automatic operator suspension after slashing events
- Historical slashing event records
- Cooldown periods post-slashing

**Unstaking Mechanism**
- Mandatory unstaking period of 2016 blocks
- Separate tracking for operator stakes and delegations
- Pending unstake operation queue
- Protection against premature withdrawals

**Suspension System**
- Admin-initiated suspension requests
- Self-processing of suspension by operators
- Temporary and permanent suspension capabilities
- Automatic suspension expiry tracking

## Contract Architecture

### Data Structures

**oracle-operators**
Stores comprehensive operator information including stake totals, commission rates, status flags, reputation scores, and activity tracking.

**stake-participants**
Tracks individual participant stakes, delegation targets, pending unstakes, and reward balances.

**active-delegations**
Records individual delegation relationships with amount, timing, and reward history.

**operator-delegator-registry**
Maintains lists of delegators for each operator (maximum 100 per operator).

**epoch-reward-records**
Stores epoch-level reward distribution data including total rewards, distribution status, and per-stake calculations.

**operator-slashing-history**
Historical record of all slashing events with justifications and evidence.

**operator-epoch-performance**
Performance metrics per operator per epoch including uptime, accuracy, and response times.

## Constants and Parameters

### Stake Requirements
- Minimum operator stake: 100,000,000 microSTX (100 STX)
- Minimum delegation amount: 1,000,000 microSTX (1 STX)

### Time Parameters
- Unstaking period: 2016 blocks (approximately 14 days)
- Reward cycle interval: 144 blocks (approximately 1 day)
- Post-slash cooldown: 1008 blocks (approximately 7 days)
- Epoch length: 1008 blocks (approximately 7 days)

### Economic Parameters
- Maximum commission rate: 5000 basis points (50%)
- Calculation precision factor: 1,000,000
- Maximum delegators per operator: 100

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-UNAUTHORIZED-ACCESS | Caller lacks required permissions |
| u101 | ERR-INSUFFICIENT-FUNDS | Insufficient balance for operation |
| u102 | ERR-INVALID-STAKE-AMOUNT | Stake amount is invalid or zero |
| u103 | ERR-OPERATOR-NOT-REGISTERED | Operator does not exist |
| u104 | ERR-OPERATOR-ALREADY-REGISTERED | Operator already registered |
| u105 | ERR-NO-ACTIVE-STAKE | No active stake found |
| u106 | ERR-UNSTAKE-PERIOD-NOT-ELAPSED | Unstaking cooldown not complete |
| u107 | ERR-DELEGATION-ALREADY-EXISTS | Delegation relationship exists |
| u108 | ERR-DELEGATION-NOT-FOUND | Delegation does not exist |
| u109 | ERR-CANNOT-DELEGATE-TO-SELF | Self-delegation not allowed |
| u110 | ERR-OPERATOR-CURRENTLY-SUSPENDED | Operator is suspended |
| u111 | ERR-MINIMUM-STAKE-REQUIRED | Below minimum stake threshold |
| u112 | ERR-SLASHING-COOLDOWN-ACTIVE | Cooldown period still active |
| u113 | ERR-REWARD-COMPUTATION-FAILED | Reward calculation error |
| u114 | ERR-COMMISSION-RATE-EXCEEDS-LIMIT | Commission rate too high |
| u115 | ERR-COOLDOWN-NOT-COMPLETE | Cooldown period incomplete |
| u116 | ERR-INVALID-INPUT-DATA | Invalid input parameters |

## Public Functions

### Operator Functions

**register-as-oracle-operator**
```clarity
(register-as-oracle-operator (initial-stake-amount uint) (operator-commission uint) (metadata-hash (optional (buff 32))))
```
Registers a new oracle operator with initial stake and commission rate. Optionally includes metadata hash for off-chain information storage.

**increase-operator-stake**
```clarity
(increase-operator-stake (additional-stake uint))
```
Allows operators to increase their self-staked amount.

**modify-operator-commission**
```clarity
(modify-operator-commission (updated-commission-rate uint))
```
Updates the operator's commission rate (cannot exceed 50%).

### Delegation Functions

**delegate-to-operator**
```clarity
(delegate-to-operator (target-operator principal) (delegation-amount uint))
```
Delegates tokens to a specific operator. Creates new delegation or increases existing one.

### Unstaking Functions

**begin-unstake-withdrawal**
```clarity
(begin-unstake-withdrawal (withdrawal-amount uint) (from-operator-delegation (optional principal)))
```
Initiates unstaking process with mandatory waiting period. Can unstake from operator self-stake or from delegations.

**finalize-unstake-withdrawal**
```clarity
(finalize-unstake-withdrawal)
```
Completes unstaking after waiting period and transfers tokens back to user.

### Reward Functions

**withdraw-earned-rewards**
```clarity
(withdraw-earned-rewards (from-operator-address (optional principal)))
```
Withdraws accumulated rewards either as operator or as delegator.

### Administrative Functions

**execute-operator-slashing**
```clarity
(execute-operator-slashing (operator-address principal) (penalty-amount uint) (violation-reason (string-ascii 100)) (proof-hash (buff 32)))
```
Admin-only function to slash operator stake for protocol violations. Requires evidence hash and reason.

**allocate-epoch-rewards**
```clarity
(allocate-epoch-rewards (reward-allocation uint))
```
Admin-only function to allocate rewards for epoch distribution.

**request-operator-suspension**
```clarity
(request-operator-suspension (operator-address principal) (suspend-operator bool) (suspension-duration-blocks uint))
```
Admin-only function to request operator suspension.

**process-suspension-request**
```clarity
(process-suspension-request)
```
Operator processes their own suspension request created by admin.

## Read-Only Functions

**fetch-operator-details**
Returns complete operator information including stakes, commission, status, and reputation.

**fetch-operator-metadata**
Returns operator metadata hash and storage block height.

**fetch-participant-info**
Returns participant stake information and delegation details.

**fetch-delegation-details**
Returns specific delegation relationship information.

**fetch-operator-delegator-list**
Returns list of all delegators for an operator.

**calculate-pending-rewards**
Calculates unclaimed rewards for a participant.

**fetch-performance-metrics**
Returns operator performance data for specific epoch.

**fetch-protocol-statistics**
Returns aggregate protocol statistics including total stake, operator count, and current epoch.

**fetch-complete-contract-status**
Returns comprehensive contract state including all balances and counts.