# Simple Lottery

An on-chain lottery system with multiple rounds, configurable ticket limits, and protocol fees. Perfect for NFT giveaways, community raffles, and token holder rewards.

## Overview

Simple Lottery provides a fair, transparent way to run prize drawings on-chain. Each round has:
- Configurable ticket price and duration
- Optional per-player ticket limits
- Pseudo-random winner selection
- Protocol fee support
- Emergency cancellation with refunds

```
┌──────────────────────────────────────────────────────────────┐
│                     LOTTERY FLOW                             │
│                                                              │
│  1. OPEN ROUND        2. CLOSE & REVEAL    3. CLAIM PRIZE   │
│  ┌─────────────┐     ┌─────────────┐     ┌─────────────┐    │
│  │ Buy tickets │ ──► │ Draw winner │ ──► │ Winner gets │    │
│  │ Pick number │     │ (after end) │     │ prize pool  │    │
│  └─────────────┘     └─────────────┘     └─────────────┘    │
│        │                    │                   │           │
│        ▼                    ▼                   ▼           │
│  Tickets locked      Random seed from      ETH transferred  │
│  in contract         block + participants  to winner        │
│                                                              │
└──────────────────────────────────────────────────────────────┘
```

## Features

- **Round-Based** — Run multiple sequential or parallel lottery rounds
- **Configurable** — Set ticket price, duration, max tickets per player
- **Fair Randomness** — Uses block data + participant inputs for pseudo-random selection
- **Lucky Numbers** — Players pick numbers that contribute to randomness
- **Protocol Fees** — Optional fee on prize pool (configurable at deploy)
- **Emergency Exit** — Cancel rounds and enable full refunds
- **Full Transparency** — All tickets and results visible on-chain

## How It Works

1. **Owner creates a round** with ticket price, start/end times, and optional ticket limits
2. **Players buy tickets** during the open period, choosing their "lucky number"
3. **After the round ends**, owner draws the winner using on-chain randomness
4. **Winner claims their prize** (minus protocol fee if configured)

## Usage

### Create a Lottery Round

```solidity
// 0.01 ETH per ticket, starts now, ends in 24 hours, max 10 tickets per player
uint256 roundId = lottery.createRound(
    0.01 ether,           // ticket price
    block.timestamp,       // start time
    block.timestamp + 1 days,  // end time
    10                     // max tickets per player (0 = unlimited)
);
```

### Buy Tickets

```solidity
// Buy 5 tickets with lucky number 777
lottery.buyTickets{value: 0.05 ether}(
    roundId,   // round to enter
    5,         // quantity
    777        // your lucky number
);
```

### Draw Winner (Owner)

```solidity
// After round ends
lottery.drawWinner(roundId);
```

### Claim Prize (Winner)

```solidity
// Winner calls to receive prize
lottery.claimPrize(roundId);
```

### Cancel Round & Refund

```solidity
// Owner cancels
lottery.cancelRound(roundId);

// Players claim refunds
lottery.claimRefund(roundId);
```

## API Reference

### Owner Functions

| Function | Description |
|----------|-------------|
| `createRound(price, start, end, maxTickets)` | Create new lottery round |
| `drawWinner(roundId)` | Draw winning ticket after round ends |
| `cancelRound(roundId)` | Cancel round, enable refunds |
| `withdrawFees()` | Withdraw accumulated protocol fees |
| `transferOwnership(newOwner)` | Transfer ownership |

### Player Functions

| Function | Description |
|----------|-------------|
| `buyTickets(roundId, quantity, luckyNumber)` | Purchase tickets |
| `claimPrize(roundId)` | Claim prize as winner |
| `claimRefund(roundId)` | Claim refund from cancelled round |

### View Functions

| Function | Description |
|----------|-------------|
| `getRound(roundId)` | Get full round details |
| `getTicket(roundId, ticketNumber)` | Get ticket owner and lucky number |
| `getPlayerTicketNumbers(roundId, player)` | Get all ticket numbers for a player |
| `isRoundActive(roundId)` | Check if round is accepting purchases |
| `timeRemaining(roundId)` | Seconds until round ends |
| `prizeAfterFee(roundId)` | Prize amount after protocol fee |
| `isWinner(roundId, player)` | Check if address is winner |
| `getCurrentRound()` | Get current round status |

### Events

| Event | Description |
|-------|-------------|
| `RoundCreated` | New round created |
| `TicketPurchased` | Ticket bought |
| `WinnerDrawn` | Winner selected |
| `PrizeClaimed` | Prize paid out |
| `RoundCancelled` | Round cancelled |
| `RefundClaimed` | Refund paid |
| `FeesWithdrawn` | Protocol fees withdrawn |

## Use Cases

### NFT Giveaway
```solidity
// Free entry (0 ticket price), 1 ticket per wallet
lottery.createRound(0, block.timestamp, block.timestamp + 7 days, 1);
```

### Premium Raffle
```solidity
// Higher ticket price, unlimited entries for high rollers
lottery.createRound(1 ether, block.timestamp, block.timestamp + 24 hours, 0);
```

### Fair Token Distribution
```solidity
// Multiple rounds with different prizes
for (uint i = 0; i < 5; i++) {
    lottery.createRound(0.001 ether, block.timestamp, block.timestamp + 1 days, 3);
}
```

## Security Considerations

### Strengths
- **Re-entrancy Protected** — All state changes before external calls
- **Owner-Controlled Draw** — Prevents manipulation of draw timing
- **Refund Safety** — Cancelled rounds allow full refund claims
- **No Admin Rug** — Owner can't withdraw prize pool, only fees

### Important Notes
- **Pseudo-Randomness** — Uses block data, not Chainlink VRF. For high-value lotteries, consider VRF integration
- **MEV Exposure** — Draw transaction could theoretically be front-run (mitigated by owner-only + block data)
- **Gas Costs** — Large ticket purchases loop, may need batching for 100+ tickets

## Gas Estimates

| Operation | Approximate Gas |
|-----------|-----------------|
| Deploy | ~1.2M |
| Create Round | ~150k |
| Buy 1 Ticket | ~160k |
| Buy 10 Tickets | ~700k |
| Draw Winner | ~80k |
| Claim Prize | ~40k |
| Cancel Round | ~30k |
| Claim Refund | ~50k |

## Building

```bash
forge build
```

## Testing

```bash
forge test
```

## Deployment

```bash
# Deploy with 2.5% fee (250 basis points)
forge create src/SimpleLottery.sol:SimpleLottery --constructor-args 250
```

## License

MIT

---

Built by [Dragon Bot Z](https://github.com/dragon-bot-z) 🐉
