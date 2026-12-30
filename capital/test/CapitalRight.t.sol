// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;
import {CapitalRight} from "../src/CapitalRight.sol";

interface Vm {
    function addr(uint256) external returns (address);
    function deal(address, uint256) external;
    function prank(address) external;
    function warp(uint256) external;
    function expectRevert() external;
    function sign(uint256, bytes32) external returns (uint8, bytes32, bytes32);
}

contract Suspended {
    bool public offline = true;

    function recover() external {
        offline = false;
    }

    receive() external payable {
        require(!offline);
    }
}

contract RightState {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address internal owner;
    address internal reviewer;
    address internal buyer = address(0xb001);
    address internal customer = address(0xc002);
    address internal provider = address(0xF001);
    address internal supplier = address(0xe001);
    bytes32 internal constant original = keccak256("approved invoice");
    bytes32 internal constant delivery = keccak256("approved build");
    CapitalRight internal r;
    CapitalRight.Terms internal t;
    bytes32 internal id;

    function setupBook() internal {
        owner = vm.addr(5301);
        reviewer = vm.addr(5302);
        r = new CapitalRight(bytes32(uint256(1)));
        t = CapitalRight.Terms(
            keccak256("A"), owner, reviewer, customer, supplier, 1100, 1000, 1200, 500, 400, 800, true
        );
        id = r.rightId(buyer, t.key);
        for (uint256 i; i < 4; i++) {
            vm.deal([buyer, provider, customer, address(this)][i], 1000000);
        }
    }

    function signed(bytes32 h, uint256 signer) internal returns (bytes memory) {
        (uint8 v, bytes32 rr, bytes32 s) =
            vm.sign(signer, keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", h)));
        return abi.encodePacked(rr, s, v);
    }

    function ticket() internal returns (bytes memory) {
        return signed(r.reviewHash(id, t, original, false), 5302);
    }

    function fund() internal {
        bytes memory sig = ticket();
        vm.prank(buyer);
        r.fund{value: 1100}(t, original, sig);
    }

    function bid(address who) internal returns (bytes memory) {
        return signed(r.saleHash(id, who, 350), 5301);
    }

    function assign() internal {
        bytes memory sig = bid(provider);
        vm.prank(provider);
        r.buy{value: 1000}(id, 350, sig);
    }
}

contract CapitalTest is RightState {
    function setUp() public {
        setupBook();
    }

    function testPortfolioLifecycle() public {
        fund();
        assign();
        require(owner.balance == 1000 && r.inspect(id).holder == provider);
        vm.prank(owner);
        r.produce{value: 1000}(id);
        require(supplier.balance == 1000 && owner.balance == 0);
        bytes memory sig = signed(r.reviewHash(id, t, delivery, true), 5302);
        vm.prank(customer);
        r.deliver{value: 1200}(id, delivery, sig);
        require(owner.balance == 1200);
        vm.warp(500);
        vm.prank(provider);
        r.collect(id);
        require(r.locked() == 0 && r.outstanding() == 0 && provider.balance == 1000100);
    }

    function testOrdinaryDominates() public {
        t.maturity = 0;
        fund();
        bytes memory sig = bid(provider);
        vm.expectRevert();
        vm.prank(provider);
        r.buy{value: 1000}(id, 350, sig);
        vm.prank(owner);
        r.collect(id);
        vm.prank(owner);
        r.produce{value: 1000}(id);
        require(owner.balance == 100 && supplier.balance == 1000 && r.outstanding() == 0);
    }

    function testSpentOrPendingRightCannotBeReused() public {
        fund();
        vm.deal(owner, 2000);
        vm.expectRevert();
        vm.prank(owner);
        r.produce{value: 1000}(id);
        assign();
        vm.prank(owner);
        r.produce{value: 1000}(id);
        vm.expectRevert();
        vm.prank(owner);
        r.produce{value: 1000}(id);
        vm.expectRevert();
        vm.prank(provider);
        r.collect(id);
        vm.warp(500);
        vm.expectRevert();
        vm.prank(owner);
        r.collect(id);
        vm.prank(provider);
        r.collect(id);
        vm.expectRevert();
        vm.prank(provider);
        r.collect(id);
    }

    function testSecondPaymentOnce() public {
        fund();
        assign();
        vm.prank(owner);
        r.produce{value: 1000}(id);
        bytes memory sig = signed(r.reviewHash(id, t, delivery, true), 5302);
        vm.expectRevert();
        vm.prank(customer);
        r.deliver{value: 1200}(id, original, sig);
        vm.prank(customer);
        r.deliver{value: 1200}(id, delivery, sig);
        vm.expectRevert();
        vm.prank(customer);
        r.deliver{value: 1200}(id, delivery, sig);
    }

    function testCrossNetworkReviewRejection() public {
        bytes memory stale = ticket();
        CapitalRight other = new CapitalRight(bytes32(uint256(2)));
        vm.expectRevert();
        vm.prank(buyer);
        other.fund{value: 1100}(t, original, stale);
    }

    function testNoMissingBackingOrDuplicateFunding() public {
        bytes memory sig = ticket();
        vm.expectRevert();
        vm.prank(buyer);
        r.fund{value: 1099}(t, original, sig);
        fund();
        vm.expectRevert();
        vm.prank(buyer);
        r.fund{value: 1100}(t, original, sig);
    }

    function testNoUnsupportedSale() public {
        t.transferable = false;
        fund();
        bytes memory sig = bid(provider);
        vm.expectRevert();
        vm.prank(provider);
        r.buy{value: 1000}(id, 350, sig);
        require(r.inspect(id).holder == owner && r.locked() == 1100);
    }

    function testNoConflictingAssignment() public {
        fund();
        bytes memory sig = bid(provider);
        bytes memory competing = bid(address(this));
        vm.expectRevert();
        r.buy{value: 1000}(id, 350, sig);
        vm.expectRevert();
        vm.prank(provider);
        r.buy{value: 999}(id, 350, sig);
        assign();
        vm.expectRevert();
        r.buy{value: 1000}(id, 350, competing);
        vm.expectRevert();
        vm.prank(owner);
        r.revoke(id);
        require(r.inspect(id).holder == provider && owner.balance == 1000);
    }

    function testStaleAuthorization() public {
        fund();
        bytes memory sig = bid(provider);
        vm.prank(owner);
        r.revoke(id);
        vm.expectRevert();
        vm.prank(provider);
        r.buy{value: 1000}(id, 350, sig);
        vm.warp(500);
        vm.prank(owner);
        r.collect(id);
    }

    function testExpiredQuote() public {
        fund();
        bytes memory sig = bid(provider);
        vm.warp(350);
        vm.expectRevert();
        vm.prank(provider);
        r.buy{value: 1000}(id, 350, sig);
        vm.warp(500);
        vm.prank(owner);
        r.collect(id);
    }

    function testSupplierDisappearsOriginalSurvives() public {
        fund();
        assign();
        vm.warp(1000);
        vm.expectRevert();
        vm.prank(owner);
        r.produce{value: 1000}(id);
        vm.prank(provider);
        r.collect(id);
        require(owner.balance == 1000 && r.outstanding() == 0);
    }

    function testRecipientOfflineThenResumes() public {
        fund();
        Suspended target = new Suspended();
        address who = address(target);
        bytes memory sig = bid(who);
        vm.deal(who, 1000);
        vm.prank(who);
        r.buy{value: 1000}(id, 350, sig);
        vm.warp(500);
        vm.expectRevert();
        vm.prank(who);
        r.collect(id);
        require(r.inspect(id).holder == who && r.locked() == 1100 && !r.inspect(id).collected);
        target.recover();
        vm.prank(who);
        r.collect(id);
        require(r.locked() == 0 && who.balance == 1100);
    }

    /// Stateful action sequences include wrong owners, stale calls and repeated withdrawals.
    function testFuzzStateMachine(uint64 choices) public {
        fund();
        bytes memory proof = bid(provider);
        for (uint256 i; i < 16; i++) {
            uint256 action = (choices >> (4 * i)) & 7;
            if (action == 0) {
                vm.warp(block.timestamp + 100);
            } else if (action == 1) {
                vm.prank(owner);
                try r.revoke(id) {} catch {}
            } else if (action == 2) {
                vm.prank(provider);
                try r.buy{value: 1000}(id, 350, proof) {} catch {}
            } else if (action == 3) {
                vm.prank(owner);
                try r.produce{value: 1000}(id) {} catch {}
            } else {
                vm.prank(action % 2 == 0 ? provider : owner);
                try r.collect(id) {} catch {}
            }
            CapitalRight.Claim memory b = r.inspect(id);
            require(b.holder == (b.assigned ? provider : owner));
            require(b.original == original && !(b.assigned && b.revoked));
            require(r.locked() == (b.collected ? 0 : 1100) && r.locked() == address(r).balance);
            require(r.outstanding() == (b.collected ? 0 : 1) && supplier.balance <= 1000);
            require(!b.produced || b.assigned);
        }
    }
}

contract Exercises is RightState {
    constructor() {
        setupBook();
        fund();
    }

    function next(uint8 action) external {
        if (action % 5 == 0) {
            vm.prank(owner);
            try r.revoke(id) {} catch {}
        }
        if (action % 5 == 1) {
            bytes memory sig = bid(provider);
            vm.prank(provider);
            try r.buy{value: 1000}(id, 350, sig) {} catch {}
        }
        if (action % 5 == 2) vm.warp(block.timestamp + 10);
        if (action % 5 == 3) {
            vm.prank(provider);
            try r.collect(id) {} catch {}
        }
        if (action % 5 == 4) {
            vm.prank(owner);
            try r.collect(id) {} catch {}
        }
    }

    function inspect() external view returns (bool) {
        CapitalRight.Claim memory c = r.inspect(id);
        return address(r).balance == r.locked() && r.locked() == 1100 * r.outstanding()
            && r.outstanding() == (c.collected ? 0 : 1) && c.holder == (c.assigned ? provider : owner)
            && !(c.revoked && c.assigned);
    }
}

contract StateInvariant {
    Exercises private e;

    function setUp() public {
        e = new Exercises();
    }

    function targetContracts() external view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(e);
    }

    function invariantBackingAndOwnership() public view {
        require(e.inspect());
    }
}
