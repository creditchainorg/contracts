// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @notice Local fixed-price receivable and milestone protocol for synthetic micro-CCC.
/// Each key commits to a separately registered work request. Membership, maturities,
/// price bounds and recipient accounts cannot be changed after deployment.
contract IndustryEscrow {
    uint256 public principal;
    uint256 public escrow;
    mapping(bytes32 => uint256) public flags;
    bytes32 public network;
    uint64 public cutoff;
    uint64 public due;
    uint64 public expiry;
    address public buyer;
    address public customer;
    address public enterprise;
    address public financier;
    address public supplier;
    address public operating;
    address public expense;
    address public reviewer;
    uint256 internal constant U = 1e12;
    uint256 internal constant OPEN = 1;
    uint256 internal constant EARLY = 2;
    uint256 internal constant ASSIGNED = 4;
    uint256 internal constant PREPAID = 8;
    uint256 internal constant PRODUCED = 16;
    uint256 internal constant ACCEPTED = 32;
    uint256 internal constant REFUNDED = 64;
    uint256 internal constant WITHDRAWN = 128;
    uint256 internal constant REVOKED = 256;

    event Order(bytes32 indexed key, address indexed seller, bool early, uint256 face);
    event Assignment(bytes32 indexed key, address indexed holder, uint256 advance, uint256 expense);
    event Purchase(bytes32 indexed key, address indexed customer, uint256 price);
    event Production(bytes32 indexed key, address indexed supplier, uint256 input, uint256 operating);
    event Outcome(bytes32 indexed key, address indexed recipient, bytes32 digest, uint256 amount, bool accepted);
    event Withdrawal(bytes32 indexed key, address indexed holder, uint256 amount);
    event Revocation(bytes32 indexed key);

    constructor(bytes32 genesis, uint64 fundingLimit, address[8] memory a) {
        require(genesis != 0 && fundingLimit > block.timestamp && fundingLimit <= block.timestamp + 1 hours);
        for (uint256 i; i < a.length; i++) {
            require(a[i] != address(0) && a[i] != address(this));
            for (uint256 j; j < i; j++) {
                require(a[i] != a[j]);
            }
        }
        network = genesis;
        cutoff = fundingLimit;
        due = fundingLimit + 60;
        expiry = fundingLimit + 600;
        (buyer, customer, enterprise, financier, supplier, operating, expense, reviewer) =
        (a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]);
    }

    function holder(bytes32 key) public view returns (address) {
        uint256 f = flags[key];
        if (f & OPEN == 0 || f & WITHDRAWN != 0) return address(0);
        return f & ASSIGNED == 0 ? enterprise : financier;
    }

    function approval(bytes32 key, uint8 action, bytes32 digest) public view returns (bytes32) {
        return
            keccak256(abi.encode("industrial-v1", block.chainid, address(this), network, key, action, digest, cutoff));
    }

    function open(bytes32 key, bool early) external payable {
        require(msg.sender == buyer && msg.value == 1000 * U && block.timestamp < cutoff);
        require(key != 0 && flags[key] == 0);
        flags[key] = early ? OPEN | EARLY | WITHDRAWN : OPEN;
        emit Order(key, enterprise, early, msg.value);
        if (early) _pay(enterprise, msg.value);
        else principal += msg.value;
    }

    function buy(bytes32 key, bytes calldata consent) external payable {
        uint256 f = flags[key];
        require(f & ~PREPAID == OPEN && msg.sender == financier && msg.value == 950 * U);
        require(block.timestamp < cutoff && _auth(approval(key, 1, 0), consent, enterprise));
        flags[key] = f | ASSIGNED;
        emit Assignment(key, msg.sender, 930 * U, 20 * U);
        _pay(enterprise, 930 * U);
        _pay(expense, 20 * U);
    }

    function revoke(bytes32 key) external {
        require(msg.sender == enterprise && flags[key] & ~PREPAID == OPEN);
        flags[key] |= REVOKED;
        emit Revocation(key);
    }

    function prepay(bytes32 key) external payable {
        uint256 f = flags[key];
        require(msg.sender == customer && block.timestamp < cutoff && f & OPEN != 0 && f & (REVOKED | PREPAID) == 0);
        require(msg.value == _price(f));
        flags[key] = f | PREPAID;
        escrow += msg.value;
        emit Purchase(key, msg.sender, msg.value);
    }

    function produce(bytes32 key) external payable {
        uint256 f = flags[key];
        require(msg.sender == enterprise && msg.value == 910 * U && block.timestamp < cutoff);
        require(f & (EARLY | ASSIGNED) != 0 && f & (PREPAID | PRODUCED | REFUNDED) == PREPAID);
        flags[key] = f | PRODUCED;
        emit Production(key, supplier, 900 * U, 10 * U);
        _pay(supplier, 900 * U);
        _pay(operating, 10 * U);
    }

    function accept(bytes32 key, bytes32 digest, bytes calldata signature) external {
        uint256 f = flags[key];
        require(msg.sender == customer && digest != 0 && block.timestamp < expiry);
        require(
            f & (PRODUCED | ACCEPTED | REFUNDED) == PRODUCED && _auth(approval(key, 2, digest), signature, reviewer)
        );
        flags[key] = f | ACCEPTED;
        _finish(key, enterprise, digest, _price(f), true);
    }

    function refund(bytes32 key, bytes32 digest, bytes calldata signature) external {
        uint256 f = flags[key];
        require(msg.sender == customer && f & (PREPAID | ACCEPTED | REFUNDED) == PREPAID);
        require(
            block.timestamp >= expiry
                || (f & PRODUCED != 0 && digest != 0 && _auth(approval(key, 3, digest), signature, reviewer))
        );
        flags[key] = f | REFUNDED;
        _finish(key, customer, digest, _price(f), false);
    }

    function collect(bytes32 key) external {
        require(msg.sender == holder(key) && block.timestamp >= due);
        flags[key] |= WITHDRAWN;
        principal -= 1000 * U;
        emit Withdrawal(key, msg.sender, 1000 * U);
        _pay(msg.sender, 1000 * U);
    }

    function _finish(bytes32 key, address who, bytes32 digest, uint256 amount, bool ok) private {
        escrow -= amount;
        emit Outcome(key, who, digest, amount, ok);
        _pay(who, amount);
    }

    function _price(uint256 f) private pure returns (uint256) {
        return f & EARLY == 0 ? 1100 * U : 1070 * U;
    }

    function _pay(address recipient, uint256 amount) private {
        (bool success,) = recipient.call{value: amount}("");
        require(success);
    }

    function _auth(bytes32 hash, bytes calldata sig, address signer) private pure returns (bool) {
        if (sig.length != 65) return false;
        bytes32 r = bytes32(sig[0:32]);
        bytes32 s = bytes32(sig[32:64]);
        uint8 v = uint8(sig[64]);
        if (uint256(s) > 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0) return false;
        return ecrecover(keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", hash)), v, r, s) == signer;
    }
}
