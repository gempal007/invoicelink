// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @notice EIP-3009 (USDC-style) signed transfers. tUSD8 on Aevum implements this.
interface IERC3009 {
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external;
}

/// @title InvoiceCheckout
/// @notice A stablecoin invoice checkout. Unlike the starter kit's Checkout, the merchant
///         writes the amount AND the expiry on-chain when creating the invoice, so the
///         contract — not the app — enforces "pay exactly this much, before this time".
///         A buyer can never mark an invoice paid with a smaller amount, and an expired
///         invoice can never be paid at all.
/// @dev Two ways to pay, both for the exact on-chain amount:
///      1. `pay`: the buyer approves this contract, then calls `pay` (two transactions,
///         buyer pays gas).
///      2. `payWithAuthorization`: the buyer signs an EIP-3009 message off-chain and anyone
///         (merchant, backend, relayer) submits it. The buyer needs no native gas.
///         The signed nonce must be `authorizationNonce(invoiceId)`, tying the signature
///         to this invoice, so a relayer can't reuse it for a different invoice.
///      The contract never takes a fee and never holds funds: money goes straight from
///      buyer to merchant. `InvoicePaid` is the verifiable receipt.
contract InvoiceCheckout {
    using SafeERC20 for IERC20;

    struct Invoice {
        address merchant;
        uint256 amount;
        uint64 expiresAt;
        bool exists;
    }

    struct Payment {
        address payer;
        uint64 paidAt;
        uint256 amount;
    }

    IERC20 public immutable token;

    mapping(bytes32 invoiceId => Invoice) private _invoices;
    mapping(bytes32 invoiceId => Payment) private _payments;

    event InvoiceCreated(
        bytes32 indexed invoiceId, address indexed merchant, uint256 amount, uint64 expiresAt
    );
    event InvoicePaid(bytes32 indexed invoiceId, address indexed payer, uint256 amount);

    error InvoiceExists(bytes32 invoiceId);
    error InvoiceNotFound(bytes32 invoiceId);
    error AlreadyPaid(bytes32 invoiceId);
    error InvoiceExpired(bytes32 invoiceId);
    error ZeroAmount();
    error ZeroAddress();
    error InvalidExpiry();

    constructor(IERC20 token_) {
        if (address(token_) == address(0)) revert ZeroAddress();
        token = token_;
    }

    /// @notice Create an invoice. The caller becomes its merchant and receives the payment.
    /// @dev `expiresAt` must be in the future. The invoice id is global: two merchants
    ///      cannot reuse the same id, so an id always maps to one amount and one merchant.
    function createInvoice(bytes32 invoiceId, uint256 amount, uint64 expiresAt) external {
        if (amount == 0) revert ZeroAmount();
        if (expiresAt <= block.timestamp) revert InvalidExpiry();
        if (_invoices[invoiceId].exists) revert InvoiceExists(invoiceId);
        _invoices[invoiceId] =
            Invoice({merchant: msg.sender, amount: amount, expiresAt: expiresAt, exists: true});
        emit InvoiceCreated(invoiceId, msg.sender, amount, expiresAt);
    }

    /// @notice Pay the invoice's exact on-chain amount with tokens approved to this contract.
    function pay(bytes32 invoiceId) external {
        Invoice memory inv = _settle(invoiceId, msg.sender);
        token.safeTransferFrom(msg.sender, inv.merchant, inv.amount);
    }

    /// @notice Pay the invoice's exact on-chain amount with an EIP-3009
    ///         `ReceiveWithAuthorization` signed by `from`.
    /// @dev The signed nonce must be `authorizationNonce(invoiceId)`. `to` in the signed
    ///      message must be this contract. The amount is NOT a parameter: the signature
    ///      must authorize exactly the invoice amount, or the token rejects it.
    function payWithAuthorization(
        bytes32 invoiceId,
        address from,
        uint256 validAfter,
        uint256 validBefore,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        Invoice memory inv = _settle(invoiceId, from);
        IERC3009(address(token)).receiveWithAuthorization(
            from, address(this), inv.amount, validAfter, validBefore, authorizationNonce(invoiceId), v, r, s
        );
        token.safeTransfer(inv.merchant, inv.amount);
    }

    /// @notice The EIP-3009 nonce a buyer must sign to pay `invoiceId` through this contract.
    function authorizationNonce(bytes32 invoiceId) public view returns (bytes32) {
        return keccak256(abi.encode(address(this), invoiceId));
    }

    function invoiceOf(bytes32 invoiceId) external view returns (Invoice memory) {
        return _invoices[invoiceId];
    }

    function paymentOf(bytes32 invoiceId) external view returns (Payment memory) {
        return _payments[invoiceId];
    }

    function isPaid(bytes32 invoiceId) external view returns (bool) {
        return _payments[invoiceId].payer != address(0);
    }

    /// @dev Checks existence, double-payment and expiry, then records the payment and
    ///      emits the receipt. The token transfer that follows reverts the whole call
    ///      if it fails, so a recorded payment always means money moved.
    function _settle(bytes32 invoiceId, address payer) private returns (Invoice memory inv) {
        inv = _invoices[invoiceId];
        if (!inv.exists) revert InvoiceNotFound(invoiceId);
        if (_payments[invoiceId].payer != address(0)) revert AlreadyPaid(invoiceId);
        if (block.timestamp >= inv.expiresAt) revert InvoiceExpired(invoiceId);
        _payments[invoiceId] = Payment({payer: payer, paidAt: uint64(block.timestamp), amount: inv.amount});
        emit InvoicePaid(invoiceId, payer, inv.amount);
    }
}
