// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

function until() view returns (uint64) {
    return uint64(block.timestamp + 60);
}

import {Continuity} from "../src/Continuity.sol";

interface VM {
    function addr(uint256 secret) external returns (address);
    function deal(address user, uint256 amount) external;
    function prank(address caller) external;
    function warp(uint256 next) external;
    function expectRevert() external;
    function sign(uint256 id, bytes32 digest) external returns (uint8, bytes32, bytes32);
}

abstract contract Fixture {
    VM internal constant vm = VM(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant U = 1e12;
    address[10] internal member;
    Continuity internal escrow;
    bytes32 internal domain;
    bytes32 internal constant JOB = keccak256("maintenance");
    bytes32 internal constant CP = keccak256("confirmed checkpoint");
    uint64 internal ends;

    function init() internal {
        for (uint256 i; i < 10; ++i) {
            member[i] = vm.addr(i + 1);
        }
        vm.deal(member[0], 1000 * U);
        ends = uint64(block.timestamp + 900);
        escrow = new Continuity(keccak256("new private genesis"), JOB, ends, member, false);
        domain = escrow.domain();
        bytes[4] memory approvals;
        for (uint8 i; i < 4; ++i) {
            approvals[i] = approval(i, escrow.admission(bytes32(uint256(71)), until()));
        }
        vm.prank(member[0]);
        escrow.fund{value: 1000 * U}(domain, bytes32(uint256(71)), until(), approvals);
    }

    function vest() internal {
        vm.prank(member[0]);
        escrow.vest(domain);
    }

    function approval(uint8 who, bytes32 h) internal returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) =
            vm.sign(uint256(who) + 1, keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", h)));
        return abi.encodePacked(r, s, v);
    }

    function votes(uint8 who) internal returns (bytes[4] memory) {
        bytes32 h = escrow.nomination(who, CP);
        return [approval(0, h), approval(who, h), approval(7, h), approval(9, h)];
    }
}

contract ContinuityTest is Fixture {
    function setUp() public {
        init();
    }

    function testDifferentDomainForDifferentDeployment() public {
        Continuity other = new Continuity(keccak256("new private genesis"), JOB, ends, member, false);
        bytes32 alternate = other.domain();
        require(alternate != domain);
        vm.prank(member[0]);
        vm.expectRevert();
        escrow.vest(alternate);
    }

    function testNoConsentNoTransfer() public {
        vest();
        escrow.withdraw(domain, 2);
        bytes[4] memory ss = votes(5);
        ss[0] = ss[1];
        vm.expectRevert();
        escrow.activate(5, CP, [uint8(7), 9], ss);
        require(escrow.generation() == 7);
    }

    function testDuplicateSeatAndWrongCheckpoint() public {
        vest();
        escrow.withdraw(domain, 2);
        bytes[4] memory ss = votes(6);
        vm.expectRevert();
        escrow.activate(6, CP, [uint8(7), 7], ss);
        vm.expectRevert();
        escrow.activate(6, JOB, [uint8(7), 9], ss);
    }

    function testTwoApplicantsAndStaleFounder(bool first) public {
        vest();
        escrow.withdraw(domain, 2);
        uint8 i = first ? 5 : 6;
        escrow.activate(i, CP, [uint8(7), 9], votes(i));
        escrow.activate(11 - i, CP, [uint8(7), 9], votes(11 - i));
        require(escrow.operator() == member[i] && escrow.generation() == 8);
        bytes memory accepted = approval(0, escrow.acceptance(JOB));
        vm.prank(member[1]);
        escrow.complete(7, JOB, accepted);
        require(!escrow.closed());
        vm.prank(member[i]);
        vm.expectRevert();
        escrow.complete(8, CP, accepted);
        vm.prank(member[i]);
        escrow.complete(8, JOB, accepted);
        vm.prank(member[i]);
        escrow.complete(8, JOB, accepted);
        escrow.withdraw(domain, 3);
        escrow.withdraw(domain, 2);
        require(member[2].balance == 120 * U && member[3].balance == 180 * U && member[4].balance == 700 * U);
        require(address(escrow).balance == 0 && escrow.openClaims() == 0);
    }

    function testIndependentExitAndVestedClaims(bool beforeExit) public {
        vest();
        if (beforeExit) escrow.withdraw(domain, 2);
        vm.expectRevert();
        escrow.exit(domain);
        vm.warp(ends);
        escrow.exit(domain);
        escrow.exit(domain);
        escrow.withdraw(domain, 2);
        escrow.withdraw(domain, 3);
        escrow.activate(5, CP, [uint8(7), 9], votes(5));
        require(escrow.generation() == 7 && escrow.closed());
        require(member[0].balance == 700 * U && member[2].balance == 120 * U && member[3].balance == 180 * U);
        require(escrow.pendingWei() == 0 && escrow.openClaims() == 0);
    }

    function testTimeoutBeforeVesting() public {
        vm.warp(ends);
        escrow.exit(domain);
        require(member[0].balance == 1000 * U && escrow.pendingWei() == 0);
        vm.expectRevert();
        escrow.withdraw(domain, 3);
    }

    function testNoSelfAppointment() public {
        vest();
        bytes[4] memory ss = votes(5);
        vm.expectRevert();
        escrow.activate(5, CP, [uint8(7), 9], ss);
        escrow.withdraw(domain, 2);
        vm.expectRevert();
        escrow.activate(5, CP, [uint8(5), 9], ss);
    }
}

contract Stepper is Fixture {
    constructor() {
        init();
        vest();
    }

    function step(uint8 i) external {
        if (i % 3 == 0) {
            vm.warp(ends);
            escrow.exit(domain);
        } else {
            escrow.withdraw(domain, i % 3 == 1 ? 2 : 3);
        }
    }

    function check() external view returns (bool) {
        uint256 paid = member[0].balance + member[2].balance + member[3].balance;
        return escrow.pendingWei() == address(escrow).balance && paid + escrow.pendingWei() == 1000 * U
            && member[2].balance <= 120 * U && member[3].balance <= 180 * U && member[0].balance <= 700 * U;
    }
}

contract Conservation {
    Stepper private actor;
    address[] private list;

    function setUp() public {
        actor = new Stepper();
        list.push(address(actor));
    }

    function targetContracts() public view returns (address[] memory) {
        return list;
    }

    function invariant_earnedAndRefundable() public view {
        require(actor.check());
    }
}
