// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @notice Synthetic lab instrument. A two-stage escrow with one transferable
/// earned claim. The later stage always belongs to the enterprise. No loans,
/// secondary sales, pooled credit, creditor substitution or production use.
contract FundedRight {
    struct Terms {
        bytes32 agreement;
        address enterprise;
        address reviewer;
        uint128 face;
        uint128 later;
        uint64 delay;
        uint64 expiry;
        bool transferable;
    }

    struct Book {
        Terms terms;
        address buyer;
        address holder;
        uint64 maturity;
        bytes32 firstOutput;
        bytes32 secondOutput;
        bool assigned;
        bool challenged;
        bool disputed;
        bool collected;
        bool returned;
    }

    uint256 public locked;
    uint256 private busy;
    mapping(bytes32 => Book) private orders;
    error Denied();

    event Funded(bytes32 indexed id, address indexed buyer, address indexed enterprise, uint256 face, uint256 later);
    event Accepted(bytes32 indexed id, bytes32 indexed output, uint64 maturity);
    event Assigned(bytes32 indexed id, address indexed holder, uint256 price, uint256 amount);
    event FinalDelivery(bytes32 indexed id, bytes32 indexed output, uint256 amount);
    event Challenged(bytes32 indexed id, bytes32 indexed evidence);
    event Cleared(bytes32 indexed id, bytes32 indexed evidence);
    event Collected(bytes32 indexed id, address indexed holder, uint256 amount);
    event Refunded(bytes32 indexed id, uint256 amount);

    modifier guarded() {
        check(busy == 0);
        busy = 1;
        _;
        busy = 0;
    }

    function check(bool ok) private pure {
        if (!ok) revert Denied();
    }

    function inspect(bytes32 id) external view returns (Book memory) {
        return orders[id];
    }

    function rightId(address buyer, bytes32 agreement) public view returns (bytes32) {
        return keccak256(abi.encode("funded-right-v1", block.chainid, address(this), buyer, agreement));
    }

    function open(Terms calldata t) external payable guarded {
        bytes32 id = rightId(msg.sender, t.agreement);
        Book storage b = orders[id];
        check(t.agreement != bytes32(0) && b.buyer == address(0));
        check(t.enterprise != address(0) && t.reviewer != address(0) && t.enterprise != t.reviewer);
        check(msg.sender != t.enterprise && msg.sender != t.reviewer);
        check(t.enterprise != address(this) && t.reviewer != address(this));
        check(t.face != 0 && t.later != 0 && uint256(t.face) + t.later == msg.value);
        check(block.timestamp < t.expiry && t.expiry <= block.timestamp + 7 days && t.delay <= 1 days);
        b.terms = t;
        b.buyer = msg.sender;
        b.holder = t.enterprise;
        locked += msg.value;
        emit Funded(id, msg.sender, t.enterprise, t.face, t.later);
    }

    function reviewHash(bytes32 id, bytes32 output, bool second) public view returns (bytes32) {
        return keccak256(abi.encode("delivery-v1", id, orders[id].terms, output, second));
    }

    function saleHash(bytes32 id, address provider, uint256 price, uint64 deadline) public view returns (bytes32) {
        Book storage b = orders[id];
        return keccak256(abi.encode("assignment-v1", id, b.terms, b.firstOutput, b.maturity, provider, price, deadline));
    }

    function verify(bytes32 digest, address signer, bytes calldata sig) private pure {
        check(signer != address(0) && sig.length == 65);
        uint8 v = uint8(sig[64]);
        bytes32 s = bytes32(sig[32:64]);
        check(uint256(s) <= 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0);
        bytes32 message = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", digest));
        check(ecrecover(message, v, bytes32(sig[:32]), s) == signer);
    }

    function pay(address recipient, uint256 amount) private {
        (bool ok,) = payable(recipient).call{value: amount}("");
        check(ok);
    }

    /// @dev Buyer and reviewer must both attest the exact output before expiry.
    function accept(bytes32 id, bytes32 output, bool second, bytes calldata proof) external guarded {
        Book storage b = orders[id];
        check(msg.sender == b.buyer && block.timestamp < b.terms.expiry && output != bytes32(0));
        verify(reviewHash(id, output, second), b.terms.reviewer, proof);
        if (second) {
            check(b.firstOutput != bytes32(0) && b.secondOutput == bytes32(0) && !b.disputed);
            b.secondOutput = output;
            locked -= b.terms.later;
            emit FinalDelivery(id, output, b.terms.later);
            pay(b.terms.enterprise, b.terms.later);
        } else {
            check(b.firstOutput == bytes32(0));
            b.firstOutput = output;
            b.maturity = uint64(block.timestamp + b.terms.delay);
            emit Accepted(id, output, b.maturity);
        }
    }

    /// @dev Enterprise signs a single provider, exact payment and deadline.
    /// Provider consents via the transaction. A failed transfer rolls back ownership.
    function buy(bytes32 id, uint64 deadline, bytes calldata approval) external payable guarded {
        Book storage b = orders[id];
        check(b.firstOutput != bytes32(0) && b.terms.transferable && !b.assigned && !b.disputed);
        check(!b.collected && !b.returned && block.timestamp < b.maturity && block.timestamp < b.terms.expiry);
        check(block.timestamp < deadline && msg.value > 0 && msg.value <= b.terms.face);
        check(msg.sender != b.buyer && msg.sender != b.holder && msg.sender != b.terms.reviewer);
        verify(saleHash(id, msg.sender, msg.value, deadline), b.terms.enterprise, approval);
        b.holder = msg.sender;
        b.assigned = true;
        emit Assigned(id, msg.sender, msg.value, b.terms.face);
        pay(b.terms.enterprise, msg.value);
    }

    /// @dev The buyer can flag the original work once before maturity. Only the
    /// designated reviewer can clear it. No automatic confiscation or diversion.
    function challenge(bytes32 id, bytes32 evidence) external guarded {
        Book storage b = orders[id];
        check(msg.sender == b.buyer && !b.challenged && block.timestamp < b.maturity && evidence != bytes32(0));
        b.challenged = true;
        b.disputed = true;
        emit Challenged(id, evidence);
    }

    function clear(bytes32 id, bytes32 evidence) external guarded {
        Book storage b = orders[id];
        check(msg.sender == b.terms.reviewer && b.disputed && evidence != bytes32(0));
        b.disputed = false;
        emit Cleared(id, evidence);
    }

    function collect(bytes32 id) external guarded {
        Book storage b = orders[id];
        check(msg.sender == b.holder && b.firstOutput != bytes32(0) && !b.disputed && !b.collected);
        check(block.timestamp >= b.maturity);
        b.collected = true;
        locked -= b.terms.face;
        emit Collected(id, msg.sender, b.terms.face);
        pay(msg.sender, b.terms.face);
    }

    /// @dev Unfinished work only. An earned claim survives even a late refund.
    function refund(bytes32 id) external guarded {
        Book storage b = orders[id];
        check(b.buyer != address(0) && block.timestamp >= b.terms.expiry);
        check(b.secondOutput == bytes32(0) && !b.returned);
        b.returned = true;
        uint256 amount = b.terms.later;
        if (b.firstOutput == bytes32(0)) amount += b.terms.face;
        locked -= amount;
        emit Refunded(id, amount);
        pay(b.buyer, amount);
    }
}
