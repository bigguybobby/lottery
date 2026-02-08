// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/Lottery.sol";

contract LotteryTest is Test {
    Lottery lot;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address carol = makeAddr("carol");
    uint256 PRICE = 0.1 ether;
    uint256 DURATION = 1 days;

    function setUp() public {
        lot = new Lottery(PRICE, DURATION, 500); // 5% fee
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        vm.deal(carol, 100 ether);
    }

    function _start() internal { lot.startRound(); }

    // ─── Constructor ─────────────────────────────────────────────────
    function test_constructor() public view {
        assertEq(lot.ticketPrice(), PRICE);
        assertEq(lot.roundDuration(), DURATION);
        assertEq(lot.feePercent(), 500);
        assertEq(lot.owner(), address(this));
    }

    function test_constructor_zeroPrice() public {
        vm.expectRevert(bytes("zero price"));
        new Lottery(0, DURATION, 500);
    }

    function test_constructor_tooShort() public {
        vm.expectRevert(bytes("too short"));
        new Lottery(PRICE, 30 minutes, 500);
    }

    function test_constructor_feeTooHigh() public {
        vm.expectRevert(bytes("fee too high"));
        new Lottery(PRICE, DURATION, 1001);
    }

    // ─── Start Round ─────────────────────────────────────────────────
    function test_startRound() public {
        _start();
        (uint256 st, uint256 et,,,) = lot.rounds(0);
        assertEq(st, block.timestamp);
        assertEq(et, block.timestamp + DURATION);
    }

    function test_startRound_exists() public {
        _start();
        vm.expectRevert(bytes("round exists"));
        lot.startRound();
    }

    function test_startRound_notOwner() public {
        vm.prank(alice);
        vm.expectRevert(bytes("not owner"));
        lot.startRound();
    }

    // ─── Buy Tickets ─────────────────────────────────────────────────
    function test_buyTickets() public {
        _start();
        vm.prank(alice);
        lot.buyTickets{value: 0.3 ether}(3);
        assertEq(lot.tickets(0, alice), 3);
        assertEq(lot.getPlayerCount(0), 3);
    }

    function test_buyTickets_zeroCount() public {
        _start();
        vm.prank(alice);
        vm.expectRevert(bytes("zero tickets"));
        lot.buyTickets(0);
    }

    function test_buyTickets_noRound() public {
        vm.prank(alice);
        vm.expectRevert(bytes("no round"));
        lot.buyTickets{value: PRICE}(1);
    }

    function test_buyTickets_ended() public {
        _start();
        vm.warp(block.timestamp + DURATION);
        vm.prank(alice);
        vm.expectRevert(bytes("round ended"));
        lot.buyTickets{value: PRICE}(1);
    }

    function test_buyTickets_wrongETH() public {
        _start();
        vm.prank(alice);
        vm.expectRevert(bytes("wrong ETH"));
        lot.buyTickets{value: 0.05 ether}(1);
    }

    // ─── Draw ────────────────────────────────────────────────────────
    function test_draw() public {
        _start();
        vm.prank(alice);
        lot.buyTickets{value: PRICE}(1);
        vm.prank(bob);
        lot.buyTickets{value: PRICE * 2}(2);

        vm.warp(block.timestamp + DURATION);
        uint256 ownerBefore = address(this).balance;
        lot.draw();

        // Winner got prize, owner got fee
        (,,address winner, uint256 prize, bool drawn) = lot.rounds(0);
        assertTrue(drawn);
        assertTrue(winner == alice || winner == bob);
        assertTrue(prize > 0);
        assertEq(lot.currentRound(), 1);
        // Fee = 5% of 0.3 ETH = 0.015 ETH
        assertEq(address(this).balance, ownerBefore + 0.015 ether);
    }

    function test_draw_noRound() public {
        vm.expectRevert(bytes("no round"));
        lot.draw();
    }

    function test_draw_notEnded() public {
        _start();
        vm.prank(alice);
        lot.buyTickets{value: PRICE}(1);
        vm.expectRevert(bytes("not ended"));
        lot.draw();
    }

    function test_draw_noPlayers() public {
        _start();
        vm.warp(block.timestamp + DURATION);
        vm.expectRevert(bytes("no players"));
        lot.draw();
    }

    function test_draw_alreadyDrawn() public {
        _start();
        vm.prank(alice);
        lot.buyTickets{value: PRICE}(1);
        vm.warp(block.timestamp + DURATION);
        lot.draw();
        // currentRound incremented, can start new round
        assertEq(lot.currentRound(), 1);
        // Old round is drawn
        (,,,, bool drawn) = lot.rounds(0);
        assertTrue(drawn);
    }

    function test_draw_notOwner() public {
        _start();
        vm.prank(alice);
        lot.buyTickets{value: PRICE}(1);
        vm.warp(block.timestamp + DURATION);
        vm.prank(alice);
        vm.expectRevert(bytes("not owner"));
        lot.draw();
    }

    function test_draw_zeroFee() public {
        Lottery noFee = new Lottery(PRICE, DURATION, 0);
        noFee.startRound();
        vm.prank(alice);
        noFee.buyTickets{value: PRICE}(1);
        vm.warp(block.timestamp + DURATION);
        noFee.draw();
        (,,,uint256 prize,) = noFee.rounds(0);
        assertEq(prize, PRICE); // full prize, no fee
    }

    function test_multipleRounds() public {
        _start();
        vm.prank(alice);
        lot.buyTickets{value: PRICE}(1);
        vm.warp(block.timestamp + DURATION);
        lot.draw();

        // Start new round
        lot.startRound();
        vm.prank(bob);
        lot.buyTickets{value: PRICE}(1);
        vm.warp(block.timestamp + DURATION);
        lot.draw();

        assertEq(lot.currentRound(), 2);
    }

    // ─── Views ───────────────────────────────────────────────────────
    function test_getPlayers() public {
        _start();
        vm.prank(alice);
        lot.buyTickets{value: PRICE * 2}(2);
        address[] memory players = lot.getPlayers(0);
        assertEq(players.length, 2);
    }

    function test_getPrizePool() public {
        _start();
        vm.prank(alice);
        lot.buyTickets{value: PRICE * 3}(3);
        assertEq(lot.getPrizePool(0), PRICE * 3);
    }

    function test_getState_closed() public view {
        assertTrue(uint256(lot.getState()) == uint256(Lottery.State.Closed));
    }

    function test_getState_open() public {
        _start();
        assertTrue(uint256(lot.getState()) == uint256(Lottery.State.Open));
    }

    function test_getState_drawing() public {
        _start();
        vm.warp(block.timestamp + DURATION);
        assertTrue(uint256(lot.getState()) == uint256(Lottery.State.Drawing));
    }

    function test_timeLeft() public {
        _start();
        assertEq(lot.timeLeft(), DURATION);
        vm.warp(block.timestamp + DURATION);
        assertEq(lot.timeLeft(), 0);
    }

    function test_timeLeft_noRound() public view {
        assertEq(lot.timeLeft(), 0);
    }

    receive() external payable {}
}
