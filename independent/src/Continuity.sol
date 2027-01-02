// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @notice Reversible receiver for the funded synthetic refusal drill. Only the
/// named engineer can restore collection, and the proceeds always go there.
contract EngineerInbox {
    address public payer;
    address payable public engineer;
    bool public enabled;

    constructor(address to) {
        payer = msg.sender;
        engineer = payable(to);
    }

    function enable() external {
        require(msg.sender == payer && !enabled);
        enabled = true;
    }

    receive() external payable {
        require(msg.sender == payer && enabled);
        (bool ok,) = engineer.call{value: msg.value}("");
        require(ok);
    }
}

/// @notice One-use private research order. An operator has no authority to redirect earned funds.
contract Continuity {
    uint256 public pendingWei; // proof of closure uses slots 0 and 1
    uint256 public openClaims;
    uint256 constant UNIT = 1e12;
    bytes32 public domain;
    uint64 public deadline;
    uint8 public generation;
    bool public funded;
    bool public vested;
    bool public closed;
    bool private busy;
    address public operator;
    address[10] public team; // buyer, old, reviewer, engineer, F, two successors, three seats
    mapping(uint8 => bool) public collected;

    event Funded(bytes32 domain, uint256 amount);
    event Vested(uint256 reviewer, uint256 engineer);
    event Paid(uint8 index, address payee, uint256 amount);
    event Changed(address candidate, uint8 generation, bytes32 checkpoint);
    event Refused(uint8 reason, address actor);
    event Completed(bytes32 result);
    event Expired();

    constructor(bytes32 network, bytes32 order, uint64 end, address[10] memory members, bool deferred) {
        require(network != 0 && order != 0 && end > block.timestamp);
        for (uint256 i; i < members.length; ++i) {
            require(members[i] != address(0) && members[i] != address(this));
            for (uint256 j; j < i; ++j) {
                require(members[i] != members[j]);
            }
        }
        team = members;
        if (deferred) inbox = new EngineerInbox(members[3]);
        operator = members[1];
        generation = 7;
        deadline = end;
        domain = keccak256(
            abi.encode("independent19", block.chainid, address(this), network, order, end, members, deferred)
        );
    }

    /// @dev Fresh signatures require recovery of the four affected identities.
    /// The domain binds chain, deployment, network, order, destinations and deadline.
    bool public revoked;
    event Revoked(address participant);

    /// The four consent holders can each invalidate the pending offer.
    function revoke() external {
        require(!funded && !revoked);
        require(msg.sender == team[0] || msg.sender == team[1] || msg.sender == team[2] || msg.sender == team[3]);
        revoked = true;
        emit Revoked(msg.sender);
    }

    function admission(bytes32 witness, uint64 validUntil) public view returns (bytes32) {
        return
            keccak256(
                abi.encode(domain, "recovery19", uint256(1000 * UNIT), witness, validUntil, address(this).codehash)
            );
    }

    function fund(bytes32 expected, bytes32 witness, uint64 validUntil, bytes[4] calldata consent) external payable {
        require(!funded && expected == domain && msg.sender == team[0] && block.timestamp < deadline);
        require(msg.value == 1000 * UNIT);
        require(!revoked && witness != bytes32(0) && block.timestamp < validUntil && validUntil <= deadline);
        bytes32 challenge = admission(witness, validUntil);
        for (uint256 i; i < 4; ++i) {
            require(signedBy(challenge, consent[i], team[i]), "missing recovery consent");
        }
        funded = true;
        pendingWei = msg.value;
        openClaims = 1;
        emit Funded(domain, msg.value);
    }

    /// The buyer affirms the two prior services. Only the 700 balance remains contingent.
    function vest(bytes32 expected) external {
        require(
            funded && !vested && !closed && expected == domain && msg.sender == team[0] && block.timestamp < deadline
        );
        vested = true;
        openClaims += 2;
        emit Vested(120 * UNIT, 180 * UNIT);
    }

    modifier guarded() {
        require(!busy);
        busy = true;
        _;
        busy = false;
    }

    EngineerInbox public inbox;
    event Enabled(address engineer);

    function enable(bytes32 expected) external guarded {
        require(vested && !collected[3] && expected == domain && msg.sender == team[3] && address(inbox) != address(0));
        inbox.enable();
        emit Enabled(team[3]);
    }

    function pay(uint8 i, uint256 amount) private {
        --openClaims;
        pendingWei -= amount;
        emit Paid(i, team[i], amount);
        address recipient = i == 3 && address(inbox) != address(0) ? address(inbox) : team[i];
        (bool ok,) = recipient.call{value: amount}("");
        require(ok);
    }

    /// Any relayer can carry the claim. The caller can never replace its beneficiary.
    function withdraw(bytes32 expected, uint8 i) external guarded {
        require(expected == domain && vested && (i == 2 || i == 3));
        if (collected[i]) {
            emit Refused(1, msg.sender);
            return;
        }
        collected[i] = true;
        pay(i, (i == 2 ? 120 : 180) * UNIT);
    }

    function signedBy(bytes32 hash, bytes calldata sig, address signer) private pure returns (bool) {
        if (sig.length != 65) return false;
        bytes32 s = bytes32(sig[32:64]);
        if (uint256(s) > 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0) return false;
        return ecrecover(
            keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", hash)), uint8(sig[64]), bytes32(sig[:32]), s
        ) == signer;
    }

    function nomination(uint8 candidate, bytes32 checkpoint) public view returns (bytes32) {
        return keccak256(abi.encode(domain, "assume", uint8(7), candidate, checkpoint, uint256(700 * UNIT)));
    }

    function activate(uint8 candidate, bytes32 checkpoint, uint8[2] calldata seats, bytes[4] calldata approvals)
        external
        guarded
    {
        require(vested && collected[2] && (candidate == 5 || candidate == 6) && checkpoint != 0);
        require(seats[0] >= 7 && seats[0] < seats[1] && seats[1] <= 9);
        bytes32 h = nomination(candidate, checkpoint);
        require(signedBy(h, approvals[0], team[0]) && signedBy(h, approvals[1], team[candidate]));
        require(signedBy(h, approvals[2], team[seats[0]]) && signedBy(h, approvals[3], team[seats[1]]));
        if (generation != 7 || pendingWei != 880 * UNIT || openClaims != 2 || closed || block.timestamp >= deadline) {
            emit Refused(2, team[candidate]);
            return;
        }
        generation = 8;
        operator = team[candidate];
        emit Changed(operator, generation, checkpoint);
    }

    function acceptance(bytes32 result) public view returns (bytes32) {
        return keccak256(abi.encode(domain, "deliver", uint8(8), operator, result, uint256(700 * UNIT)));
    }

    function complete(uint8 epoch, bytes32 result, bytes calldata approval) external guarded {
        if (msg.sender != operator || generation != epoch || generation != 8 || closed || block.timestamp >= deadline) {
            emit Refused(3, msg.sender);
            return;
        }
        require(result != 0 && signedBy(acceptance(result), approval, team[0]));
        closed = true;
        emit Completed(result);
        pay(4, 700 * UNIT);
    }

    function exit(bytes32 expected) external guarded {
        require(funded && expected == domain && block.timestamp >= deadline);
        if (closed) {
            emit Refused(4, msg.sender);
            return;
        }
        closed = true;
        emit Expired();
        pay(0, (vested ? 700 : 1000) * UNIT);
    }
}
