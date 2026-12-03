// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {InvoiceCheckout} from "../src/InvoiceCheckout.sol";
import {MockUSD8} from "../src/mocks/MockUSD8.sol";
import {Signing} from "./Signing.sol";

contract InvoiceCheckoutTest is Test {
    MockUSD8 token;
    InvoiceCheckout checkout;
    address merchant = makeAddr("merchant");
    address merchant2 = makeAddr("merchant2");
    address buyer;
    uint256 buyerKey;
    address relayer = makeAddr("relayer");

    bytes32 constant INVOICE = keccak256("invoice-1");
    uint256 constant PRICE = 5e6; // 5 tUSD8

    function setUp() public {
        (buyer, buyerKey) = makeAddrAndKey("buyer");
        token = new MockUSD8();
        checkout = new InvoiceCheckout(IERC20(address(token)));
        token.mint(buyer, 100e6);
    }

    function _createInvoice() internal {
        vm.prank(merchant);
        checkout.createInvoice(INVOICE, PRICE, uint64(block.timestamp + 1 hours));
    }

    function _sign(bytes32 invoiceId, uint256 value, uint256 validBefore)
        internal
        view
        returns (uint8 v, bytes32 r, bytes32 s)
    {
        Signing.Auth memory a = Signing.Auth({
            from: buyer,
            to: address(checkout),
            value: value,
            validAfter: 0,
            validBefore: validBefore,
            nonce: checkout.authorizationNonce(invoiceId)
        });
        return Signing.signReceive(vm, buyerKey, token.DOMAIN_SEPARATOR(), a);
    }

    // ---------- createInvoice ----------

    function test_createInvoice_storesFieldsAndEmits() public {
        uint64 expiry = uint64(block.timestamp + 1 hours);
        vm.expectEmit(true, true, false, true, address(checkout));
        emit InvoiceCheckout.InvoiceCreated(INVOICE, merchant, PRICE, expiry);
        vm.prank(merchant);
        checkout.createInvoice(INVOICE, PRICE, expiry);

        InvoiceCheckout.Invoice memory inv = checkout.invoiceOf(INVOICE);
        assertTrue(inv.exists);
        assertEq(inv.merchant, merchant);
        assertEq(inv.amount, PRICE);
        assertEq(inv.expiresAt, expiry);
        assertFalse(checkout.isPaid(INVOICE));
    }

    function test_createInvoice_revertsOnZeroAmount() public {
        vm.prank(merchant);
        vm.expectRevert(InvoiceCheckout.ZeroAmount.selector);
        checkout.createInvoice(INVOICE, 0, uint64(block.timestamp + 1 hours));
    }

    function test_createInvoice_revertsOnPastExpiry() public {
        vm.prank(merchant);
        vm.expectRevert(InvoiceCheckout.InvalidExpiry.selector);
        checkout.createInvoice(INVOICE, PRICE, uint64(block.timestamp));
    }

    function test_createInvoice_revertsOnDuplicateId() public {
        _createInvoice();
        vm.prank(merchant2);
        vm.expectRevert(abi.encodeWithSelector(InvoiceCheckout.InvoiceExists.selector, INVOICE));
        checkout.createInvoice(INVOICE, PRICE, uint64(block.timestamp + 2 hours));
    }

    function test_createInvoice_twoMerchantsDifferentIds() public {
        vm.prank(merchant);
        checkout.createInvoice(INVOICE, PRICE, uint64(block.timestamp + 1 hours));
        bytes32 other = keccak256("invoice-2");
        vm.prank(merchant2);
        checkout.createInvoice(other, 2e6, uint64(block.timestamp + 1 hours));
        assertEq(checkout.invoiceOf(other).merchant, merchant2);
    }

    // ---------- pay (approve + call) ----------

    function test_pay_movesExactAmountAndRecords() public {
        _createInvoice();
        vm.startPrank(buyer);
        token.approve(address(checkout), PRICE);
        vm.expectEmit(true, true, false, true, address(checkout));
        emit InvoiceCheckout.InvoicePaid(INVOICE, buyer, PRICE);
        checkout.pay(INVOICE);
        vm.stopPrank();

        assertEq(token.balanceOf(merchant), PRICE);
        assertEq(token.balanceOf(address(checkout)), 0);
        assertTrue(checkout.isPaid(INVOICE));
        InvoiceCheckout.Payment memory p = checkout.paymentOf(INVOICE);
        assertEq(p.payer, buyer);
        assertEq(p.amount, PRICE);
        assertEq(p.paidAt, block.timestamp);
    }

    function test_pay_revertsOnUnknownInvoice() public {
        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(InvoiceCheckout.InvoiceNotFound.selector, INVOICE));
        checkout.pay(INVOICE);
    }

    function test_pay_revertsOnSecondPayment() public {
        _createInvoice();
        vm.startPrank(buyer);
        token.approve(address(checkout), 2 * PRICE);
        checkout.pay(INVOICE);
        vm.expectRevert(abi.encodeWithSelector(InvoiceCheckout.AlreadyPaid.selector, INVOICE));
        checkout.pay(INVOICE);
        vm.stopPrank();
    }

    function test_pay_revertsWhenExpired() public {
        _createInvoice();
        vm.warp(block.timestamp + 1 hours); // exactly at expiry
        vm.startPrank(buyer);
        token.approve(address(checkout), PRICE);
        vm.expectRevert(abi.encodeWithSelector(InvoiceCheckout.InvoiceExpired.selector, INVOICE));
        checkout.pay(INVOICE);
        vm.stopPrank();
        assertFalse(checkout.isPaid(INVOICE));
    }

    function test_pay_succeedsJustBeforeExpiry() public {
        _createInvoice();
        vm.warp(block.timestamp + 1 hours - 1);
        vm.startPrank(buyer);
        token.approve(address(checkout), PRICE);
        checkout.pay(INVOICE);
        vm.stopPrank();
        assertEq(token.balanceOf(merchant), PRICE);
    }

    function test_pay_revertsWithoutApproval() public {
        _createInvoice();
        vm.prank(buyer);
        vm.expectRevert();
        checkout.pay(INVOICE);
        assertFalse(checkout.isPaid(INVOICE));
    }

    function test_pay_cannotUnderpay() public {
        // The kit's Checkout flaw: pay(orderId, 1) marks an order paid for 0.000001.
        // Here there is no amount parameter at all, and a partial allowance cannot
        // settle the invoice: the transfer reverts and nothing is recorded.
        _createInvoice();
        vm.startPrank(buyer);
        token.approve(address(checkout), PRICE - 1);
        vm.expectRevert();
        checkout.pay(INVOICE);
        vm.stopPrank();
        assertFalse(checkout.isPaid(INVOICE));
        assertEq(token.balanceOf(merchant), 0);
    }

    // ---------- payWithAuthorization (EIP-3009, gasless for the buyer) ----------

    function test_payWithAuthorization_relayerSubmits() public {
        _createInvoice();
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _sign(INVOICE, PRICE, deadline);

        vm.prank(relayer); // the buyer never sends a transaction
        checkout.payWithAuthorization(INVOICE, buyer, 0, deadline, v, r, s);

        assertEq(token.balanceOf(merchant), PRICE);
        assertEq(token.balanceOf(buyer), 95e6);
        assertEq(checkout.paymentOf(INVOICE).payer, buyer);
    }

    function test_payWithAuthorization_signatureIsBoundToInvoice() public {
        _createInvoice();
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _sign(INVOICE, PRICE, deadline);

        // Same signature, different invoice id: the nonce no longer matches, so it fails.
        vm.prank(merchant2);
        checkout.createInvoice(keccak256("invoice-2"), PRICE, uint64(block.timestamp + 1 hours));
        vm.prank(relayer);
        vm.expectRevert(MockUSD8.InvalidSignature.selector);
        checkout.payWithAuthorization(keccak256("invoice-2"), buyer, 0, deadline, v, r, s);
    }

    function test_payWithAuthorization_cannotChangeAmount() public {
        // The amount is not a parameter, so there is no way to ask for a different
        // amount — but a signature authorizing a different value must also fail.
        _createInvoice();
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _sign(INVOICE, PRICE + 1, deadline);

        vm.prank(relayer);
        vm.expectRevert(MockUSD8.InvalidSignature.selector);
        checkout.payWithAuthorization(INVOICE, buyer, 0, deadline, v, r, s);
    }

    function test_payWithAuthorization_revertsWhenInvoiceExpired() public {
        _createInvoice();
        uint256 deadline = block.timestamp + 2 hours; // signature still valid...
        (uint8 v, bytes32 r, bytes32 s) = _sign(INVOICE, PRICE, deadline);
        vm.warp(block.timestamp + 1 hours + 1); // ...but the invoice has expired

        vm.prank(relayer);
        vm.expectRevert(abi.encodeWithSelector(InvoiceCheckout.InvoiceExpired.selector, INVOICE));
        checkout.payWithAuthorization(INVOICE, buyer, 0, deadline, v, r, s);
        assertFalse(checkout.isPaid(INVOICE));
    }

    function test_payWithAuthorization_expiredSignature() public {
        // Invoice outlives the signature window, so the token's own expiry is what fires.
        vm.prank(merchant);
        checkout.createInvoice(INVOICE, PRICE, uint64(block.timestamp + 2 hours));
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _sign(INVOICE, PRICE, deadline);
        vm.warp(deadline);

        vm.expectRevert(MockUSD8.AuthorizationExpired.selector);
        checkout.payWithAuthorization(INVOICE, buyer, 0, deadline, v, r, s);
    }

    function test_payWithAuthorization_noReplay() public {
        _createInvoice();
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _sign(INVOICE, PRICE, deadline);
        checkout.payWithAuthorization(INVOICE, buyer, 0, deadline, v, r, s);

        vm.expectRevert(abi.encodeWithSelector(InvoiceCheckout.AlreadyPaid.selector, INVOICE));
        checkout.payWithAuthorization(INVOICE, buyer, 0, deadline, v, r, s);
    }

    function test_payWithAuthorization_revertsOnUnknownInvoice() public {
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _sign(INVOICE, PRICE, deadline);
        vm.expectRevert(abi.encodeWithSelector(InvoiceCheckout.InvoiceNotFound.selector, INVOICE));
        checkout.payWithAuthorization(INVOICE, buyer, 0, deadline, v, r, s);
    }

    // ---------- constructor & fuzz ----------

    function test_constructor_rejectsZeroToken() public {
        vm.expectRevert(InvoiceCheckout.ZeroAddress.selector);
        new InvoiceCheckout(IERC20(address(0)));
    }

    function testFuzz_createAndPay(bytes32 invoiceId, uint256 amount, uint64 ttl) public {
        vm.assume(invoiceId != bytes32(0));
        amount = bound(amount, 1, 100e6);
        ttl = uint64(bound(ttl, 1, 30 days));
        vm.prank(merchant);
        checkout.createInvoice(invoiceId, amount, uint64(block.timestamp) + ttl);
        vm.startPrank(buyer);
        token.approve(address(checkout), amount);
        checkout.pay(invoiceId);
        vm.stopPrank();
        assertEq(token.balanceOf(merchant), amount);
        assertEq(checkout.paymentOf(invoiceId).amount, amount);
        assertTrue(checkout.isPaid(invoiceId));
    }

    function testFuzz_payWithAuthorization(bytes32 invoiceId, uint256 amount) public {
        vm.assume(invoiceId != bytes32(0));
        amount = bound(amount, 1, 100e6);
        vm.prank(merchant);
        checkout.createInvoice(invoiceId, amount, uint64(block.timestamp + 1 hours));
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _sign(invoiceId, amount, deadline);
        vm.prank(relayer);
        checkout.payWithAuthorization(invoiceId, buyer, 0, deadline, v, r, s);
        assertEq(token.balanceOf(merchant), amount);
    }
}
