// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console2} from "forge-std/Test.sol";
import {SimpleLottery} from "../src/SimpleLottery.sol";

contract SimpleLotteryTest is Test {
    SimpleLottery public lottery;
    
    address public owner = address(this);
    address public alice = address(0x1);
    address public bob = address(0x2);
    address public charlie = address(0x3);
    
    uint256 public constant TICKET_PRICE = 0.01 ether;
    uint256 public constant PROTOCOL_FEE = 250; // 2.5%

    function setUp() public {
        lottery = new SimpleLottery(PROTOCOL_FEE);
        
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
        vm.deal(charlie, 10 ether);
    }

    // ═══════════════════════════════════════════════════════════════
    //                      ROUND CREATION
    // ═══════════════════════════════════════════════════════════════

    function test_CreateRound() public {
        uint256 startTime = block.timestamp;
        uint256 endTime = block.timestamp + 1 days;
        
        uint256 roundId = lottery.createRound(TICKET_PRICE, startTime, endTime, 10);
        
        assertEq(roundId, 1);
        
        (
            uint256 ticketPrice,
            uint256 start,
            uint256 end,
            uint256 prizePool,
            uint256 ticketCount,
            uint256 maxTickets,
            address winner,
            uint256 winningTicket,
            SimpleLottery.RoundStatus status
        ) = lottery.getRound(1);
        
        assertEq(ticketPrice, TICKET_PRICE);
        assertEq(start, startTime);
        assertEq(end, endTime);
        assertEq(prizePool, 0);
        assertEq(ticketCount, 0);
        assertEq(maxTickets, 10);
        assertEq(winner, address(0));
        assertEq(winningTicket, 0);
        assertEq(uint256(status), uint256(SimpleLottery.RoundStatus.Open));
    }

    function test_RevertCreateRound_NotOwner() public {
        vm.prank(alice);
        vm.expectRevert(SimpleLottery.NotOwner.selector);
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 days, 0);
    }

    function test_RevertCreateRound_ZeroPrice() public {
        vm.expectRevert(SimpleLottery.InvalidTicketPrice.selector);
        lottery.createRound(0, block.timestamp, block.timestamp + 1 days, 0);
    }

    function test_RevertCreateRound_StartAfterEnd() public {
        // Start >= End
        vm.expectRevert(SimpleLottery.InvalidTimeRange.selector);
        lottery.createRound(TICKET_PRICE, block.timestamp + 1 days, block.timestamp, 0);
    }

    function test_RevertCreateRound_EndInPast() public {
        // Move to a reasonable timestamp first
        vm.warp(1000 days);
        
        // End in past - endTime <= block.timestamp
        vm.expectRevert(SimpleLottery.InvalidTimeRange.selector);
        lottery.createRound(TICKET_PRICE, block.timestamp - 2 days, block.timestamp - 1 days, 0);
    }

    // ═══════════════════════════════════════════════════════════════
    //                      TICKET PURCHASE
    // ═══════════════════════════════════════════════════════════════

    function test_BuyTickets() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 days, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE * 3}(1, 3, 777);
        
        assertEq(lottery.playerTickets(1, alice), 3);
        
        uint256[] memory ticketNumbers = lottery.getPlayerTicketNumbers(1, alice);
        assertEq(ticketNumbers.length, 3);
        assertEq(ticketNumbers[0], 1);
        assertEq(ticketNumbers[1], 2);
        assertEq(ticketNumbers[2], 3);
        
        // Check tickets
        (address ticketOwner, uint256 luckyNumber) = lottery.getTicket(1, 1);
        assertEq(ticketOwner, alice);
        assertEq(luckyNumber, 777);
        
        (ticketOwner, luckyNumber) = lottery.getTicket(1, 3);
        assertEq(ticketOwner, alice);
        assertEq(luckyNumber, 779); // 777 + 2
    }

    function test_BuyTickets_MultiplePlayers() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 days, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE * 2}(1, 2, 111);
        
        vm.prank(bob);
        lottery.buyTickets{value: TICKET_PRICE * 3}(1, 3, 222);
        
        vm.prank(charlie);
        lottery.buyTickets{value: TICKET_PRICE}(1, 1, 333);
        
        (, , , uint256 prizePool, uint256 ticketCount, , , , ) = lottery.getRound(1);
        
        assertEq(ticketCount, 6);
        assertEq(prizePool, TICKET_PRICE * 6);
    }

    function test_RevertBuyTickets_WrongPayment() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 days, 0);
        
        vm.prank(alice);
        vm.expectRevert(SimpleLottery.IncorrectPayment.selector);
        lottery.buyTickets{value: TICKET_PRICE}(1, 2, 777); // Underpay
        
        vm.prank(alice);
        vm.expectRevert(SimpleLottery.IncorrectPayment.selector);
        lottery.buyTickets{value: TICKET_PRICE * 3}(1, 2, 777); // Overpay
    }

    function test_RevertBuyTickets_MaxTicketsReached() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 days, 5);
        
        vm.startPrank(alice);
        lottery.buyTickets{value: TICKET_PRICE * 5}(1, 5, 777);
        
        vm.expectRevert(SimpleLottery.MaxTicketsReached.selector);
        lottery.buyTickets{value: TICKET_PRICE}(1, 1, 888);
        vm.stopPrank();
    }

    function test_RevertBuyTickets_BeforeStart() public {
        lottery.createRound(TICKET_PRICE, block.timestamp + 1 hours, block.timestamp + 1 days, 0);
        
        vm.prank(alice);
        vm.expectRevert(SimpleLottery.RoundNotOpen.selector);
        lottery.buyTickets{value: TICKET_PRICE}(1, 1, 777);
    }

    function test_RevertBuyTickets_AfterEnd() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.warp(block.timestamp + 2 hours);
        
        vm.prank(alice);
        vm.expectRevert(SimpleLottery.RoundNotOpen.selector);
        lottery.buyTickets{value: TICKET_PRICE}(1, 1, 777);
    }

    // ═══════════════════════════════════════════════════════════════
    //                        DRAW WINNER
    // ═══════════════════════════════════════════════════════════════

    function test_DrawWinner() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE * 5}(1, 5, 111);
        
        vm.prank(bob);
        lottery.buyTickets{value: TICKET_PRICE * 5}(1, 5, 222);
        
        // Move past end time
        vm.warp(block.timestamp + 2 hours);
        vm.roll(block.number + 1);
        
        lottery.drawWinner(1);
        
        (, , , , , , address winner, uint256 winningTicket, SimpleLottery.RoundStatus status) = lottery.getRound(1);
        
        assertEq(uint256(status), uint256(SimpleLottery.RoundStatus.Drawn));
        assertTrue(winner == alice || winner == bob);
        assertTrue(winningTicket >= 1 && winningTicket <= 10);
    }

    function test_RevertDrawWinner_NotOwner() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE}(1, 1, 777);
        
        vm.warp(block.timestamp + 2 hours);
        
        vm.prank(alice);
        vm.expectRevert(SimpleLottery.NotOwner.selector);
        lottery.drawWinner(1);
    }

    function test_RevertDrawWinner_RoundStillOpen() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE}(1, 1, 777);
        
        vm.expectRevert(SimpleLottery.RoundStillOpen.selector);
        lottery.drawWinner(1);
    }

    function test_RevertDrawWinner_NoTickets() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.warp(block.timestamp + 2 hours);
        
        vm.expectRevert(SimpleLottery.NoTicketsSold.selector);
        lottery.drawWinner(1);
    }

    // ═══════════════════════════════════════════════════════════════
    //                       CLAIM PRIZE
    // ═══════════════════════════════════════════════════════════════

    function test_ClaimPrize() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        // Alice buys all tickets for guaranteed win
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE * 10}(1, 10, 777);
        
        vm.warp(block.timestamp + 2 hours);
        vm.roll(block.number + 1);
        
        lottery.drawWinner(1);
        
        uint256 prizePool = TICKET_PRICE * 10;
        uint256 fee = (prizePool * PROTOCOL_FEE) / 10000;
        uint256 expectedPrize = prizePool - fee;
        
        uint256 aliceBalanceBefore = alice.balance;
        
        vm.prank(alice);
        lottery.claimPrize(1);
        
        assertEq(alice.balance - aliceBalanceBefore, expectedPrize);
        assertEq(lottery.accumulatedFees(), fee);
    }

    function test_RevertClaimPrize_NotWinner() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE * 10}(1, 10, 777);
        
        vm.warp(block.timestamp + 2 hours);
        vm.roll(block.number + 1);
        
        lottery.drawWinner(1);
        
        vm.prank(bob); // Bob didn't play
        vm.expectRevert(SimpleLottery.NotWinner.selector);
        lottery.claimPrize(1);
    }

    function test_RevertClaimPrize_AlreadyClaimed() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE * 10}(1, 10, 777);
        
        vm.warp(block.timestamp + 2 hours);
        vm.roll(block.number + 1);
        
        lottery.drawWinner(1);
        
        vm.startPrank(alice);
        lottery.claimPrize(1);
        
        vm.expectRevert(SimpleLottery.AlreadyClaimed.selector);
        lottery.claimPrize(1);
        vm.stopPrank();
    }

    // ═══════════════════════════════════════════════════════════════
    //                     CANCEL & REFUND
    // ═══════════════════════════════════════════════════════════════

    function test_CancelRound() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE * 5}(1, 5, 777);
        
        lottery.cancelRound(1);
        
        (, , , , , , , , SimpleLottery.RoundStatus status) = lottery.getRound(1);
        assertEq(uint256(status), uint256(SimpleLottery.RoundStatus.Cancelled));
    }

    function test_ClaimRefund() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE * 5}(1, 5, 777);
        
        vm.prank(bob);
        lottery.buyTickets{value: TICKET_PRICE * 3}(1, 3, 888);
        
        lottery.cancelRound(1);
        
        uint256 aliceBalanceBefore = alice.balance;
        uint256 bobBalanceBefore = bob.balance;
        
        vm.prank(alice);
        lottery.claimRefund(1);
        
        vm.prank(bob);
        lottery.claimRefund(1);
        
        assertEq(alice.balance - aliceBalanceBefore, TICKET_PRICE * 5);
        assertEq(bob.balance - bobBalanceBefore, TICKET_PRICE * 3);
    }

    function test_RevertClaimRefund_NotCancelled() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE}(1, 1, 777);
        
        vm.prank(alice);
        vm.expectRevert(SimpleLottery.RoundNotCancelled.selector);
        lottery.claimRefund(1);
    }

    function test_RevertClaimRefund_NoTickets() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE}(1, 1, 777);
        
        lottery.cancelRound(1);
        
        vm.prank(bob); // Bob didn't buy
        vm.expectRevert(SimpleLottery.NoRefundAvailable.selector);
        lottery.claimRefund(1);
    }

    // ═══════════════════════════════════════════════════════════════
    //                      FEE WITHDRAWAL
    // ═══════════════════════════════════════════════════════════════

    function test_WithdrawFees() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE * 10}(1, 10, 777);
        
        vm.warp(block.timestamp + 2 hours);
        vm.roll(block.number + 1);
        
        lottery.drawWinner(1);
        
        vm.prank(alice);
        lottery.claimPrize(1);
        
        uint256 prizePool = TICKET_PRICE * 10;
        uint256 expectedFee = (prizePool * PROTOCOL_FEE) / 10000;
        
        uint256 ownerBalanceBefore = owner.balance;
        lottery.withdrawFees();
        
        assertEq(owner.balance - ownerBalanceBefore, expectedFee);
        assertEq(lottery.accumulatedFees(), 0);
    }

    // ═══════════════════════════════════════════════════════════════
    //                      VIEW FUNCTIONS
    // ═══════════════════════════════════════════════════════════════

    function test_IsRoundActive() public {
        lottery.createRound(TICKET_PRICE, block.timestamp + 1 hours, block.timestamp + 2 hours, 0);
        
        // Before start
        assertFalse(lottery.isRoundActive(1));
        
        // During round
        vm.warp(block.timestamp + 90 minutes);
        assertTrue(lottery.isRoundActive(1));
        
        // After end
        vm.warp(block.timestamp + 2 hours);
        assertFalse(lottery.isRoundActive(1));
    }

    function test_TimeRemaining() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 2 hours, 0);
        
        assertEq(lottery.timeRemaining(1), 2 hours);
        
        vm.warp(block.timestamp + 1 hours);
        assertEq(lottery.timeRemaining(1), 1 hours);
        
        vm.warp(block.timestamp + 2 hours);
        assertEq(lottery.timeRemaining(1), 0);
    }

    function test_PrizeAfterFee() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: 1 ether}(1, 100, 777);
        
        uint256 expectedPrize = 1 ether - (1 ether * PROTOCOL_FEE / 10000);
        assertEq(lottery.prizeAfterFee(1), expectedPrize);
    }

    function test_GetCurrentRound() public {
        (uint256 roundId, , , , ) = lottery.getCurrentRound();
        assertEq(roundId, 0);
        
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        (roundId, , , , ) = lottery.getCurrentRound();
        assertEq(roundId, 1);
        
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 2 hours, 0);
        
        (roundId, , , , ) = lottery.getCurrentRound();
        assertEq(roundId, 2);
    }

    // ═══════════════════════════════════════════════════════════════
    //                     OWNERSHIP
    // ═══════════════════════════════════════════════════════════════

    function test_TransferOwnership() public {
        lottery.transferOwnership(alice);
        assertEq(lottery.owner(), alice);
        
        // Old owner can't create rounds
        vm.expectRevert(SimpleLottery.NotOwner.selector);
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        // New owner can
        vm.prank(alice);
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
    }

    function test_RevertTransferOwnership_ZeroAddress() public {
        vm.expectRevert(SimpleLottery.ZeroAddress.selector);
        lottery.transferOwnership(address(0));
    }

    // ═══════════════════════════════════════════════════════════════
    //                      EDGE CASES
    // ═══════════════════════════════════════════════════════════════

    function test_SingleTicketWins() public {
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE}(1, 1, 777);
        
        vm.warp(block.timestamp + 2 hours);
        vm.roll(block.number + 1);
        
        lottery.drawWinner(1);
        
        (, , , , , , address winner, uint256 winningTicket, ) = lottery.getRound(1);
        assertEq(winner, alice);
        assertEq(winningTicket, 1);
    }

    function test_RevertReceiveETH() public {
        vm.prank(alice);
        vm.expectRevert("Use buyTickets()");
        (bool success, ) = address(lottery).call{value: 1 ether}("");
        success; // silence unused warning
    }

    function test_MultipleRounds() public {
        // Round 1
        lottery.createRound(TICKET_PRICE, block.timestamp, block.timestamp + 1 hours, 0);
        
        vm.prank(alice);
        lottery.buyTickets{value: TICKET_PRICE}(1, 1, 111);
        
        // Round 2 (parallel)
        lottery.createRound(TICKET_PRICE * 2, block.timestamp, block.timestamp + 2 hours, 0);
        
        vm.prank(bob);
        lottery.buyTickets{value: TICKET_PRICE * 2}(2, 1, 222);
        
        // End round 1
        vm.warp(block.timestamp + 90 minutes);
        vm.roll(block.number + 1);
        lottery.drawWinner(1);
        
        // Round 2 still active
        assertTrue(lottery.isRoundActive(2));
        
        vm.prank(charlie);
        lottery.buyTickets{value: TICKET_PRICE * 2}(2, 1, 333);
    }

    receive() external payable {}
}
