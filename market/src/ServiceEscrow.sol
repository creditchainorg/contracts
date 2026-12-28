// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @notice Independent, synthetic-lab obligations. The buyer validates signed
/// quotes, leases, service deadlines and evidence off-chain before accepting.
/// The contract checks the committed terms, settlement boundary and amounts.
contract ServiceEscrow {
    enum State { Empty, Funded, Paid, Refunded }

    struct Allocation {
        bytes32 id;
        bytes32 mandate;
        bytes32 workflow;
        bytes32 stage;
        bytes32 terms;
        address provider;
        address supplier;
        uint256 reserve;
        uint256 price;
        uint256 share;
        uint256 principalCap;
        uint256 grossCap;
        uint256 expiry;
    }

    struct Mandate {
        uint256 principalCap;
        uint256 grossCap;
        uint256 principal;
        uint256 gross;
    }

    struct Obligation {
        address buyer;
        State state;
        Allocation job;
        bytes32 output;
    }

    mapping(address => mapping(bytes32 => Mandate)) public budgets;
    mapping(bytes32 => Obligation) private orders;
    mapping(bytes32 => bytes32) public winner;
    mapping(address => uint256) public claimable;
    uint256 public outstanding;
    uint256 public totalClaims;
    bool private locked;

    event Funded(bytes32 indexed id, address indexed buyer, bytes32 indexed workflow,
        bytes32 stage, bytes32 mandate, bytes32 terms, uint256 reserve, uint256 expiry);
    event Accepted(bytes32 indexed id, bytes32 output, uint256 providerNet, uint256 supplierShare, uint256 returned);
    event Refunded(bytes32 indexed id, uint256 returned);
    event Credit(bytes32 indexed id, address indexed recipient, uint256 amount);
    event Withdrawal(address indexed owner, address indexed to, uint256 amount);

    modifier guarded() {
        require(!locked, "reentry");
        locked = true;
        _;
        locked = false;
    }

    function obligation(bytes32 id) external view returns (Obligation memory) {
        return orders[id];
    }

    function state(bytes32 id) external view returns (State) {
        return orders[id].state;
    }

    function stageKey(address buyer, bytes32 mandate, bytes32 workflow, bytes32 stage)
        public pure returns (bytes32)
    {
        return keccak256(abi.encode(buyer, mandate, workflow, stage));
    }

    /// A one-item list follows the exact same checks as a batch. Every wei must
    /// be allocated. Use fresh, unpredictable attempt IDs for this private lab.
    function fund(Allocation[] calldata allocations) external payable guarded {
        require(allocations.length > 0 && allocations.length <= 32, "count");
        uint256 total;
        for (uint256 i; i < allocations.length; ++i) {
            Allocation calldata a = allocations[i];
            require(a.id != 0 && a.workflow != 0 && a.stage != 0 && a.mandate != 0 && a.terms != 0, "identity");
            require(orders[a.id].state == State.Empty, "duplicate");
            require(block.timestamp < a.expiry, "expired");
            require(a.provider != address(0) && a.supplier != address(0)
                && a.provider != address(this) && a.supplier != address(this)
                && a.provider != msg.sender && a.supplier != msg.sender, "recipient");
            require(a.share < a.price && a.price <= a.reserve, "price");
            bytes32 scope = stageKey(msg.sender, a.mandate, a.workflow, a.stage);
            require(winner[scope] == 0, "stage");

            Mandate storage m = budgets[msg.sender][a.mandate];
            if (m.principal == 0) {
                m.principalCap = a.principalCap;
                m.grossCap = a.grossCap;
            }
            require(m.principalCap == a.principalCap && m.grossCap == a.grossCap, "limits");
            m.principal += a.reserve;
            m.gross += a.price;
            require(m.principal <= m.principalCap && m.gross <= m.grossCap, "exposure");
            winner[scope] = a.id;
            orders[a.id] = Obligation(msg.sender, State.Funded, a, 0);
            total += a.reserve;
            emit Funded(a.id, msg.sender, a.workflow, a.stage, a.mandate, a.terms, a.reserve, a.expiry);
        }
        require(total == msg.value, "deposit");
        outstanding += total;
    }

    function accept(bytes32 id, bytes32 output) external guarded {
        Obligation storage o = orders[id];
        Allocation storage a = o.job;
        require(o.state == State.Funded && msg.sender == o.buyer, "buyer");
        require(output != 0 && block.timestamp < a.expiry, "delivery");
        o.state = State.Paid;
        o.output = output;
        outstanding -= a.reserve;
        _pay(id, a.provider, a.price - a.share);
        _pay(id, a.supplier, a.share);
        _pay(id, o.buyer, a.reserve - a.price);
        emit Accepted(id, output, a.price - a.share, a.share, a.reserve - a.price);
    }

    function refund(bytes32 id) external guarded {
        Obligation storage o = orders[id];
        Allocation storage a = o.job;
        require(o.state == State.Funded && block.timestamp >= a.expiry, "expiry");
        o.state = State.Refunded;
        outstanding -= a.reserve;
        // Expiry frees the slot and quoted purchase exposure. Funded principal
        // remains consumed for the entire mandate, including failed attempts.
        budgets[o.buyer][a.mandate].gross -= a.price;
        delete winner[stageKey(o.buyer, a.mandate, a.workflow, a.stage)];
        _pay(id, o.buyer, a.reserve);
        emit Refunded(id, a.reserve);
    }

    function _pay(bytes32 id, address to, uint256 value) private {
        if (value == 0) return;
        (bool ok,) = payable(to).call{gas: 30000, value: value}("");
        if (!ok) {
            claimable[to] += value;
            totalClaims += value;
            emit Credit(id, to, value);
        }
    }

    function withdraw(address payable to) external guarded {
        uint256 value = claimable[msg.sender];
        require(value != 0 && to != address(0) && to != address(this), "claim");
        claimable[msg.sender] = 0;
        totalClaims -= value;
        (bool ok,) = to.call{value: value}("");
        require(ok, "withdrawal");
        emit Withdrawal(msg.sender, to, value);
    }
}
