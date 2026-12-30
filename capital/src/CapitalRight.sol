// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @notice Local rehearsal only. A new, accepted single-claim facility alongside FundedRight.
/// Original acceptance is final. New work is paid on acceptance and cannot spend the original backing.
contract CapitalRight {
    struct Terms {
        bytes32 key;
        address enterprise;
        address reviewer;
        address customer;
        address supplier;
        uint128 face;
        uint128 advance;
        uint128 payment;
        uint64 maturity;
        uint64 cutoff;
        uint64 expiry;
        bool transferable;
    }

    struct Claim {
        Terms terms;
        address buyer;
        address holder;
        bytes32 original;
        bytes32 delivery;
        bool assigned;
        bool collected;
        bool revoked;
        bool produced;
    }
    uint256 public locked;
    uint256 public outstanding;
    bytes32 public network;
    bool private busy;
    mapping(bytes32 => Claim) private registry;
    error Rejected();
    event Funded(
        bytes32 indexed id,
        address indexed buyer,
        address indexed owner,
        bytes32 original,
        uint256 face,
        uint64 maturity
    );
    event Revoked(bytes32 indexed id);
    event Assigned(bytes32 indexed id, address indexed holder, uint256 advance);
    event Paid(bytes32 indexed id, address indexed supplier, uint256 amount);
    event Delivered(bytes32 indexed id, address indexed customer, bytes32 work, uint256 amount);
    event Collected(bytes32 indexed id, address indexed holder, uint256 amount);

    constructor(bytes32 root) {
        check(root != bytes32(0));
        network = root;
    }

    function check(bool ok) private pure {
        if (!ok) revert Rejected();
    }
    modifier guard() {
        check(!busy);
        busy = true;
        _;
        busy = false;
    }

    function inspect(bytes32 id) external view returns (Claim memory) {
        return registry[id];
    }

    function rightId(address buyer, bytes32 key) public view returns (bytes32) {
        return keccak256(abi.encode("capital-v1", block.chainid, address(this), network, buyer, key));
    }

    function reviewHash(bytes32 id, Terms memory t, bytes32 work, bool second) public pure returns (bytes32) {
        return keccak256(abi.encode("work-v1", id, t, work, second));
    }

    function saleHash(bytes32 id, address provider, uint64 deadline) public view returns (bytes32) {
        Claim storage b = registry[id];
        return keccak256(abi.encode("sale-v1", id, b.terms, b.original, provider, deadline));
    }

    function verify(bytes32 digest, address signer, bytes calldata sig) private pure {
        check(signer != address(0) && sig.length == 65);
        bytes32 s = bytes32(sig[32:64]);
        check(uint256(s) <= 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0);
        bytes32 message = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", digest));
        check(ecrecover(message, uint8(sig[64]), bytes32(sig[:32]), s) == signer);
    }

    function pay(address recipient, uint256 amount) private {
        (bool ok,) = payable(recipient).call{value: amount}("");
        check(ok);
    }

    /// Original buyer and reviewer accept verified work. Deposit is irrevocable.
    function fund(Terms calldata t, bytes32 output, bytes calldata proof) external payable guard {
        bytes32 id = rightId(msg.sender, t.key);
        Claim storage b = registry[id];
        check(t.key != bytes32(0) && output != bytes32(0) && b.buyer == address(0));
        check(t.face == msg.value && t.advance > 0 && t.advance <= t.face && t.payment > 0);
        check(block.timestamp < t.cutoff && t.cutoff < t.expiry && t.expiry <= block.timestamp + 7 days);
        check(t.maturity == 0 || (t.maturity > t.cutoff && t.maturity < t.expiry));
        address[5] memory parties = [msg.sender, t.enterprise, t.reviewer, t.customer, t.supplier];
        for (uint256 i; i < 5; ++i) {
            check(parties[i] != address(0) && parties[i] != address(this));
            for (uint256 j; j < i; ++j) {
                check(parties[i] != parties[j]);
            }
        }
        verify(reviewHash(id, t, output, false), t.reviewer, proof);
        b.terms = t;
        b.buyer = msg.sender;
        b.holder = t.enterprise;
        b.original = output;
        locked += msg.value;
        outstanding++;
        emit Funded(id, msg.sender, t.enterprise, output, t.face, t.maturity);
    }

    /// Revokes unsold transfer authority only. No accepted claim can be cancelled.
    function revoke(bytes32 id) external guard {
        Claim storage b = registry[id];
        check(msg.sender == b.terms.enterprise && !b.revoked && !b.assigned && !b.collected);
        b.revoked = true;
        emit Revoked(id);
    }

    /// Explicit signed direction and settlement are one transition. No intermediate custody.
    function buy(bytes32 id, uint64 deadline, bytes calldata proof) external payable guard {
        Claim storage b = registry[id];
        Terms storage t = b.terms;
        check(t.transferable && !b.assigned && !b.collected && !b.revoked);
        check(block.timestamp < deadline && deadline <= t.cutoff && block.timestamp < t.maturity);
        check(msg.value == t.advance && msg.sender != b.buyer && msg.sender != t.enterprise);
        check(msg.sender != t.customer && msg.sender != t.supplier && msg.sender != t.reviewer);
        verify(saleHash(id, msg.sender, deadline), t.enterprise, proof);
        b.holder = msg.sender;
        b.assigned = true;
        emit Assigned(id, msg.sender, msg.value);
        pay(t.enterprise, msg.value);
    }

    /// Payment of a productive input never draws from the existing escrow.
    function produce(bytes32 id) external payable guard {
        Claim storage b = registry[id];
        check(msg.sender == b.terms.enterprise && !b.produced && (b.assigned || b.collected));
        check(block.timestamp < b.terms.cutoff && msg.value == b.terms.advance);
        b.produced = true;
        emit Paid(id, b.terms.supplier, msg.value);
        pay(b.terms.supplier, msg.value);
    }

    /// New customer pays only when it and the reviewer accept the actual output.
    function deliver(bytes32 id, bytes32 output, bytes calldata proof) external payable guard {
        Claim storage b = registry[id];
        check(b.produced && b.delivery == bytes32(0) && output != bytes32(0));
        check(msg.sender == b.terms.customer && block.timestamp < b.terms.expiry && msg.value == b.terms.payment);
        verify(reviewHash(id, b.terms, output, true), b.terms.reviewer, proof);
        b.delivery = output;
        emit Delivered(id, msg.sender, output, msg.value);
        pay(b.terms.enterprise, msg.value);
    }

    /// The current holder receives the original face amount even if the second job fails.
    function collect(bytes32 id) external guard {
        Claim storage b = registry[id];
        check(msg.sender == b.holder && !b.collected && block.timestamp >= b.terms.maturity);
        b.collected = true;
        locked -= b.terms.face;
        outstanding--;
        emit Collected(id, msg.sender, b.terms.face);
        pay(msg.sender, b.terms.face);
    }
}
