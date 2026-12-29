// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// Opt-in laboratory settlement. Only a finalized deposit plus an unexpired
/// signed voucher can be exercised. Delivering work alone gives no claim.
contract SettlementSession {
    struct Policy {
        address buyer;
        bytes32 mandate;
        bytes32 context;
        uint256 principalCap;
        uint256 grossCap;
        uint256 maxPrice;
        uint64 end;
    }

    struct Order {
        bytes32 order;
        bytes32 terms;
        address provider;
        address supplier;
        uint128 reserve;
        uint128 price;
        uint128 share;
        uint64 expiry;
    }

    struct Acceptance {
        uint8 index;
        bytes32 output;
        bytes signature;
    }

    struct Book {
        uint256 consumed;
        uint256 left;
        bool closed;
    }

    bytes32 public constant VERSION = keccak256("CreditChain/sessions/v1");
    mapping(bytes32 => Book) public books;
    mapping(address => mapping(bytes32 => bytes32)) public funded;
    mapping(address => uint256) public credits;
    uint256 public outstanding;
    uint256 public totalClaims;
    bool private busy;

    event Opened(bytes32 indexed id, address indexed buyer, bytes32 indexed mandate, uint256 principal, uint64 end);
    event Accepted(bytes32 indexed id, bytes32 indexed order, uint8 index, bytes32 output, uint256 net, uint256 share);
    event Credited(bytes32 indexed id, bytes32 indexed order, address indexed recipient, uint256 amount);
    event Closed(bytes32 indexed id, uint256 returned);
    event Withdrawn(address indexed recipient, uint256 amount);

    modifier guarded() {
        require(!busy, "reentry");
        busy = true;
        _;
        busy = false;
    }

    function identify(Policy calldata p, Order[] calldata orders) public view returns (bytes32) {
        return keccak256(abi.encode(VERSION, block.chainid, address(this), p, orders));
    }

    function voucher(bytes32 id, uint8 index, bytes32 order, bytes32 output) public pure returns (bytes32) {
        return keccak256(abi.encode(VERSION, id, index, order, output));
    }

    function open(Policy calldata p, Order[] calldata orders) external payable guarded returns (bytes32 id) {
        require(msg.sender == p.buyer && p.mandate != 0 && p.context != 0, "mandate");
        require(funded[p.buyer][p.mandate] == 0, "used");
        require(p.end > block.timestamp && p.end <= block.timestamp + 1 days, "duration");
        require(orders.length > 0 && orders.length <= 16, "count");
        uint256 principal;
        uint256 gross;
        for (uint256 i; i < orders.length; ++i) {
            Order calldata a = orders[i];
            require(a.terms != 0 && a.order != 0, "identity");
            for (uint256 j; j < i; ++j) require(orders[j].order != a.order, "duplicate");
            require(a.expiry > block.timestamp && a.expiry <= p.end, "deadline");
            require(a.provider != address(0) && a.supplier != address(0)
                && a.provider != a.supplier && a.provider != p.buyer && a.supplier != p.buyer
                && a.provider != address(this) && a.supplier != address(this), "recipient");
            require(a.price <= p.maxPrice && a.share < a.price && a.price <= a.reserve, "quote");
            gross += a.price;
            principal += a.reserve;
        }
        require(msg.value == principal && principal <= p.principalCap && gross <= p.grossCap, "exposure");
        id = identify(p, orders);
        require(id != 0, "id");
        funded[p.buyer][p.mandate] = id;
        books[id].left = principal;
        outstanding += principal;
        emit Opened(id, p.buyer, p.mandate, principal, p.end);
    }

    /// Anyone with a valid signed acceptance, including a provider acting
    /// alone, may exercise it. The committed payees cannot be changed.
    function redeem(Policy calldata p, Order[] calldata orders, Acceptance[] calldata batch) external guarded {
        bytes32 id = identify(p, orders);
        Book storage b = books[id];
        require(id != 0 && funded[p.buyer][p.mandate] == id && !b.closed, "inactive");
        require(batch.length > 0 && batch.length <= orders.length, "batch");
        for (uint256 i; i < batch.length; ++i) {
            Acceptance calldata a = batch[i];
            Order calldata o = orders[a.index];
            uint256 bit = uint256(1) << a.index;
            require(a.output != 0 && (b.consumed & bit) == 0 && block.timestamp < o.expiry, "stale");
            bytes32 h = voucher(id, a.index, o.order, a.output);
            _verify(h, p.buyer, a.signature);
            b.consumed |= bit;
            b.left -= o.price;
            outstanding -= o.price;
            _credit(id, o.order, o.provider, o.price - o.share);
            _credit(id, o.order, o.supplier, o.share);
            emit Accepted(id, o.order, a.index, a.output, o.price - o.share, o.share);
        }
    }

    /// No early release of any reserve that could still back a voucher.
    /// Consumed allocations leave durable credits even after session closure.
    function close(Policy calldata p, Order[] calldata orders) external guarded {
        bytes32 id = identify(p, orders);
        Book storage b = books[id];
        require(id != 0 && funded[p.buyer][p.mandate] == id && !b.closed, "inactive");
        for (uint256 i; i < orders.length; ++i) {
            require(b.consumed & (uint256(1) << i) != 0 || block.timestamp >= orders[i].expiry, "live");
        }
        b.closed = true;
        uint256 left = b.left;
        b.left = 0;
        outstanding -= left;
        _credit(id, 0, p.buyer, left);
        emit Closed(id, left);
    }

    /// A keeper can pay gas, but cannot redirect another party's credit.
    function withdraw(address payable recipient) external guarded {
        uint256 value = credits[recipient];
        require(value > 0, "nothing");
        delete credits[recipient];
        totalClaims -= value;
        (bool ok,) = recipient.call{value:value}("");
        require(ok, "receiver");
        emit Withdrawn(recipient, value);
    }

    function _credit(bytes32 id, bytes32 order, address who, uint256 value) private {
        if (value == 0) return;
        credits[who] += value;
        totalClaims += value;
        emit Credited(id, order, who, value);
    }

    function _verify(bytes32 hash, address buyer, bytes calldata signature) private pure {
        require(signature.length == 65, "length");
        bytes32 h = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", hash));
        bytes32 s = bytes32(signature[32:64]);
        require(uint256(s) <= 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0, "signature");
        require(ecrecover(h, uint8(signature[64]), bytes32(signature[0:32]), s) == buyer, "buyer");
    }
}
