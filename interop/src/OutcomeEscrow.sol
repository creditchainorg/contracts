// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @notice Fixed-price local research escrow. Only synthetic private-network demonstrations.
/// The buyer may opt out of a shared relay until inclusion. An earned outcome never reverts
/// to a buyer refund because a relayer stalled. Failed bundles revert as a unit.
contract OutcomeEscrow {
    uint256 public escrowWei; // slot 0
    uint256 public pending; // slot 1
    uint256 private constant U = 1e12;
    uint256 public constant LIMIT = 4;
    bytes32 public network;
    uint64 public deadline;
    address public buyer;
    address public prime;
    address public normalizer;
    address public builder;
    address public child;
    address public reviewer;
    address public standby;
    address public clearingAgent;
    uint256 public constant RELAY_FEE = 50 * U;
    event Cleared(bytes32 indexed order, address indexed agent, uint256 fee);
    uint256 private entered;

    enum Outcome {
        None,
        Base,
        Replacement,
        Rejection,
        Integrated
    }

    struct Entry {
        bool exists;
        bool shared;
        bool paidChild;
        bool integrated;
        bool closed;
        Outcome outcome;
    }

    struct Verdict {
        bytes32 order;
        bytes32 root; // typed commitment over order, graph, manifest, verdict and buyer use
        Outcome outcome;
        bytes buyerApproval;
        bytes reviewApproval;
    }
    mapping(bytes32 => Entry) public rights;

    event Funded(bytes32 indexed order, uint256 price, bool integrated, bool shared);
    event Individual(bytes32 indexed order);
    event Cost(bytes32 indexed order, address indexed from, address indexed beneficiary, uint256 amount);
    event Adjudicated(bytes32 indexed order, bytes32 indexed root, Outcome outcome);
    event Closed(bytes32 indexed order, address indexed beneficiary, uint256 amount, bool shared);

    modifier exclusive() {
        require(entered == 0);
        entered = 1;
        _;
        entered = 0;
    }

    constructor(bytes32 domain, uint64 cutoff, address[7] memory team, address agent) {
        require(agent != address(0) && agent != address(this));
        clearingAgent = agent;
        require(domain != 0 && cutoff > block.timestamp && cutoff <= block.timestamp + 1 hours);
        for (uint256 i; i < team.length; ++i) {
            require(team[i] != agent && team[i] != address(0) && team[i] != address(this));
            for (uint256 j; j < i; ++j) {
                require(team[j] != team[i]);
            }
        }
        network = domain;
        deadline = cutoff;
        (buyer, prime, normalizer, builder, child, reviewer, standby) =
        (team[0], team[1], team[2], team[3], team[4], team[5], team[6]);
    }

    function approval(bytes32 id, bytes32 root, Outcome outcome) public view returns (bytes32) {
        return
            keccak256(
                abi.encode("layout-outcome-v15", block.chainid, address(this), network, id, root, outcome, deadline)
            );
    }

    function _auth(bytes32 hash, bytes calldata sig, address signer) private pure returns (bool) {
        if (sig.length != 65) return false;
        bytes32 s = bytes32(sig[32:64]);
        if (uint256(s) > 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0) return false;
        return ecrecover(
            keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", hash)), uint8(sig[64]), bytes32(sig[:32]), s
        ) == signer;
    }

    function _price(bool integrated) private pure returns (uint256) {
        return integrated ? 1790 * U : 1760 * U;
    }

    function _length(uint256 count) private pure {
        require(count > 0 && count <= LIMIT);
    }

    function fund(bytes32[] calldata orders, bool[] calldata integrated, bool shared) external payable exclusive {
        _length(orders.length);
        require(msg.sender == buyer && block.timestamp < deadline && integrated.length == orders.length);
        require(shared || orders.length == 1);
        uint256 total;
        for (uint256 i; i < orders.length; ++i) {
            bytes32 id = orders[i];
            require(id != 0 && !rights[id].exists);
            rights[id] = Entry(true, shared, false, integrated[i], false, Outcome.None);
            uint256 price = _price(integrated[i]);
            total += price;
            emit Funded(id, price, integrated[i], shared);
        }
        require(msg.value == total);
        pending += orders.length;
        escrowWei += total;
    }

    function optOut(bytes32 id) external exclusive {
        Entry storage r = rights[id];
        require(msg.sender == buyer && r.shared && !r.closed);
        r.shared = false;
        emit Individual(id);
    }

    function _send(address payee, uint256 amount) private {
        (bool ok,) = payee.call{value: amount}("");
        require(ok);
    }

    function _cost(bytes32 id, address payee, uint256 amount) private {
        emit Cost(id, msg.sender, payee, amount);
        _send(payee, amount);
    }

    function honorChild(bytes32[] calldata orders) external payable exclusive {
        _length(orders.length);
        require(msg.sender == builder && msg.value == orders.length * 100 * U && block.timestamp < deadline);
        for (uint256 i; i < orders.length; ++i) {
            Entry storage r = rights[orders[i]];
            require(r.exists && !r.integrated && !r.closed && !r.paidChild && (r.shared || orders.length == 1));
            r.paidChild = true;
            _cost(orders[i], child, 100 * U);
        }
    }

    function deliver(Verdict[] calldata verdicts) external payable exclusive {
        _length(verdicts.length);
        require(msg.sender == prime && block.timestamp < deadline);
        uint256 total;
        for (uint256 i; i < verdicts.length; ++i) {
            Verdict calldata v = verdicts[i];
            Entry storage r = rights[v.order];
            require(r.exists && !r.closed && r.outcome == Outcome.None && (r.shared || verdicts.length == 1));
            require(v.root != 0 && v.outcome != Outcome.None && (r.integrated == (v.outcome == Outcome.Integrated)));
            require(r.integrated || r.paidChild);
            bytes32 hash = approval(v.order, v.root, v.outcome);
            require(_auth(hash, v.buyerApproval, buyer) && _auth(hash, v.reviewApproval, reviewer));
            r.outcome = v.outcome;
            emit Adjudicated(v.order, v.root, v.outcome);
            total += 120 * U;
            _cost(v.order, reviewer, 120 * U);
            if (r.integrated) continue;
            total += 650 * U;
            _cost(v.order, normalizer, 620 * U);
            _cost(v.order, standby, 30 * U);
            if (v.outcome == Outcome.Base) {
                total += 480 * U;
                _cost(v.order, builder, 480 * U);
            } else if (v.outcome == Outcome.Replacement) {
                total += 525 * U;
                _cost(v.order, standby, 525 * U);
            }
        }
        require(total == msg.value);
    }

    /// Only the contracted relay can claim its fee. Rejections always refund in full.
    function relay(bytes32[] calldata orders) external exclusive {
        require(msg.sender == clearingAgent);
        _length(orders.length);
        require(block.timestamp < deadline);
        for (uint256 i; i < orders.length; ++i) {
            require(rights[orders[i]].shared);
            _close(orders[i], true);
        }
    }

    /// No off-chain data, cooperation, fee reimbursement or relayer are needed.
    function exit(bytes32 order) external exclusive {
        _close(order, false);
    }

    function _close(bytes32 id, bool shared) private {
        Entry storage r = rights[id];
        require(r.exists && !r.closed && (r.outcome != Outcome.None || block.timestamp >= deadline));
        address payee = r.outcome == Outcome.None || r.outcome == Outcome.Rejection ? buyer : prime;
        r.closed = true;
        uint256 price = _price(r.integrated);
        --pending;
        escrowWei -= price;
        if (shared && payee == prime) {
            price -= RELAY_FEE;
            emit Cleared(id, clearingAgent, RELAY_FEE);
            _send(clearingAgent, RELAY_FEE);
        }
        emit Closed(id, payee, price, shared);
        _send(payee, price);
    }
}
