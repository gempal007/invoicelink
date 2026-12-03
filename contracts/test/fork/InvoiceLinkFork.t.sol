// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {InvoiceCheckout} from "../../src/InvoiceCheckout.sol";
import {Signing} from "../Signing.sol";

interface ITUSD8 is IERC20 {
    function DOMAIN_SEPARATOR() external view returns (bytes32);
    function authorizationState(address, bytes32) external view returns (bool);
}

/// @notice Runs InvoiceCheckout against the REAL tUSD8 on a local fork of Aevum testnet.
///         No funds needed: `deal` writes a balance into the fork only.
///         Run with: forge test --match-path 'test/fork/*' --fork-url aevum --evm-version shanghai
contract InvoiceLinkForkTest is Test {
    ITUSD8 constant TUSD8 = ITUSD8(0x456569838f1d43009A91ebA4263147Afd7233483);

    function test_realTusd8_domain() public view {
        assertEq(block.chainid, 44005, "run with --fork-url aevum");
        bytes32 expected = keccak256(
            abi.encode(
                keccak256(
                    "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
                ),
                keccak256("tUSD8"),
                keccak256("2"),
                uint256(44005),
                address(TUSD8)
            )
        );
        assertEq(TUSD8.DOMAIN_SEPARATOR(), expected);
    }

    function test_realTusd8_createAndPay() public {
        address merchant = makeAddr("merchant");
        address buyer = makeAddr("buyer");
        InvoiceCheckout checkout = new InvoiceCheckout(TUSD8);
        deal(address(TUSD8), buyer, 10e6);

        bytes32 invoiceId = keccak256("fork-invoice-1");
        vm.prank(merchant);
        checkout.createInvoice(invoiceId, 3e6, uint64(block.timestamp + 1 hours));

        vm.startPrank(buyer);
        TUSD8.approve(address(checkout), 3e6);
        checkout.pay(invoiceId);
        vm.stopPrank();

        assertEq(TUSD8.balanceOf(merchant), 3e6);
        assertTrue(checkout.isPaid(invoiceId));
        assertEq(checkout.paymentOf(invoiceId).amount, 3e6);
    }

    function test_realTusd8_payWithAuthorization() public {
        address merchant = makeAddr("merchant");
        (address buyer, uint256 key) = makeAddrAndKey("buyer");
        InvoiceCheckout checkout = new InvoiceCheckout(TUSD8);
        deal(address(TUSD8), buyer, 10e6);

        bytes32 invoiceId = keccak256("fork-invoice-2");
        vm.prank(merchant);
        checkout.createInvoice(invoiceId, 5e6, uint64(block.timestamp + 1 hours));

        uint256 deadline = block.timestamp + 1 hours;
        Signing.Auth memory a = Signing.Auth({
            from: buyer,
            to: address(checkout),
            value: 5e6,
            validAfter: 0,
            validBefore: deadline,
            nonce: checkout.authorizationNonce(invoiceId)
        });
        (uint8 v, bytes32 r, bytes32 s) = Signing.signReceive(vm, key, TUSD8.DOMAIN_SEPARATOR(), a);

        vm.prank(makeAddr("relayer"));
        checkout.payWithAuthorization(invoiceId, buyer, 0, deadline, v, r, s);

        assertEq(TUSD8.balanceOf(merchant), 5e6);
        assertEq(TUSD8.balanceOf(buyer), 5e6);
        assertTrue(TUSD8.authorizationState(buyer, checkout.authorizationNonce(invoiceId)));
    }

    function test_realTusd8_expiredInvoiceCannotBePaid() public {
        address merchant = makeAddr("merchant");
        address buyer = makeAddr("buyer");
        InvoiceCheckout checkout = new InvoiceCheckout(TUSD8);
        deal(address(TUSD8), buyer, 10e6);

        bytes32 invoiceId = keccak256("fork-invoice-3");
        vm.prank(merchant);
        checkout.createInvoice(invoiceId, 3e6, uint64(block.timestamp + 1 hours));

        vm.warp(block.timestamp + 1 hours + 1);
        vm.startPrank(buyer);
        TUSD8.approve(address(checkout), 3e6);
        vm.expectRevert(
            abi.encodeWithSelector(InvoiceCheckout.InvoiceExpired.selector, invoiceId)
        );
        checkout.pay(invoiceId);
        vm.stopPrank();
        assertFalse(checkout.isPaid(invoiceId));
    }
}
