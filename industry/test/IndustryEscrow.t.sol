// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;
import {IndustryEscrow} from "../src/IndustryEscrow.sol";

interface Vm {
    function addr(uint256 secret) external returns (address);
    function deal(address, uint256) external;
    function prank(address) external;
    function warp(uint256) external;
    function expectRevert() external;
    function sign(uint256, bytes32) external returns (uint8, bytes32, bytes32);
}

abstract contract Actors {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    IndustryEscrow internal market;
    uint256 internal constant U = 1e12;
    uint256 internal constant FACE = 1000 * U;
    address[8] internal roles;
    bytes32 internal key = keccak256("generated");
    bytes32 internal outcome = keccak256("outcome");

    function init() internal {
        for (uint256 i; i < 8; i++) {
            roles[i] = vm.addr(i + 1);
            if (i < 4) vm.deal(roles[i], 100 ether);
        }
        market = new IndustryEscrow(keccak256("genesis"), uint64(block.timestamp + 600), roles);
    }

    function vote(bytes32 id, uint8 action, bytes32 hash) internal returns (bytes memory) {
        bytes32 body = market.approval(id, action, hash);
        (uint8 v, bytes32 r, bytes32 s) =
            vm.sign(action == 1 ? 3 : 8, keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", body)));
        return abi.encodePacked(r, s, v);
    }

    function open(bool early) internal {
        vm.prank(roles[0]);
        market.open{value: FACE}(key, early);
    }

    function buy() internal {
        bytes memory sig = vote(key, 1, 0);
        vm.prank(roles[3]);
        market.buy{value: 950 * U}(key, sig);
    }

    function prepay(bool early) internal {
        vm.prank(roles[1]);
        market.prepay{value: early ? 1070 * U : 1100 * U}(key);
    }

    function produce() internal {
        vm.prank(roles[2]);
        market.produce{value: 910 * U}(key);
    }

    function finish(bool accepted) internal {
        bytes memory sig = vote(key, accepted ? 2 : 3, outcome);
        vm.prank(roles[1]);
        if (accepted) market.accept(key, outcome, sig);
        else market.refund(key, outcome, sig);
    }

    function withdraw(address who) internal {
        vm.warp(market.due());
        vm.prank(who);
        market.collect(key);
    }
}

contract IndustryTests is Actors {
    function setUp() public {
        init();
    }

    function testMutualTradeAndIrrevocableTransfer() public {
        open(false);
        buy();
        prepay(false);
        produce();
        finish(true);
        require(market.holder(key) == roles[3] && market.principal() == FACE);
        require(roles[2].balance == 100 ether + 1120 * U && roles[7].balance == 0);
        require(roles[4].balance == 900 * U && roles[5].balance == 10 * U && roles[6].balance == 20 * U);
        withdraw(roles[3]);
        require(roles[3].balance == 100 ether + 50 * U && address(market).balance == 0);
        require(market.holder(key) == address(0));
        vm.expectRevert();
        vm.prank(roles[3]);
        market.collect(key);
    }

    function testLawfulEarlySelfFunding() public {
        open(true);
        require(roles[2].balance == 100 ether + FACE && market.holder(key) == address(0));
        prepay(true);
        produce();
        finish(true);
        require(roles[2].balance == 100 ether + 1160 * U && roles[3].balance == 100 ether);
        require(address(market).balance == 0);
    }

    function testChangedOutputAndDomain() public {
        open(true);
        prepay(true);
        produce();
        bytes memory sig = vote(key, 2, outcome);
        vm.expectRevert();
        vm.prank(roles[1]);
        market.accept(key, keccak256("tampered"), sig);
        vm.expectRevert();
        vm.prank(roles[1]);
        market.refund(key, outcome, sig);
        vm.expectRevert();
        vm.prank(roles[2]);
        market.accept(key, outcome, sig);
        require(market.escrow() == 1070 * U);
        finish(true);
    }

    function testRefundAfterOneCompletedMilestone() public {
        open(true);
        prepay(true);
        produce();
        finish(false);
        require(roles[1].balance == 100 ether && roles[2].balance == 100 ether + 90 * U);
        require(market.escrow() == 0);
        bytes memory sig = vote(key, 2, outcome);
        vm.expectRevert();
        vm.prank(roles[1]);
        market.accept(key, outcome, sig);
        vm.expectRevert();
        vm.prank(roles[1]);
        market.refund(key, outcome, sig);
    }

    function testExpiredVerificationCannotBlockOriginal() public {
        open(false);
        prepay(false);
        buy();
        produce();
        withdraw(roles[3]);
        vm.warp(market.expiry());
        vm.prank(roles[1]);
        market.refund(key, 0, "");
        require(market.escrow() == 0 && address(market).balance == 0);
    }

    function testPrematureRefund() public {
        open(false);
        prepay(false);
        vm.expectRevert();
        vm.prank(roles[1]);
        market.refund(key, 0, "");
    }

    function testRevokeBeforeTransfer() public {
        open(false);
        bytes memory sig = vote(key, 1, 0);
        vm.prank(roles[2]);
        market.revoke(key);
        vm.expectRevert();
        vm.prank(roles[3]);
        market.buy{value: 950 * U}(key, sig);
        withdraw(roles[2]);
    }

    function testCompetingAssignmentBlocked() public {
        open(false);
        bytes memory sig = vote(key, 1, 0);
        vm.expectRevert();
        vm.prank(roles[1]);
        market.buy{value: 950 * U}(key, sig);
        buy();
        vm.expectRevert();
        vm.prank(roles[3]);
        market.buy{value: 950 * U}(key, sig);
        vm.expectRevert();
        vm.prank(roles[2]);
        market.revoke(key);
        vm.expectRevert();
        vm.prank(roles[3]);
        market.collect(key);
        vm.warp(market.due());
        vm.expectRevert();
        vm.prank(roles[2]);
        market.collect(key);
        vm.prank(roles[3]);
        market.collect(key);
    }

    function testBadTermsAndStaleOpportunity() public {
        open(false);
        bytes memory sig = vote(key, 1, 0);
        vm.expectRevert();
        vm.prank(roles[3]);
        market.buy{value: 930 * U}(key, sig);
        vm.expectRevert();
        vm.prank(roles[1]);
        market.prepay{value: 970 * U}(key);
        vm.expectRevert();
        vm.prank(roles[1]);
        market.prepay{value: 1150 * U}(key);
        vm.warp(market.cutoff());
        vm.expectRevert();
        vm.prank(roles[3]);
        market.buy{value: 950 * U}(key, sig);
    }

    function testOrderReplayCannotRecycleReceivable() public {
        open(true);
        vm.expectRevert();
        vm.prank(roles[0]);
        market.open{value: FACE}(key, true);
    }

    function testFuzzVariableRecovery(bool early, bool prepaidFirst, bool valid, bool collectBeforeResolution) public {
        open(early);
        if (prepaidFirst) prepay(early);
        if (!early) buy();
        if (!prepaidFirst) prepay(early);
        produce();
        if (!early && collectBeforeResolution) withdraw(roles[3]);
        finish(valid);
        if (!early && !collectBeforeResolution) withdraw(roles[3]);
        require(address(market).balance == 0 && market.principal() == 0 && market.escrow() == 0);
    }
}

contract Stepper is Actors {
    uint256 public expected;

    constructor() {
        init();
    }

    function step(uint8 seed) external {
        uint256 f = market.flags(key);
        if (f == 0) {
            bool early = seed % 2 == 0;
            open(early);
            if (!early) expected += FACE;
            return;
        }
        bool direct = f & 2 != 0;
        if (!direct && f & 4 == 0) {
            buy();
            return;
        }
        if (f & 8 == 0) {
            prepay(direct);
            expected += direct ? 1070 * U : 1100 * U;
            return;
        }
        if (f & 16 == 0) {
            produce();
            return;
        }
        if (f & 96 == 0) {
            finish(seed % 2 == 0);
            expected -= direct ? 1070 * U : 1100 * U;
            return;
        }
        if (f & 128 == 0) {
            withdraw(roles[3]);
            expected -= FACE;
        }
    }

    function backed() public view returns (bool) {
        return address(market).balance == expected && market.escrow() + market.principal() == expected;
    }
}

contract BackingInvariant {
    Stepper internal handler;
    address[] internal targets;

    function setUp() public {
        handler = new Stepper();
        targets.push(address(handler));
    }

    function targetContracts() public view returns (address[] memory) {
        return targets;
    }

    function invariant_backing() public view {
        require(handler.backed());
    }
}

