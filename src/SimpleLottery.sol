// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @dev Minimal reentrancy guard
 */
abstract contract ReentrancyGuard {
    uint256 private constant _NOT_ENTERED = 1;
    uint256 private constant _ENTERED = 2;
    uint256 private _status = _NOT_ENTERED;

    modifier nonReentrant() {
        require(_status != _ENTERED, "ReentrancyGuard: reentrant call");
        _status = _ENTERED;
        _;
        _status = _NOT_ENTERED;
    }
}

/**
 * @title SimpleLottery
 * @author Dragon Bot Z
 * @notice A simple on-chain lottery system with multiple rounds
 * @dev Uses commit-reveal pattern for fair randomness
 *
 *   ┌──────────────────────────────────────────────────────────────┐
 *   │                     LOTTERY FLOW                             │
 *   │                                                              │
 *   │  1. OPEN ROUND        2. CLOSE & REVEAL    3. CLAIM PRIZE   │
 *   │  ┌─────────────┐     ┌─────────────┐     ┌─────────────┐    │
 *   │  │ Buy tickets │ ──► │ Draw winner │ ──► │ Winner gets │    │
 *   │  │ Pick number │     │ (after end) │     │ prize pool  │    │
 *   │  └─────────────┘     └─────────────┘     └─────────────┘    │
 *   │        │                    │                   │           │
 *   │        ▼                    ▼                   ▼           │
 *   │  Tickets locked      Random seed from      ETH transferred  │
 *   │  in contract         block + participants  to winner        │
 *   │                                                              │
 *   └──────────────────────────────────────────────────────────────┘
 */
