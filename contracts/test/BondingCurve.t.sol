// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/BondingCurve.sol";

contract BondingCurveTest is Test {
    BondingCurve bc;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    // basePrice=0.001 ETH (1e15 wei), slope=1e12 (price goes up 1e12 per token of supply)
    uint256 BASE = 1e15;
    uint256 SLOPE = 1e12;

    function setUp() public {
        bc = new BondingCurve("BondToken", "BND", BASE, SLOPE);
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
    }

    // ─── Constructor ─────────────────────────────────────────────────
    function test_constructor() public view {
        assertEq(bc.name(), "BondToken");
        assertEq(bc.symbol(), "BND");
        assertEq(bc.basePrice(), BASE);
        assertEq(bc.slope(), SLOPE);
        assertTrue(bc.tradingOpen());
    }

    function test_constructor_emptyName() public {
        vm.expectRevert(bytes("empty name"));
        new BondingCurve("", "X", BASE, SLOPE);
    }

    function test_constructor_zeroBase() public {
        vm.expectRevert(bytes("zero base price"));
        new BondingCurve("X", "X", 0, SLOPE);
    }

    function test_constructor_zeroSlope() public {
        vm.expectRevert(bytes("zero slope"));
        new BondingCurve("X", "X", BASE, 0);
    }

    // ─── Buy ─────────────────────────────────────────────────────────
    function test_buy() public {
        vm.prank(alice);
        bc.buy{value: 1 ether}(0);
        assertTrue(bc.balanceOf(alice) > 0);
        assertTrue(bc.totalSupply() > 0);
        assertTrue(bc.reserveBalance() > 0);
    }

    function test_buy_zeroValue() public {
        vm.prank(alice);
        vm.expectRevert(bytes("zero value"));
        bc.buy(0);
    }

    function test_buy_tradingClosed() public {
        bc.setTrading(false);
        vm.prank(alice);
        vm.expectRevert(bytes("trading closed"));
        bc.buy{value: 1 ether}(0);
    }

    function test_buy_slippage() public {
        vm.prank(alice);
        vm.expectRevert(bytes("slippage"));
        bc.buy{value: 1 ether}(type(uint256).max);
    }

    function test_buy_priceIncreases() public {
        uint256 p1 = bc.currentPrice();
        vm.prank(alice);
        bc.buy{value: 1 ether}(0);
        uint256 p2 = bc.currentPrice();
        assertTrue(p2 > p1);
    }

    // ─── Sell ────────────────────────────────────────────────────────
    function test_sell() public {
        vm.startPrank(alice);
        bc.buy{value: 1 ether}(0);
        uint256 tokens = bc.balanceOf(alice);
        uint256 balBefore = alice.balance;
        bc.sell(tokens / 2, 0);
        vm.stopPrank();
        assertTrue(alice.balance > balBefore);
    }

    function test_sell_zeroAmount() public {
        vm.prank(alice);
        vm.expectRevert(bytes("zero amount"));
        bc.sell(0, 0);
    }

    function test_sell_insufficientBalance() public {
        vm.prank(alice);
        vm.expectRevert(bytes("insufficient balance"));
        bc.sell(1e18, 0);
    }

    function test_sell_tradingClosed() public {
        vm.prank(alice);
        bc.buy{value: 1 ether}(0);
        bc.setTrading(false);
        vm.prank(alice);
        vm.expectRevert(bytes("trading closed"));
        bc.sell(1, 0);
    }

    function test_sell_slippage() public {
        vm.startPrank(alice);
        bc.buy{value: 1 ether}(0);
        uint256 tokens = bc.balanceOf(alice);
        vm.expectRevert(bytes("slippage"));
        bc.sell(tokens, type(uint256).max);
        vm.stopPrank();
    }

    function test_buySell_roundtrip() public {
        vm.startPrank(alice);
        uint256 ethBefore = alice.balance;
        bc.buy{value: 1 ether}(0);
        uint256 tokens = bc.balanceOf(alice);
        bc.sell(tokens, 0);
        vm.stopPrank();
        // Should get back roughly what was paid (minus rounding)
        assertTrue(alice.balance <= ethBefore);
        assertTrue(alice.balance >= ethBefore - 0.01 ether); // small rounding loss
    }

    // ─── Views ───────────────────────────────────────────────────────
    function test_currentPrice_initial() public view {
        // At supply 0: basePrice + slope*0 = basePrice
        assertEq(bc.currentPrice(), BASE);
    }

    function test_getBuyCost() public view {
        uint256 cost = bc.getBuyCost(1e18);
        assertTrue(cost > 0);
    }

    function test_getSellRefund() public {
        vm.prank(alice);
        bc.buy{value: 1 ether}(0);
        uint256 tokens = bc.balanceOf(alice);
        uint256 refund = bc.getSellRefund(tokens);
        assertTrue(refund > 0);
    }

    function test_getSellRefund_exceedsSupply() public {
        vm.expectRevert(bytes("exceeds supply"));
        bc.getSellRefund(1);
    }

    // ─── ERC20 ───────────────────────────────────────────────────────
    function test_transfer() public {
        vm.prank(alice);
        bc.buy{value: 1 ether}(0);
        uint256 tokens = bc.balanceOf(alice);
        vm.prank(alice);
        bc.transfer(bob, tokens / 2);
        assertEq(bc.balanceOf(bob), tokens / 2);
    }

    function test_transfer_insufficient() public {
        vm.prank(alice);
        vm.expectRevert(bytes("insufficient"));
        bc.transfer(bob, 1);
    }

    function test_transfer_zeroAddr() public {
        vm.prank(alice);
        bc.buy{value: 1 ether}(0);
        vm.prank(alice);
        vm.expectRevert(bytes("zero address"));
        bc.transfer(address(0), 1);
    }

    function test_approve_transferFrom() public {
        vm.prank(alice);
        bc.buy{value: 1 ether}(0);
        uint256 tokens = bc.balanceOf(alice);
        vm.prank(alice);
        bc.approve(bob, tokens);
        vm.prank(bob);
        bc.transferFrom(alice, bob, tokens);
        assertEq(bc.balanceOf(bob), tokens);
    }

    function test_transferFrom_noAllowance() public {
        vm.prank(alice);
        bc.buy{value: 1 ether}(0);
        vm.prank(bob);
        vm.expectRevert(bytes("allowance"));
        bc.transferFrom(alice, bob, 1);
    }

    // ─── Admin ───────────────────────────────────────────────────────
    function test_setTrading() public {
        bc.setTrading(false);
        assertFalse(bc.tradingOpen());
        bc.setTrading(true);
        assertTrue(bc.tradingOpen());
    }

    function test_setTrading_notOwner() public {
        vm.prank(alice);
        vm.expectRevert(bytes("not owner"));
        bc.setTrading(false);
    }
}
