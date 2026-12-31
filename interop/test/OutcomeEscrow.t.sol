// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;
import {OutcomeEscrow} from "../src/OutcomeEscrow.sol";

interface Vm {
    function addr(uint256 secret) external returns (address);
    function deal(address user, uint256 amount) external;
    function prank(address caller) external;
    function warp(uint256 next) external;
    function expectRevert() external;
    function sign(uint256 id, bytes32 digest) external returns (uint8, bytes32, bytes32);
}

abstract contract Scenario {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant U = 1e12;
    address[7] internal role;
    OutcomeEscrow internal desk;
    uint64 internal cutoff;

    function init() internal {
        for (uint256 i; i < 7; ++i) {
            role[i] = vm.addr(i + 1);
            vm.deal(role[i], 10 ether);
        }
        cutoff = uint64(block.timestamp + 600);
        desk = new OutcomeEscrow(keccak256("generated chain"), cutoff, role, vm.addr(8));
    }

    function ids(uint256 start, uint256 n) internal pure returns (bytes32[] memory a) {
        a = new bytes32[](n);
        for (uint256 i; i < n; ++i) {
            a[i] = bytes32(start + i);
        }
    }

    function fund(bytes32[] memory a, bool shared) internal {
        bool[] memory integrated = new bool[](a.length);
        uint256 value;
        for (uint256 i; i < a.length; ++i) {
            integrated[i] = uint256(a[i]) == 4;
            value += integrated[i] ? 1790 * U : 1760 * U;
        }
        vm.prank(role[0]);
        desk.fund{value: value}(a, integrated, shared);
    }

    function child(bytes32[] memory a) internal {
        vm.prank(role[3]);
        desk.honorChild{value: a.length * 100 * U}(a);
    }

    function sign(bytes32 digest, uint256 secret) internal returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) =
            vm.sign(secret, keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", digest)));
        return abi.encodePacked(r, s, v);
    }

    function attest(bytes32[] memory a) internal returns (OutcomeEscrow.Verdict[] memory list, uint256 total) {
        list = new OutcomeEscrow.Verdict[](a.length);
        for (uint256 i; i < a.length; ++i) {
            OutcomeEscrow.Outcome k = OutcomeEscrow.Outcome(uint256(a[i]));
            bytes32 root = keccak256(abi.encode("buyer use", a[i]));
            bytes32 h = desk.approval(a[i], root, k);
            list[i] = OutcomeEscrow.Verdict(a[i], root, k, sign(h, 1), sign(h, 6));
            total += uint256(a[i]) == 1
                ? 1250 * U
                : uint256(a[i]) == 2 ? 1295 * U : uint256(a[i]) == 3 ? 770 * U : 120 * U;
        }
    }

    function relay(bytes32[] memory a) internal {
        vm.prank(vm.addr(8));
        desk.relay(a);
    }

    function earn(bytes32[] memory a) internal {
        (OutcomeEscrow.Verdict[] memory v, uint256 total) = attest(a);
        vm.prank(role[1]);
        desk.deliver{value: total}(v);
    }
}

