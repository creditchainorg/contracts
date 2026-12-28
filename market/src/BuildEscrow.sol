// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @notice One synthetic lab build. The buyer attests to a separately reproduced
/// executable. The EVM enforces terms, timing, uniqueness and the complete split.
/// Provider signatures and resource leases are verified by the buyer before funding.
contract BuildEscrow {
    uint256 public constant DEPOSIT = 0.020 ether;
    uint256 public constant GAS = 0.030 ether;
    enum State { Open, Reserved, Reported, Paid, Refunded }
    State public state;
    address payable public immutable buyer;
    address payable public immutable provider;
    address payable public immutable supplier;
    bytes32 public immutable order;
    bytes32 public immutable quote;
    bytes32 public immutable lease;
    uint256 public immutable gross;
    uint256 public immutable share;
    uint256 public immutable until;
    uint256 public immutable end;
    bytes32 public output;
    event Reserved(bytes32 indexed order, bytes32 indexed quote, bytes32 lease);
    event Delivered(bytes32 indexed order, bytes32 output);
    event Paid(bytes32 indexed order, bytes32 output, bytes32 acceptance, uint256 net, uint256 share, uint256 returned);
    event Refunded(bytes32 indexed order, uint256 returned);

    // The prefunded local sponsor distributes test gas to independently generated
    // actors. The buyer must still explicitly authorize an escrow transaction.
    constructor(address[4] memory actors, bytes32[3] memory ids, uint256[4] memory terms) payable {
        require(msg.value == GAS * 4 + DEPOSIT, "funding");
        for (uint256 i; i < 4; ++i) {
            require(actors[i] != address(0), "address");
            for (uint256 j; j < i; ++j) require(actors[i] != actors[j], "same payee");
        }
        for (uint256 i; i < 3; ++i) require(ids[i] != bytes32(0), "empty id");
        require(terms[0] > 0 && terms[0] <= DEPOSIT/2 && terms[1] > 0 && terms[1] <= terms[0]/2, "budget");
        require(block.timestamp < terms[2] && terms[2] < terms[3] && terms[3] <= block.timestamp + 1800, "window");
        buyer = payable(actors[0]);
        provider = payable(actors[1]);
        supplier = payable(actors[2]);
        (order, quote, lease) = (ids[0], ids[1], ids[2]);
        (gross, share, until, end) = (terms[0], terms[1], terms[2], terms[3]);
        for (uint256 i; i < 4; ++i) send(payable(actors[i]), GAS + (i == 0 ? DEPOSIT : 0));
    }
    function reserve(bytes32 q, bytes32 slot) external payable {
        require(msg.sender == buyer && state == State.Open && msg.value == DEPOSIT, "mandate");
        require(block.timestamp < until && quote == q && lease == slot, "stale");
        state = State.Reserved;
        emit Reserved(order, q, slot);
    }
    function deliver(bytes32 artifact) external {
        require(msg.sender == provider && state == State.Reserved && block.timestamp < end, "delivery");
        require(artifact != bytes32(0), "empty");
        output = artifact;
        state = State.Reported;
        emit Delivered(order, artifact);
    }
    function accept(bytes32 artifact, bytes32 acceptance) external {
        require(msg.sender == buyer && state == State.Reported && block.timestamp < end, "acceptance");
        require(output == artifact && acceptance != bytes32(0), "evidence");
        state = State.Paid;
        send(supplier, share);
        send(provider, gross - share);
        send(buyer, DEPOSIT - gross);
        emit Paid(order, artifact, acceptance, gross - share, share, DEPOSIT - gross);
    }
    function refund() external {
        require((state == State.Reserved || state == State.Reported) && block.timestamp >= end, "expiry");
        state = State.Refunded;
        send(buyer, DEPOSIT);
        emit Refunded(order, DEPOSIT);
    }
    function send(address payable to, uint256 value) private {
        (bool ok,) = to.call{value:value}("");
        require(ok, "transfer");
    }
}
