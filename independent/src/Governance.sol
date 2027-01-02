// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @notice One-use private research order. An operator has no authority to redirect earned funds.
contract Governance {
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

    constructor(bytes32 network, bytes32 order, uint64 end, address[10] memory members) {
        require(network != 0 && order != 0 && end > block.timestamp);
        for (uint256 i; i < members.length; ++i) {
            if (i == 5) {
                require(members[i] == address(0));
                continue;
            }
            require(members[i] != address(0) && members[i] != address(this));
            for (uint256 j; j < i; ++j) {
                require(members[i] != members[j]);
            }
        }
        team = members;
        operator = members[1];
        generation = 7;
        deadline = end;
        domain = keccak256(
            abi.encode("independent19-governance", block.chainid, address(this), network, order, end, members)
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

    function pay(uint8 i, uint256 amount) private {
        --openClaims;
        pendingWei -= amount;
        emit Paid(i, team[i], amount);
        (bool ok,) = team[i].call{value: amount}("");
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

    uint8 public tick;
    uint8 public currentLimit = 40;
    uint8 public oldFree = 20; // 40 minus 9 paid and 11 encumbered
    uint8 public authorized;
    uint256 public publicationBlock;
    bool public reviewed;
    bool public settled;
    bool public objected;
    bytes32 public anchor;

    event Proposed(bytes32 checkpoint, uint8 tick, uint8 proposed, uint8 held);
    event Reviewed(uint8 tick, uint8 activeLimit);
    event Admitted(address nominee, uint8 termEnd);
    event Enacted(uint8 tick, uint8 oldLimit, uint8 newLimit, uint8 oldRemaining);
    event Granted(uint8 epoch, uint8 amount);
    event Objected();

    // Finite profile. Every proposal binds this one network, obligation, membership,
    // exact checkpoint, generation at offer, and the named operation.
    function ballot(string memory purpose, uint8 epoch, bytes32 checkpoint, address subject)
        public
        view
        returns (bytes32)
    {
        return keccak256(abi.encode(domain, purpose, epoch, checkpoint, subject));
    }

    function quorum(bytes32 h, uint8[2] calldata seats, bytes[] calldata proofs) private view {
        require(seats[0] >= 7 && seats[0] < seats[1] && seats[1] <= 9);
        require(
            signedBy(h, proofs[0], team[0]) && signedBy(h, proofs[1], team[seats[0]])
                && signedBy(h, proofs[2], team[seats[1]])
        );
    }

    function publish(bytes32 cp, uint8[2] calldata seats, bytes[] calldata approvals) external payable guarded {
        require(
            vested && collected[2] && !closed && generation == 7 && tick == 0 && cp != 0 && block.timestamp < deadline
        );
        require(msg.sender == team[0] && msg.value == 7 * UNIT && approvals.length == 3);
        quorum(ballot("publish32@5/old7", 7, cp, team[1]), seats, approvals);
        tick = 5;
        anchor = cp;
        publicationBlock = block.number;
        emit Proposed(cp, 5, 32, 7);
    }

    function review(uint8[2] calldata seats, bytes[] calldata approvals) external {
        require(
            tick == 5 && !closed && !objected && approvals.length == 6 && block.number > publicationBlock
                && block.timestamp < deadline
        );
        bytes32 h = ballot("review@8", 7, anchor, team[0]);
        quorum(h, seats, approvals);
        for (uint8 i = 2; i <= 4; ++i) {
            require(signedBy(h, approvals[i + 1], team[i]));
        }
        reviewed = true;
        tick = 8;
        emit Reviewed(tick, currentLimit);
    }

    function object() external {
        require(msg.sender == team[0] && (tick == 5 || tick == 8) && !closed && !objected);
        objected = true;
        emit Objected();
    }

    function admit(address candidate, uint8[2] calldata seats, bytes[] calldata approvals) external {
        require(reviewed && tick == 8 && !closed && !objected && !busy && team[5] == address(0));
        require(
            candidate != address(0) && candidate != address(this) && msg.sender == candidate
                && block.timestamp < deadline
        );
        for (uint8 i = 0; i < 10; ++i) {
            require(candidate != team[i]);
        }
        bytes32 h = ballot("admit/plan-only/until9/own-recovery", 7, anchor, candidate);
        quorum(h, seats, approvals);
        require(approvals.length == 4 && signedBy(h, approvals[3], candidate));
        team[5] = candidate;
        emit Admitted(candidate, 9);
    }

    // 7 of the 11 previously encumbered. Original destination and discharge are
    // independent of who wins the cutover. A relay cannot obtain a second fee.
    function settleFee(bytes32 expected) public guarded {
        require(expected == domain && tick >= 5);
        if (settled) {
            emit Refused(5, msg.sender);
            return;
        }
        settled = true;
        oldFree = 24;
        emit Paid(1, team[1], 7 * UNIT);
        (bool ok,) = team[1].call{value: 7 * UNIT}("");
        require(ok);
    }

    function rotate(uint8 prior, uint8 candidate, uint8[2] calldata seats, bytes[] calldata approvals)
        external
        guarded
    {
        require(prior == 7 || prior == 8);
        require(candidate == (prior == 7 ? 5 : 6) && team[candidate] != address(0));
        bytes32 h = ballot("rotate", prior, anchor, team[candidate]);
        quorum(h, seats, approvals);
        require(approvals.length == 4 && signedBy(h, approvals[3], team[candidate]));
        if (
            closed || generation != prior || block.timestamp >= deadline || tick != (prior == 7 ? 8 : 9) || objected
                || pendingWei != 880 * UNIT || openClaims != 2
        ) {
            emit Refused(2, team[candidate]);
            return;
        }
        authorized = 0;
        generation = prior + 1;
        operator = team[candidate];
        emit Changed(operator, generation, anchor);
    }

    bool public pendingAtRotation;
    event Pending(uint8 oldEpoch, uint8 remaining);

    function observeFee(bytes32 expected) external guarded {
        require(
            expected == domain && !settled && !pendingAtRotation && !closed && generation == 8 && tick == 8
                && msg.sender == team[1]
        );
        pendingAtRotation = true;
        emit Pending(7, oldFree);
    }

    /// Preserve 9 spent and the full 11 hold until 7 is paid and 4 released.
    function available() public view returns (uint8) {
        return currentLimit - 9 - (settled ? 7 : 11) - authorized;
    }

    function enact(uint8[2] calldata seats, bytes[] calldata approvals) external guarded {
        require(
            !closed && !objected && reviewed && pendingAtRotation && tick == 8 && block.timestamp < deadline
                && generation == 8
        );
        require(block.number >= publicationBlock + 4 && approvals.length == 3);
        quorum(ballot("enact32@9", 8, anchor, team[0]), seats, approvals);
        tick = 9;
        currentLimit = 32;
        authorized = 0;
        emit Enacted(tick, 40, currentLimit, oldFree);
    }

    function grant(uint8 epoch, uint8 amount, bytes calldata consent) external {
        require(!busy && amount > 0);
        if (
            msg.sender != operator || epoch != generation || epoch != 9 || closed || block.timestamp >= deadline
                || amount > available() || authorized != 0
        ) {
            emit Refused(6, msg.sender);
            return;
        }
        bytes32 h = keccak256(abi.encode(domain, "planning-mandate", epoch, anchor, operator, amount));
        require(signedBy(h, consent, team[0]));
        authorized = amount;
        emit Granted(epoch, amount);
    }

    function exit(bytes32 expected) external guarded {
        require(funded && expected == domain && (block.timestamp >= deadline || msg.sender == team[0]));
        if (closed) {
            emit Refused(4, msg.sender);
            return;
        }
        closed = true;
        authorized = 0;
        emit Expired();
        pay(0, (vested ? 700 : 1000) * UNIT);
    }
}