contract TestOutcome is Scenario {
    function setUp() public {
        init();
    }

    function testFeeRequiresApprovedAgentAndEarnedSale() public {
        bytes32[] memory a = ids(1, 3);
        fund(a, true);
        child(a);
        earn(a);
        vm.expectRevert();
        desk.relay(a);
        desk.exit(a[0]);
        relay(ids(2, 2));
        require(vm.addr(8).balance == 50 * U);
        require(role[0].balance == 10 ether - 3520 * U);
        require(desk.pending() == 0 && address(desk).balance == 0);
    }

    function testFourValid() public {
        bytes32[] memory a = ids(1, 4);
        fund(a, true);
        child(ids(1, 3));
        earn(a);
        require(desk.pending() == 4 && desk.escrowWei() == 7070 * U);
        relay(a);
        require(desk.escrowWei() == 0 && desk.pending() == 0);
        require(role[0].balance == 10 ether - 5310 * U);
        require(role[1].balance == 10 ether + (5310 - 3435 - 150) * U);
        require(vm.addr(8).balance == 150 * U);
        require(role[2].balance == 10 ether + 1860 * U);
        require(role[3].balance == 10 ether + 180 * U);
        require(role[4].balance == 10 ether + 300 * U);
        require(role[5].balance == 10 ether + 480 * U);
        require(role[6].balance == 10 ether + 615 * U);
        vm.expectRevert();
        desk.exit(a[0]);
    }

    function testPartialRelayOmittedCanExit() public {
        bytes32[] memory a = ids(1, 3);
        fund(a, true);
        child(a);
        earn(a);
        relay(ids(1, 2));
        require(desk.escrowWei() == 1760 * U);
        vm.prank(role[0]);
        desk.exit(a[2]);
        require(desk.escrowWei() == 0);
    }

    function testRejectInvalidAmongValidThenIndividual() public {
        bytes32[] memory a = ids(1, 3);
        fund(a, true);
        child(a);
        earn(a);
        bytes32[] memory bad = ids(1, 3);
        bad[1] = bytes32(uint256(999));
        vm.expectRevert();
        relay(bad);
        bad[1] = a[0];
        vm.expectRevert();
        relay(bad);
        require(desk.pending() == 3);
        for (uint256 i; i < 3; ++i) {
            desk.exit(a[i]);
        }
        require(desk.pending() == 0);
    }

    function testExpiryKeepsEarnedChild() public {
        bytes32[] memory a = ids(1, 2);
        fund(a, true);
        child(a);
        earn(ids(1, 1));
        vm.expectRevert();
        desk.exit(a[1]);
        vm.warp(cutoff);
        vm.expectRevert();
        relay(a);
        desk.exit(a[0]);
        desk.exit(a[1]);
        require(role[4].balance == 10 ether + 200 * U && role[0].balance == 10 ether - 1760 * U);
        require(role[1].balance == 10 ether + 510 * U);
    }

    function testDisableRelayNoData() public {
        bytes32[] memory a = ids(1, 1);
        fund(a, true);
        child(a);
        earn(a);
        vm.expectRevert();
        desk.optOut(a[0]);
        vm.prank(role[0]);
        desk.optOut(a[0]);
        vm.expectRevert();
        relay(a);
        desk.exit(a[0]);
        vm.prank(role[0]);
        vm.expectRevert();
        desk.optOut(a[0]);
    }

    function testNoUnilateralSettlement() public {
        bytes32[] memory a = ids(1, 1);
        fund(a, false);
        (OutcomeEscrow.Verdict[] memory v, uint256 total) = attest(a);
        vm.prank(role[1]);
        vm.expectRevert();
        desk.deliver{value: total}(v);
        child(a);
        vm.expectRevert();
        child(a);
        vm.prank(role[1]);
        vm.expectRevert();
        desk.deliver{value: total - 1}(v);
        vm.prank(role[1]);
        vm.expectRevert();
        desk.deliver{value: total + 1}(v);
        v[0].reviewApproval = v[0].buyerApproval;
        vm.prank(role[1]);
        vm.expectRevert();
        desk.deliver{value: total}(v);
        earn(a);
        vm.expectRevert();
        relay(a);
        desk.exit(a[0]);
    }

    function testRefuseOversizeAndDuplicate() public {
        vm.expectRevert();
        fund(ids(1, 5), true);
        vm.expectRevert();
        fund(ids(1, 2), false);
        fund(ids(1, 2), true);
        vm.expectRevert();
        fund(ids(1, 2), true);
    }

    function testFuzzNoSubstitution(bytes32 substituted) public {
        bytes32[] memory a = ids(1, 1);
        fund(a, true);
        child(a);
        (OutcomeEscrow.Verdict[] memory v, uint256 total) = attest(a);
        if (substituted == v[0].root) return;
        v[0].root = substituted;
        vm.prank(role[1]);
        vm.expectRevert();
        desk.deliver{value: total}(v);
    }
}

contract Stepper is Scenario {
    uint256 private step;
    uint256 private expected;

    constructor() {
        init();
    }

    function advance(uint256 seed) external {
        if (step == 4) return;
        bytes32[] memory a = ids(1, 3);
        if (step == 0) {
            fund(a, true);
            expected = 5280 * U;
        }
        if (step == 1) child(a);
        if (step == 2) earn(a);
        if (step == 3) {
            if (seed % 2 == 0) {
                relay(a);
            } else {
                for (uint256 i; i < 3; ++i) {
                    desk.exit(a[i]);
                }
            }
            expected = 0;
        }
        ++step;
    }

    function backed() external view returns (bool) {
        return
            address(desk).balance == expected && desk.escrowWei() == expected && desk.pending() * 1760 * U == expected;
    }
}

contract Invariant {
    Stepper private actor;
    address[] private list;

    function setUp() public {
        actor = new Stepper();
        list.push(address(actor));
    }

    function targetContracts() public view returns (address[] memory) {
        return list;
    }

    function invariant_conservation() public view {
        require(actor.backed());
    }
}