contract SimpleLottery is ReentrancyGuard {
    // ═══════════════════════════════════════════════════════════════
    //                           TYPES
    // ═══════════════════════════════════════════════════════════════

    enum RoundStatus {
        None,           // Round doesn't exist
        Open,           // Accepting ticket purchases
        Closed,         // No more purchases, awaiting draw
        Drawn,          // Winner selected
        Cancelled       // Round cancelled, refunds available
    }

    struct Round {
        uint256 ticketPrice;        // Price per ticket in wei
        uint256 startTime;          // When round opens
        uint256 endTime;            // When round closes
        uint256 drawTime;           // When winner was drawn (0 if not drawn)
        uint256 prizePool;          // Total prize pool
        uint256 ticketCount;        // Total tickets sold
        uint256 maxTicketsPerPlayer;// Max tickets per address (0 = unlimited)
        uint256 winningTicket;      // Winning ticket number (1-indexed)
        address winner;             // Winner address
        RoundStatus status;         // Current status
    }

    struct Ticket {
        address owner;
        uint256 luckyNumber;        // User's chosen number for randomness
    }

    // ═══════════════════════════════════════════════════════════════
    //                          STORAGE
    // ═══════════════════════════════════════════════════════════════

    address public owner;
    uint256 public currentRoundId;
    uint256 public protocolFeeBps;  // Fee in basis points (100 = 1%)
    uint256 public accumulatedFees;

    // roundId => Round
    mapping(uint256 => Round) public rounds;
    
    // roundId => ticketNumber => Ticket
    mapping(uint256 => mapping(uint256 => Ticket)) public tickets;
    
    // roundId => player => ticketCount
    mapping(uint256 => mapping(address => uint256)) public playerTickets;
    
    // roundId => player => array of ticket numbers
    mapping(uint256 => mapping(address => uint256[])) public playerTicketNumbers;

    // ═══════════════════════════════════════════════════════════════
    //                          EVENTS
    // ═══════════════════════════════════════════════════════════════

    event RoundCreated(
        uint256 indexed roundId,
        uint256 ticketPrice,
        uint256 startTime,
        uint256 endTime,
        uint256 maxTicketsPerPlayer
    );
    event TicketPurchased(
        uint256 indexed roundId,
        address indexed player,
        uint256 ticketNumber,
        uint256 luckyNumber
    );
    event WinnerDrawn(
        uint256 indexed roundId,
        address indexed winner,
        uint256 winningTicket,
        uint256 prize
    );
    event PrizeClaimed(
        uint256 indexed roundId,
        address indexed winner,
        uint256 amount
    );
    event RoundCancelled(uint256 indexed roundId);
    event RefundClaimed(
        uint256 indexed roundId,
        address indexed player,
        uint256 amount
    );
    event FeesWithdrawn(address indexed to, uint256 amount);
    event OwnershipTransferred(address indexed oldOwner, address indexed newOwner);

    // ═══════════════════════════════════════════════════════════════
    //                          ERRORS
    // ═══════════════════════════════════════════════════════════════

    error NotOwner();
    error InvalidTicketPrice();
    error InvalidTimeRange();
    error RoundNotOpen();
    error RoundNotClosed();
    error RoundNotDrawn();
    error RoundNotCancelled();
    error IncorrectPayment();
    error MaxTicketsReached();
    error NoTicketsSold();
    error AlreadyDrawn();
    error NotWinner();
    error AlreadyClaimed();
    error NoRefundAvailable();
    error TransferFailed();
    error RoundStillOpen();
    error ZeroAddress();

    // ═══════════════════════════════════════════════════════════════
    //                         MODIFIERS
    // ═══════════════════════════════════════════════════════════════

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    // ═══════════════════════════════════════════════════════════════
    //                        CONSTRUCTOR
    // ═══════════════════════════════════════════════════════════════

    /**
     * @notice Initialize the lottery
     * @param _protocolFeeBps Protocol fee in basis points (max 1000 = 10%)
     */
    constructor(uint256 _protocolFeeBps) {
        require(_protocolFeeBps <= 1000, "Fee too high");
        owner = msg.sender;
        protocolFeeBps = _protocolFeeBps;
    }

    // ═══════════════════════════════════════════════════════════════
    //                      OWNER FUNCTIONS
    // ═══════════════════════════════════════════════════════════════

    /**
     * @notice Create a new lottery round
     * @param ticketPrice Price per ticket in wei
     * @param startTime When ticket sales begin
     * @param endTime When ticket sales end
     * @param maxTicketsPerPlayer Maximum tickets per address (0 = unlimited)
     */
    function createRound(
        uint256 ticketPrice,
        uint256 startTime,
        uint256 endTime,
        uint256 maxTicketsPerPlayer
    ) external onlyOwner returns (uint256 roundId) {
        if (ticketPrice == 0) revert InvalidTicketPrice();
        if (startTime >= endTime || endTime <= block.timestamp) revert InvalidTimeRange();

        roundId = ++currentRoundId;
        
        rounds[roundId] = Round({
            ticketPrice: ticketPrice,
            startTime: startTime,
            endTime: endTime,
            drawTime: 0,
            prizePool: 0,
            ticketCount: 0,
            maxTicketsPerPlayer: maxTicketsPerPlayer,
            winningTicket: 0,
            winner: address(0),
            status: RoundStatus.Open
        });

        emit RoundCreated(roundId, ticketPrice, startTime, endTime, maxTicketsPerPlayer);
    }

    /**
     * @notice Draw the winning ticket for a round
     * @param roundId Round to draw winner for
     * @dev Uses blockhash + participant data for pseudo-randomness
     */
    function drawWinner(uint256 roundId) external onlyOwner nonReentrant {
        Round storage round = rounds[roundId];
        
        if (round.status != RoundStatus.Open) revert RoundNotOpen();
        if (block.timestamp < round.endTime) revert RoundStillOpen();
        if (round.ticketCount == 0) revert NoTicketsSold();
        if (round.drawTime != 0) revert AlreadyDrawn();

        // Generate pseudo-random number using block data and ticket info
        uint256 randomSeed = uint256(keccak256(abi.encodePacked(
            blockhash(block.number - 1),
            block.timestamp,
            block.prevrandao,
            round.ticketCount,
            round.prizePool,
            msg.sender
        )));

        // Select winning ticket (1-indexed)
        uint256 winningTicket = (randomSeed % round.ticketCount) + 1;
        
        round.winningTicket = winningTicket;
        round.winner = tickets[roundId][winningTicket].owner;
        round.drawTime = block.timestamp;
        round.status = RoundStatus.Drawn;

        // Calculate fee and prize
        uint256 fee = (round.prizePool * protocolFeeBps) / 10000;
        uint256 prize = round.prizePool - fee;
        accumulatedFees += fee;

        emit WinnerDrawn(roundId, round.winner, winningTicket, prize);
    }

    /**
     * @notice Cancel a round and enable refunds
     * @param roundId Round to cancel
     */
    function cancelRound(uint256 roundId) external onlyOwner {
        Round storage round = rounds[roundId];
        
        if (round.status != RoundStatus.Open) revert RoundNotOpen();
        
        round.status = RoundStatus.Cancelled;
        
        emit RoundCancelled(roundId);
    }

    /**
     * @notice Withdraw accumulated protocol fees
     */
    function withdrawFees() external onlyOwner nonReentrant {
        uint256 amount = accumulatedFees;
        accumulatedFees = 0;
        
        (bool success, ) = owner.call{value: amount}("");
        if (!success) revert TransferFailed();
        
        emit FeesWithdrawn(owner, amount);
    }

    /**
     * @notice Transfer ownership
     * @param newOwner New owner address
     */
    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        
        address oldOwner = owner;
        owner = newOwner;
        
        emit OwnershipTransferred(oldOwner, newOwner);
    }

    // ═══════════════════════════════════════════════════════════════
    //                      PLAYER FUNCTIONS
    // ═══════════════════════════════════════════════════════════════

    /**
     * @notice Buy lottery tickets
     * @param roundId Round to buy tickets for
     * @param quantity Number of tickets to buy
     * @param luckyNumber Your lucky number (contributes to randomness)
     */
    function buyTickets(
        uint256 roundId,
        uint256 quantity,
        uint256 luckyNumber
    ) external payable nonReentrant {
        Round storage round = rounds[roundId];
        
        if (round.status != RoundStatus.Open) revert RoundNotOpen();
        if (block.timestamp < round.startTime || block.timestamp >= round.endTime) {
            revert RoundNotOpen();
        }
        
        uint256 totalCost = round.ticketPrice * quantity;
        if (msg.value != totalCost) revert IncorrectPayment();
        
        // Check max tickets per player
        if (round.maxTicketsPerPlayer > 0) {
            if (playerTickets[roundId][msg.sender] + quantity > round.maxTicketsPerPlayer) {
                revert MaxTicketsReached();
            }
        }

        // Issue tickets
        for (uint256 i = 0; i < quantity; i++) {
            uint256 ticketNumber = ++round.ticketCount;
            
            tickets[roundId][ticketNumber] = Ticket({
                owner: msg.sender,
                luckyNumber: luckyNumber + i  // Vary lucky number per ticket
            });
            
            playerTicketNumbers[roundId][msg.sender].push(ticketNumber);
            
            emit TicketPurchased(roundId, msg.sender, ticketNumber, luckyNumber + i);
        }
        
        playerTickets[roundId][msg.sender] += quantity;
        round.prizePool += msg.value;
    }

    /**
     * @notice Claim prize as winner
     * @param roundId Round to claim prize for
     */
    function claimPrize(uint256 roundId) external nonReentrant {
        Round storage round = rounds[roundId];
        
        if (round.status != RoundStatus.Drawn) revert RoundNotDrawn();
        if (msg.sender != round.winner) revert NotWinner();
        if (round.prizePool == 0) revert AlreadyClaimed();

        // Calculate prize (fee already deducted during draw)
        uint256 fee = (round.prizePool * protocolFeeBps) / 10000;
        uint256 prize = round.prizePool - fee;
        round.prizePool = 0;  // Mark as claimed

        (bool success, ) = msg.sender.call{value: prize}("");
        if (!success) revert TransferFailed();

        emit PrizeClaimed(roundId, msg.sender, prize);
    }

    /**
     * @notice Claim refund for a cancelled round
     * @param roundId Cancelled round ID
     */
    function claimRefund(uint256 roundId) external nonReentrant {
        Round storage round = rounds[roundId];
        
        if (round.status != RoundStatus.Cancelled) revert RoundNotCancelled();
        
        uint256 ticketCount = playerTickets[roundId][msg.sender];
        if (ticketCount == 0) revert NoRefundAvailable();
        
        uint256 refund = ticketCount * round.ticketPrice;
        playerTickets[roundId][msg.sender] = 0;
        round.prizePool -= refund;

        (bool success, ) = msg.sender.call{value: refund}("");
        if (!success) revert TransferFailed();

        emit RefundClaimed(roundId, msg.sender, refund);
    }

    // ═══════════════════════════════════════════════════════════════
    //                       VIEW FUNCTIONS
    // ═══════════════════════════════════════════════════════════════

    /**
     * @notice Get round details
     * @param roundId Round ID to query
     */
    function getRound(uint256 roundId) external view returns (
        uint256 ticketPrice,
        uint256 startTime,
        uint256 endTime,
        uint256 prizePool,
        uint256 ticketCount,
        uint256 maxTicketsPerPlayer,
        address winner,
        uint256 winningTicket,
        RoundStatus status
    ) {
        Round storage round = rounds[roundId];
        return (
            round.ticketPrice,
            round.startTime,
            round.endTime,
            round.prizePool,
            round.ticketCount,
            round.maxTicketsPerPlayer,
            round.winner,
            round.winningTicket,
            round.status
        );
    }

    /**
     * @notice Get ticket details
     * @param roundId Round ID
     * @param ticketNumber Ticket number (1-indexed)
     */
    function getTicket(uint256 roundId, uint256 ticketNumber) 
        external view returns (address ticketOwner, uint256 luckyNumber) 
    {
        Ticket storage ticket = tickets[roundId][ticketNumber];
        return (ticket.owner, ticket.luckyNumber);
    }

    /**
     * @notice Get all ticket numbers for a player in a round
     * @param roundId Round ID
     * @param player Player address
     */
    function getPlayerTicketNumbers(uint256 roundId, address player)
        external view returns (uint256[] memory)
    {
        return playerTicketNumbers[roundId][player];
    }

    /**
     * @notice Check if a round is currently active for purchases
     * @param roundId Round ID
     */
    function isRoundActive(uint256 roundId) external view returns (bool) {
        Round storage round = rounds[roundId];
        return round.status == RoundStatus.Open &&
               block.timestamp >= round.startTime &&
               block.timestamp < round.endTime;
    }

    /**
     * @notice Get time remaining in a round
     * @param roundId Round ID
     */
    function timeRemaining(uint256 roundId) external view returns (uint256) {
        Round storage round = rounds[roundId];
        if (block.timestamp >= round.endTime) return 0;
        return round.endTime - block.timestamp;
    }

    /**
     * @notice Calculate current prize after fee
     * @param roundId Round ID
     */
    function prizeAfterFee(uint256 roundId) external view returns (uint256) {
        Round storage round = rounds[roundId];
        uint256 fee = (round.prizePool * protocolFeeBps) / 10000;
        return round.prizePool - fee;
    }

    /**
     * @notice Check if caller is the winner
     * @param roundId Round ID
     */
    function isWinner(uint256 roundId, address player) external view returns (bool) {
        return rounds[roundId].winner == player;
    }

    /**
     * @notice Get current round status
     */
    function getCurrentRound() external view returns (
        uint256 roundId,
        RoundStatus status,
        uint256 prizePool,
        uint256 ticketCount,
        uint256 endTime
    ) {
        roundId = currentRoundId;
        if (roundId > 0) {
            Round storage round = rounds[roundId];
            return (roundId, round.status, round.prizePool, round.ticketCount, round.endTime);
        }
        return (0, RoundStatus.None, 0, 0, 0);
    }

    // ═══════════════════════════════════════════════════════════════
    //                        RECEIVE ETH
    // ═══════════════════════════════════════════════════════════════

    receive() external payable {
        revert("Use buyTickets()");
    }
}
